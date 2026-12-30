-- DailyInfo 新闻数据模块（设备端自动刷新，每 12 小时）
-- 数据源：腾讯新闻地方频道 https://news.qq.com/d/<channelKey>
--   官方页面服务端渲染内嵌 <script type="application/ld+json">，其中
--   CollectionPage.mainEntity.itemListElement 直接给出新闻标题与文章 URL，
--   无需无头浏览器；地方站规则见 https://news.qq.com/llms.txt 的 /d/bj 说明。
-- 官方接口：http.get(url[, options][, callback]) → callback(code, body, headers)
--   见 https://www.holocubic.com/api.html → Lua / http
-- 降级：固件若无通用 http.get，则退回 app/news_data.lua 内嵌静态数据（行为同 1.9.x）。
local M = {}

local INTERVAL_MS = 12 * 3600 * 1000   -- 正常刷新周期：12 小时
local RETRY_MS    = 5 * 60 * 1000      -- 失败后的重试间隔
local MAX_ITEMS   = 10

M.dir = nil
M.city = "dg"
M.city_name = "东莞"
M.on_update = nil     -- 数据到位后由 main.lua 注入重绘
M.stopped = false
M.interval = INTERVAL_MS

M.state = {
  items = {}, updated = "", city = "dg", city_name = "东莞",
  source = "", status = "待刷新", error = "", auto = false,
  last_refresh = 0, next_refresh = 0,
}

local inflight = false
local nextAt = 0

local function trim(s) return tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "") end

-- 官方标题里偶有组合装饰符/零宽字符（如 U+0489 的「҉」），2bpp 子集字库不含这些
-- 字符，实机会显示缺字块；按 UTF-8 字节序列剔除，与 PC 端 clean_title 保持一致。
local JUNK_UTF8 = {
  "\210\136", "\210\137",                         -- U+0488 / U+0489 组合装饰
  "\239\184\143",                                 -- U+FE0F 变体选择符
  "\226\128\139", "\226\128\140", "\226\128\141", -- U+200B~200D 零宽
  "\226\128\142", "\226\128\143",                 -- U+200E / U+200F
  "\226\128\168", "\226\128\169",                 -- U+2028 / U+2029
}
local function clean_title(s)
  s = tostring(s or "")
  for _, b in ipairs(JUNK_UTF8) do s = s:gsub(b, "") end
  for i = 0x80, 0x8A do s = s:gsub("\226\128" .. string.char(i), " ") end  -- U+2000~200A
  return trim(s)
end

local function decode_json(raw)
  if not raw or raw == "" then return nil end
  local codec = rawget(_G, "sjson") or rawget(_G, "json")
  if not (codec and codec.decode) then return nil end
  local ok, v = pcall(codec.decode, raw)
  return (ok and type(v) == "table") and v or nil
end

local function encode_json(v)
  local codec = rawget(_G, "sjson") or rawget(_G, "json")
  if not (codec and codec.encode) then return nil end
  local ok, s = pcall(codec.encode, v)
  return ok and s or nil
end

local function read_text(path)
  if file and file.getcontents then
    local ok, s = pcall(file.getcontents, path)
    if ok and type(s) == "string" then return s end
  end
  return nil
end

local function write_text(path, s)
  if file and file.putcontents then return pcall(file.putcontents, path, s) end
  return false
end

local function gunzip(body)
  if not body then return nil end
  if zlib and zlib.isgzip then
    local ok, g = pcall(zlib.isgzip, body)
    if ok and g and zlib.gunzip then
      local ok2, plain = pcall(zlib.gunzip, body)
      if ok2 and plain then return plain end
      return nil
    end
  end
  return body
end

local function nowms()
  if type(millis) == "function" then
    local ok, v = pcall(millis)
    if ok and type(v) == "number" then return v end
  end
  if tmr and tmr.now then
    local ok, v = pcall(tmr.now)
    if ok and type(v) == "number" then return math.floor(v / 1000) end
  end
  return 0
end

local function stamp()
  if time and time.getlocal then
    local ok, t = pcall(time.getlocal)
    if ok and type(t) == "table" then
      return string.format("%04d-%02d-%02d %02d:%02d",
        t.year or 2026, t.month or 1, t.day or 1, t.hour or 0, t.min or 0)
    end
  end
  return ""
end

local function httpGet(url, cb)
  local h = rawget(_G, "http")
  if not (h and h.get) then return false end
  -- 官方签名 http.get(url[, options][, callback])，兼容省略 options 的固件
  local ok = pcall(h.get, url, {}, cb)
  if ok then return true end
  ok = pcall(h.get, url, cb)
  return ok
