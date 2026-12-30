-- DailyInfo WebUI 后端（局域网管理页）
-- 官方接口：https://www.holocubic.com/api.html → httpd
--   httpd.start(config) ; httpd.dynamic(method, route, handler)
--   handler(req) 返回响应 table: { status, type, headers, body }
--   req.getbody() 读取请求体
local M = { directory = "/sd/apps/DailyInfo" }
local routes = {}
local started = false
local base = (app and app.route_base and app.route_base()) or ""

local function json(v)
  if sjson then local ok, s = pcall(sjson.encode, v); if ok then return s end end
  return "{}"
end
local function resp(v, status)
  return { status = status or "200 OK", type = "application/json; charset=utf-8",
           headers = { ["Cache-Control"] = "no-store" }, body = json(v) }
end
local function htmlResp(body, status, ctype)
  return { status = status or "200 OK", type = ctype or "text/html; charset=utf-8",
           headers = { ["Cache-Control"] = "no-store" }, body = body }
end

-- 解析表单 / JSON 请求体
local function bodyOf(req)
  if not req then return {}, "" end
  local raw = ""
  if type(req.getbody) == "function" then
    local ok, s = pcall(req.getbody, req)
    if ok and type(s) == "string" then raw = s end
  end
  raw = raw or req.body or req.content or ""
  if sjson and raw:sub(1,1) == "{" then
    local ok, v = pcall(sjson.decode, raw)
    if ok and type(v) == "table" then return v, raw end
  end
  local out = {}
  local decoded = raw:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h,16)) end)
  for k, v in decoded:gmatch("([^&=]+)=([^&=]*)") do out[k] = v end
  return out, raw
end

function M.register(method, path, handler)
  if not (httpd and httpd.dynamic) then return false end
  local full = base .. path
  local ok, err = pcall(httpd.dynamic, method, full, handler)
  if ok and not err then routes[#routes+1] = { method, full }; return true end
  return false, err
end

-- GET /  → 管理页
local function page()
  local body = file and file.getcontents and file.getcontents(M.directory .. "/control.html")
  if not body then return htmlResp("control.html missing", "404 Not Found", "text/plain; charset=utf-8") end
  return htmlResp(body)
end

-- 城市频道表（官方网页 channelKey → 中文名），与 PC 端 fetch_news.py 共用同一份文件。
-- Static resource: cache after the first read. Otherwise every /state (including
-- every POST response) re-reads the SD card and decodes JSON on the device.
local cityLoaded, cityCache = false, nil
local function cityList()
  if cityLoaded then return cityCache end
  cityLoaded = true
  if not (file and file.getcontents and sjson and sjson.decode) then return nil end
  local ok, raw = pcall(file.getcontents, M.directory .. "/cities.json")
  if not ok or type(raw) ~= "string" then return nil end
  local ok2, v = pcall(sjson.decode, raw)
  if ok2 and type(v) == "table" then cityCache = v end
  return cityCache
end

-- GET /state → 待办、时钟、新闻与天气状态
local function state()
  local todos = M.get_todos and M.get_todos() or {}
  local done = 0
  for _, t in ipairs(todos) do if t.done then done = done + 1 end end
  local c = M.get_clock and M.get_clock() or {}
  local env = M.get_env and M.get_env() or {}
  local w = env.weather or {}
  local n = M.get_news and M.get_news() or {}
  return resp({ ok = true, todos = todos, done = done, total = #todos,
                clock = string.format("%04d-%02d-%02d %02d:%02d",
                  c.year or 2026, c.month or 1, c.day or 1, c.hour or 0, c.min or 0),
                ntp = M.get_ntp and M.get_ntp() or false,
                pad = M.get_pad and M.get_pad() or {},
                news_updated = M.get_news_updated and M.get_news_updated() or "",
                news = {
                  city = n.city or "", city_name = n.city_name or "",
                  data_city = n.data_city or "", data_city_name = n.data_city_name or "",
                  updated = n.updated or "", count = n.count or 0,
                  match = (n.city or "") == (n.data_city or ""),
                  auto = n.auto and true or false,
                  status = n.status or "", error = n.error or "",
                  source = n.source or "", interval_h = n.interval_h or 12,
                  last_refresh = n.last_refresh or 0,
                  next_refresh = n.next_refresh or 0,
                  cities = cityList(),
                },
                env = {
                  city = env.city or "",
                  weather = { city = w.city or "", temp = w.temp,
                    text = w.text or "--", humidity = w.humidity,
                    wind_scale = w.wind_scale or "", wind_speed = w.wind_speed,
                    valid = w.valid and true or false,
                    updated = w.updated or "", error = w.error or "",
                    days = #(w.days or {}) },
                } })
end

local function addTodo(req)
  local p = bodyOf(req)
  local text = p.text or p.title
  if M.add_todo and text and text ~= "" then M.add_todo(text, p.tag or "work") end
  return state()
end
local function delTodo(req)
  local p = bodyOf(req)
  if M.del_todo and p.id then M.del_todo(tonumber(p.id)) end
  return state()
end
local function toggleTodo(req)
  local p = bodyOf(req)
  if M.toggle_todo and p.id then M.toggle_todo(tonumber(p.id)) end
  return state()
end
local function syncTime(req)
  local p = bodyOf(req)
  local ts = tonumber(p.ts)
  if M.set_time and ts then M.set_time(ts) end
  return state()
end
local function startNtp()
  if M.start_ntp then M.start_ntp() end
  return state()
end
local function setEnv(req)
  local p = bodyOf(req)
  if M.set_env then M.set_env(p.city) end
  return state()
end
-- POST /api/news → 设置新闻城市（官方网页 channelKey）与中文名
local function setNews(req)
  local p = bodyOf(req)
  if M.set_news then M.set_news(p.city, p.name) end
  return state()
end

function M.start()
  if started then return true end
  if not (httpd and httpd.start) then return false end
  local indexNone = rawget(httpd, "INDEX_NONE") or 0
  local ok = pcall(httpd.start, { webroot = M.directory, auto_index = indexNone, max_handlers = 32 })
  if not ok then return false end
  started = true
  M.register(httpd.GET,  "/",               page)
  M.register(httpd.GET,  "/state",          state)
  M.register(httpd.POST, "/api/todos/add",  addTodo)
  M.register(httpd.POST, "/api/todos/del",  delTodo)
  M.register(httpd.POST, "/api/todos/toggle", toggleTodo)
  M.register(httpd.POST, "/api/env",       setEnv)
  M.register(httpd.POST, "/api/news",      setNews)
  M.register(httpd.POST, "/api/time",      syncTime)
  M.register(httpd.POST, "/api/ntp",       startNtp)
  return true
end

function M.stop()
  for _, r in ipairs(routes) do pcall(httpd.unregister, r[1], r[2]) end
  routes = {}
  if started then pcall(httpd.stop) end
  started = false
end
M.close = M.stop

return M
