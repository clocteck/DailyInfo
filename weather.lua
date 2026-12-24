-- DailyInfo 天气数据模块
-- 数据源：HoloCubic 固件内置 CubicServer 代理 → 和风天气(QWeather)
-- 参考官方 weather 应用：https://github.com/clocteck/holocubic-apps/tree/main/weather
-- 接口：/v1/weather/cities、/v1/weather/now、/v1/weather/3d
-- 与官方应用一致：城市取 /sd/apps/settings.json 的 weather_address，
-- 先用 cities 把城市名解析成 location id，再查实况与三日预报。
local M = {}

local SETTINGS_PATH = "/sd/apps/settings.json"
local DEFAULT_CITY  = "东莞"
local CITY_PATH     = "/v1/weather/cities"
local NOW_PATH      = "/v1/weather/now"
local D3_PATH       = "/v1/weather/3d"
local LANG          = "zh"
local NOW_MS        = 60000        -- 实况刷新间隔
local FORECAST_MS   = 10 * 60000   -- 预报刷新间隔
local RETRY_MS      = 30000        -- 失败重试间隔

M.dir = nil
M.city = DEFAULT_CITY
M.location_id = nil
M.location_raw = nil
M.stopped = false
M.on_update = nil   -- 由 main.lua 注入：数据到位后重绘

M.state = {
  valid = false, temp = nil, text = "--", humidity = nil, code = "",
  wind_speed = nil, wind_scale = "", wind_dir = "",
  city = DEFAULT_CITY, days = {}, updated = "", error = "",
}

local inflight = { city = false, now = false, fc = false }
local waiters = {}   -- 城市解析期间排队的请求
local lastNow, lastFc = -1e9, -1e9

local function trim(s) return tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "") end

local function url_encode(s)
  return (tostring(s or ""):gsub("([^%w%-%.%_%~])", function(c)
    return string.format("%%%02X", string.byte(c))
  end))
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

-- CubicServer 返回体可能是 gzip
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
      local h = t.hour or t.tm_hour or t.h or 0
      local mi = t.min or t.tm_min or 0
      return string.format("%02d:%02d", h, mi)
    end
  end
  return ""
end

local function get(path, cb)
  local cs = rawget(_G, "http") and http.cubicserver
  if not (cs and cs.get) then cb(0, nil); return false end
  local ok = pcall(cs.get, path, "Accept-Encoding: gzip\r\n", function(code, body)
    if M.stopped then return end
    cb(code, gunzip(body))
  end)
  if not ok then cb(0, nil) end
  return ok
end

local function fire_update() if M.on_update then pcall(M.on_update) end end

-- 目标城市：优先应用配置，其次设备 settings.json，最后默认东莞
function M.loadCity()
  local doc = decode_json(read_text(SETTINGS_PATH)) or {}
  local raw = trim(doc.weather_address or doc.weatherAddress)
  if raw == "" then raw = DEFAULT_CITY end
  return raw
end

-- 读取本应用缓存的 location id（不修改共享的 settings.json）
function M.loadCache()
  if not M.dir then return end
  local doc = decode_json(read_text(M.dir .. "/weather_cache.json"))
  if doc and doc.raw == M.city and trim(doc.id) ~= "" then
    M.location_id = trim(doc.id)
    M.location_raw = doc.raw
    if trim(doc.city) ~= "" then M.state.city = trim(doc.city) end
  end
end

local function resolveCity()
  local raw = M.city
  inflight.city = true
  local url = CITY_PATH .. "?location=" .. url_encode(raw) .. "&number=1&lang=" .. LANG
  get(url, function(code, plain)
    inflight.city = false
    local cbs = waiters
    waiters = {}
    local id = ""
    if M.city == raw and code == 200 then  -- 城市已切换则丢弃旧响应
      local doc = decode_json(plain)
      local loc = doc and (doc.locations or doc.location)
      local first = (type(loc) == "table") and loc[1] or nil
      id = (type(first) == "table") and trim(first.id) or ""
      if id == "" and raw:match("^%d+$") then id = raw end
      if tostring(doc and doc.code or "") ~= "200" and id == "" then id = "" end
      if id ~= "" then
        M.location_id, M.location_raw = id, raw
        local name = (type(first) == "table") and trim(first.name) or ""
        M.state.city = (name ~= "" and name) or raw
        if M.dir then
          local s = encode_json({ raw = raw, id = id, city = M.state.city })
          if s then write_text(M.dir .. "/weather_cache.json", s) end
        end
      end
    end
    if id == "" then
      -- 解析失败：节流，避免每秒重复请求
      local n = nowms()
      lastNow = n - NOW_MS + RETRY_MS
      lastFc = n - FORECAST_MS + RETRY_MS
    end
    for _, cb in ipairs(cbs) do pcall(cb, id ~= "" and id or nil) end
  end)