end

function M.available()
  local h = rawget(_G, "http")
  return (h and type(h.get) == "function") and true or false
end

-- 从 SSR 页面提取 JSON-LD，返回 items[{title,url}] 与官方中文名
local function parse(body)
  if type(body) ~= "string" then return nil end
  local i = body:find("application/ld+json", 1, true)
  if not i then return nil end
  local a = body:find(">", i)
  local b = body:find("</script>", a or i, true)
  if not (a and b and b > a) then return nil end
  local doc = decode_json(body:sub(a + 1, b - 1))
  if not doc then return nil end
  local list = doc.mainEntity and doc.mainEntity.itemListElement or nil
  if type(list) ~= "table" then return nil end
  local out, seen = {}, {}
  for _, it in ipairs(list) do
    if type(it) == "table" then
      local title, url = clean_title(it.name), trim(it.url)
      if title ~= "" and url ~= "" and not seen[title] then
        seen[title] = true
        out[#out + 1] = { title = title, url = url }
        if #out >= MAX_ITEMS then break end
      end
    end
  end
  if #out == 0 then return nil end
  -- 「腾讯网-天津」→「天津」；解析不到时由 main.lua 沿用配置名
  local cn = tostring(doc.name or ""):match("^腾讯网%-(.+)$")
  return out, (cn and cn ~= "" and cn) or nil
end

local function fire_update() if M.on_update then pcall(M.on_update) end end

local function saveCache()
  if not M.dir then return end
  local s = encode_json({ city = M.state.city, city_name = M.state.city_name,
                          updated = M.state.updated, items = M.state.items })
  if s then write_text(M.dir .. "/news_cache.json", s) end
end

-- 开机读取缓存：只有缓存城市与当前配置一致才采用，避免显示别的城市新闻
function M.loadCache()
  if not M.dir then return false end
  local doc = decode_json(read_text(M.dir .. "/news_cache.json"))
  if not doc or trim(doc.city) ~= M.city or type(doc.items) ~= "table" or #doc.items == 0 then
    return false
  end
  M.state.items = doc.items
  M.state.updated = trim(doc.updated)
  M.state.city = M.city
  M.state.city_name = trim(doc.city_name) ~= "" and trim(doc.city_name) or M.city_name
  M.state.source = "https://news.qq.com/d/" .. M.city
  M.state.status = "缓存"
  return true
end

local function fail(msg, retry)
  M.state.status = msg
  M.state.error = msg
  nextAt = nowms() + (retry or RETRY_MS)
  M.state.next_refresh = nextAt
  fire_update()
end

function M.refresh(force)
  if M.stopped or inflight then return false end
  if not M.available() then
    M.state.auto = false
    M.state.status = "固件无通用 HTTP"
    M.state.error = "http.get 不可用，使用内嵌数据"
    return false
  end
  local now = nowms()
  if not force and now < nextAt then return false end
  inflight = true
  M.state.auto = true
  M.state.status = "刷新中"
  M.state.error = ""
  local city = M.city
  local url = "https://news.qq.com/d/" .. city
  local ok = httpGet(url, function(code, body)
    inflight = false
    if M.stopped or city ~= M.city then return end   -- 城市已切换则丢弃旧响应
    if code ~= 200 then fail("HTTP " .. string.format("%d", tonumber(code) or 0)); return end
    local items, cn = parse(gunzip(body))
    if not items then fail("解析失败"); return end
    M.state.items = items
    M.state.updated = stamp()
    M.state.city = city
    M.state.city_name = cn or M.city_name
    M.state.source = url
    M.state.status = "已刷新"
    M.state.error = ""
    M.state.last_refresh = nowms()
    nextAt = M.state.last_refresh + M.interval
    M.state.next_refresh = nextAt
    saveCache()
    fire_update()
  end)
  if not ok then
    inflight = false
    fail("请求发起失败")
    return false
  end
  return true
end

-- 由主定时器每 1s 调用；内部按 12 小时周期判断是否真的发请求
function M.tick()
  if M.stopped or inflight then return end
  if nowms() >= nextAt then M.refresh() end
end

-- 管理页切换城市后立即按新频道刷新（force 忽略周期）
function M.setCity(key, name)
  M.city = trim(key)
  M.city_name = trim(name)
  if M.city == "" then M.city = "dg" end
  if M.city_name == "" then M.city_name = M.city end
  M.state.city = M.city
  M.state.city_name = M.city_name
  nextAt = 0
  if M.available() then M.refresh(true) end
  fire_update()
end

function M.stop() M.stopped = true end

return M
