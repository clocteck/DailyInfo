-- 时间工具：优先使用官方 time 模块（NTP / 时区 / 日历转换），纯算法作旧固件兜底
-- 官方接口参考：https://www.holocubic.com/api.html  →  time
--   time.get() → sec, usec ; time.getlocal() → table ; time.epoch2cal(sec) → table
--   time.settimezone(tz) ; time.initntp([server]) ; time.set(sec)
local M = {}

local T = rawget(_G, "time")
local hasTime = type(T) == "table"

local function isLeap(y) return (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0 end
local MD = {31,28,31,30,31,30,31,31,30,31,30,31}
local function mdays(y,m) if m == 2 and isLeap(y) then return 29 end return MD[m] end

-- 1970-01-01 起的天数 -> 年月日
local function daysToDate(z)
  local y = 1970
  while true do
    local dy = isLeap(y) and 366 or 365
    if z < dy then break end
    z = z - dy; y = y + 1
  end
  local m = 1
  while true do
    local dm = mdays(y,m)
    if z < dm then break end
    z = z - dm; m = m + 1
  end
  return y, m, z + 1
end
-- 年月日 -> 1970-01-01 起的天数
local function dateToDays(y,m,d)
  local days = 0
  for yy = 1970, y-1 do days = days + (isLeap(yy) and 366 or 365) end
  for mm = 1, m-1 do days = days + mdays(y,mm) end
  return days + d - 1
end

-- 星期：0=周日 ... 6=周六
function M.weekday(y,m,d) return (dateToDays(y,m,d) + 4) % 7 end
-- 星期：0=周一 ... 6=周日（月历用）
function M.weekdayMon(y,m,d) return (dateToDays(y,m,d) + 3) % 7 end
-- 某月天数
function M.monthDays(y,m) return mdays(y,m) end
-- 日期加减 n 天，返回 y,m,d（跨月跨年自动进位，不依赖 os.time/os.date）
function M.dateAdd(y,m,d,n)
  local z = dateToDays(y,m,d) + math.floor(n or 0)
  if z < 0 then return 1970, 1, 1 end
  return daysToDate(z)
end

-- UTC+8（北京时间）
local TZ_OFFSET = 8 * 3600
-- Unix 秒 -> {year,month,day,hour,min,sec,wday}，纯算法兜底
function M.parse(ts)
  ts = math.floor(ts or 0) + TZ_OFFSET
  local days = math.floor(ts / 86400)
  local rem = ts % 86400
  local y,m,d = daysToDate(days)
  return { year=y, month=m, day=d,
           hour=math.floor(rem/3600), min=math.floor((rem%3600)/60),
           sec=rem % 60, wday=(days+4) % 7 }
end

-- 把官方日历表的各种字段名统一成 {year,month,day,hour,min,sec,wday}
local function normalize(c)
  if type(c) ~= "table" then return nil end
  local y  = c.year or c.tm_year or c.Y
  local mo = c.month or c.mon or c.tm_mon or c.M
  local d  = c.day or c.mday or c.tm_mday or c.D
  local h  = c.hour or c.tm_hour or c.h
  local mi = c.min or c.tm_min
  local s  = c.sec or c.tm_sec
  if not (y and mo and d) then return nil end
  -- 有些固件 tm_year = 年-1900，tm_mon = 0..11
  if c.tm_year and y < 1900 then y = y + 1900 end
  if c.tm_mon and mo >= 0 and mo <= 11 then mo = mo + 1 end
  return { year=y, month=mo, day=d, hour=h or 0, min=mi or 0, sec=s or 0,
           wday=M.weekday(y,mo,d) }
end

local fallbackBase = 1797771600   -- 2026-12-20 21:00 (UTC+8)，无 time 模块时的构建基准
local fallbackMs = 0
local function nowMs()
  if type(millis) == "function" then return millis() end
  if T and T.get then local s = T.get(); if s then return s * 1000 end end
  return 0
end

-- 当前 Unix 秒
function M.now()
  if hasTime and T.get then
    local ok, sec = pcall(T.get)
    if ok and type(sec) == "number" and sec > 1000000 then return sec end
  end
  return fallbackBase + math.floor((nowMs() - fallbackMs) / 1000)
end

-- 当前本地日历表
function M.nowTable()
  if hasTime and T.getlocal then
    local ok, c = pcall(T.getlocal)
    local n = ok and normalize(c)
    if n then return n end
  end
  if hasTime and T.epoch2cal then
    local ok, c = pcall(T.epoch2cal, M.now())
    local n = ok and normalize(c)
    if n then return n end
  end
  return M.parse(M.now())
end

-- 手动设置系统时间（WebUI 校时用）；返回是否成功
function M.setNow(sec)
  if not sec or sec < 1000000 then return false end
  if hasTime and T.set then local ok = pcall(T.set, sec); if ok then return true end end
  fallbackBase, fallbackMs = sec, nowMs()
  return true
end

-- 启动 NTP 自动对时 + 设置东八区时区
function M.initNtp()
  if not hasTime then return false, "no time module" end
  if T.settimezone then pcall(T.settimezone, "CST-8") end
  if T.initntp then pcall(T.initntp) end
  return true
end

function M.ntpEnabled()
  if hasTime and T.ntpenabled then
    local ok, v = pcall(T.ntpenabled)
    if ok then return v and true or false end
  end
  return false
end

return M