end

local function ensureLocation(cb)
  if M.location_id and M.location_raw == M.city then cb(M.location_id); return end
  waiters[#waiters + 1] = cb
  if not inflight.city then resolveCity() end
end

local function requestNow(id)
  inflight.now = true
  local url = NOW_PATH .. "?location=" .. url_encode(id) .. "&unit=m&lang=" .. LANG
  get(url, function(code, plain)
    inflight.now = false
    lastNow = nowms()
    if not M.location_raw or M.location_raw ~= M.city then return end
    if code ~= 200 then
      M.state.error = "实况 HTTP " .. tostring(code)
      lastNow = lastNow - NOW_MS + RETRY_MS
      return
    end
    local doc = decode_json(plain)
    local now = doc and doc.now
    if tostring(doc and doc.code or "") ~= "200" or type(now) ~= "table" then
      M.state.error = "实况 API " .. tostring(doc and doc.code)
      lastNow = lastNow - NOW_MS + RETRY_MS
      return
    end
    M.state.valid = true
    M.state.temp = tonumber(now.temp)
    M.state.text = tostring(now.text or "--")
    M.state.humidity = tonumber(now.humidity)
    M.state.wind_speed = tonumber(now.windSpeed)      -- km/h
    M.state.wind_scale = tostring(now.windScale or "") -- 和风风力等级，如 "3"
    M.state.wind_dir = tostring(now.windDir or "")    -- 风向，如 "东北风"
    M.state.code = tostring(now.icon or "")
    M.state.updated = stamp()
    M.state.error = ""
    fire_update()
  end)
end

local function requestForecast(id)
  inflight.fc = true
  local url = D3_PATH .. "?location=" .. url_encode(id) .. "&unit=m&lang=" .. LANG
  get(url, function(code, plain)
    inflight.fc = false
    lastFc = nowms()
    if not M.location_raw or M.location_raw ~= M.city then return end
    if code ~= 200 then
      lastFc = lastFc - FORECAST_MS + RETRY_MS
      return
    end
    local doc = decode_json(plain)
    local daily = doc and doc.daily
    if tostring(doc and doc.code or "") ~= "200" or type(daily) ~= "table" then
      lastFc = lastFc - FORECAST_MS + RETRY_MS
      return
    end
    local days = {}
    for i = 1, 3 do
      local d = daily[i]
      if type(d) == "table" then
        days[#days + 1] = {
          date = tostring(d.fxDate or ""),
          hi = tonumber(d.tempMax), lo = tonumber(d.tempMin),
          text = tostring(d.textDay or d.textNight or "--"),
          code = tostring(d.iconDay or d.iconNight or ""),
        }
      end
    end
    if #days > 0 then M.state.days = days; fire_update() end
  end)
end

function M.requestNow()
  if inflight.now then return end
  inflight.now = true
  ensureLocation(function(id)
    if id then requestNow(id)
    else inflight.now = false; M.state.error = "城市解析失败" end
  end)
end

function M.requestForecast()
  if inflight.fc then return end
  inflight.fc = true
  ensureLocation(function(id)
    if id then requestForecast(id) else inflight.fc = false end
  end)
end

-- 城市变更后清缓存并立即重取
function M.setCity(city)
  city = trim(city)
  if city == "" or city == M.city then return false end
  M.city = city
  M.location_id, M.location_raw = nil, nil
  M.state.city = city
  M.state.valid = false
  M.state.temp, M.state.text, M.state.code = nil, "--", ""
  M.state.humidity, M.state.wind_speed = nil, nil
  M.state.wind_scale, M.state.wind_dir = "", ""
  M.state.days, M.state.error, M.state.updated = {}, "", ""
  lastNow, lastFc = -1e9, -1e9
  M.tick()
  return true
end

-- 由 main.lua 每秒调用一次
function M.tick()
  if M.stopped then return end
  local n = nowms()
  if n - lastNow >= NOW_MS then M.requestNow() end
  if n - lastFc >= FORECAST_MS then M.requestForecast() end
end

function M.stop()
  M.stopped = true
  M.on_update = nil
end

return M
