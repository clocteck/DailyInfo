-- 农历转换（1900-2100），从网页版 lunar.js 移植
-- 注意：Lua 数组 1-based，LUNAR_INFO[1] 对应 1900 年，故索引统一为 y-1899（JS 版是 y-1900）
-- 数据为每年压缩编码：高4位=闰月天数(0=29,1=30)，中4位=闰几月，低12位=正月到腊月大小月(1=30天)
local M = {}

local LUNAR_INFO = {
  0x04bd8,0x04ae0,0x0a570,0x054d5,0x0d260,0x0d950,0x16554,0x056a0,0x09ad0,0x055d2,--1900-1909
  0x04ae0,0x0a5b6,0x0a4d0,0x0d250,0x1d255,0x0b540,0x0d6a0,0x0ada2,0x095b0,0x14977,--1910-1919
  0x04970,0x0a4b0,0x0b4b5,0x06a50,0x06d40,0x1ab54,0x02b60,0x09570,0x052f2,0x04970,--1920-1929
  0x06566,0x0d4a0,0x0ea50,0x06e95,0x05ad0,0x02b60,0x186e3,0x092e0,0x1c8d7,0x0c950,--1930-1939
  0x0d4a0,0x1d8a6,0x0b550,0x056a0,0x1a5b4,0x025d0,0x092d0,0x0d2b2,0x0a950,0x0b557,--1940-1949
  0x06ca0,0x0b550,0x15355,0x04da0,0x0a5d0,0x14573,0x052d0,0x0a9a8,0x0e950,0x06aa0,--1950-1959
  0x0aea6,0x0ab50,0x04b60,0x0aae4,0x0a570,0x05260,0x0f263,0x0d950,0x05b57,0x056a0,--1960-1969
  0x096d0,0x04dd5,0x04ad0,0x0a4d0,0x0d4d4,0x0d250,0x0d558,0x0b540,0x0b5a0,0x195a6,--1970-1979
  0x095b0,0x049b0,0x0a974,0x0a4b0,0x0b27a,0x06a50,0x06d40,0x0af46,0x0ab60,0x09570,--1980-1989
  0x04af5,0x04970,0x064b0,0x074a3,0x0ea50,0x06b58,0x055c0,0x0ab60,0x096d5,0x092e0,--1990-1999
  0x0c960,0x0d954,0x0d4a0,0x0da50,0x07552,0x056a0,0x0abb7,0x025d0,0x092d0,0x0cab5,--2000-2009
  0x0a950,0x0b4a0,0x0baa4,0x0ad50,0x055d9,0x04ba0,0x0a5b0,0x15176,0x052b0,0x0a930,--2010-2019
  0x07954,0x06aa0,0x0ad50,0x05b52,0x04b60,0x0a6e6,0x0a4e0,0x0d260,0x0ea65,0x0d530,--2020-2029
  0x05aa0,0x076a3,0x096d0,0x04bd7,0x04ad0,0x0a4d0,0x1d0b6,0x0d250,0x0d520,0x0dd45,--2030-2039
  0x0b5a0,0x056d0,0x055b2,0x049b0,0x0a577,0x0a4b0,0x0aa50,0x1b255,0x06d20,0x0ada0,--2040-2049
  0x14b63,0x09370,0x049f8,0x04970,0x064b0,0x168a6,0x0ea50,0x06b20,0x1a6c4,0x0aae0,--2050-2059
  0x0a2e0,0x0d2e3,0x0c960,0x0d557,0x0d4a0,0x0da50,0x05d55,0x056a0,0x0a6d0,0x055d4,--2060-2069
  0x052d0,0x0a9b8,0x0a950,0x0b4a0,0x0b6a6,0x0ad50,0x055a0,0x0aba4,0x0a5b0,0x052b0,--2070-2079
  0x0b273,0x06930,0x07337,0x06aa0,0x0ad50,0x14b55,0x04b60,0x0a570,0x054e4,0x0d160,--2080-2089
  0x0e968,0x0d520,0x0daa0,0x16aa6,0x056d0,0x04ae0,0x0a9d4,0x0a2d0,0x0d150,0x0f252,--2090-2099
  0x0d520 --2100
}
local CN_NUM = {'零','一','二','三','四','五','六','七','八','九','十'}
local MONTHS = {'正','二','三','四','五','六','七','八','九','十','冬','腊'}
local DAY1 = {'初','十','廿','三'}
local GAN = {'甲','乙','丙','丁','戊','己','庚','辛','壬','癸'}
local ZHI = {'子','丑','寅','卯','辰','巳','午','未','申','酉','戌','亥'}
local SX = {'鼠','牛','虎','兔','龙','蛇','马','羊','猴','鸡','狗','猪'}
-- 0x10000>>m（m=1..12）对应的位值，用取模模拟位与，避免依赖位运算库
local MONTH_BITS = {32768,16384,8192,4096,2048,1024,512,256,128,64,32,16}
-- 越界年份安全回退，保证所有算术都不会拿到 nil（月历翻月/边界日期可能触发）
local function info(y) return LUNAR_INFO[y-1899] or 0 end

local function leapMonth(y) return info(y) % 16 end
local function leapDays(y)
  if leapMonth(y)==0 then return 0 end
  return (info(y) % 131072 >= 65536) and 30 or 29
end
local function monthDays(y,m)
  local b = MONTH_BITS[m]
  if not b then return 29 end
  return (info(y) % (b*2) >= b) and 30 or 29
end
local function yearDays(y)
  local sum=348
  local inf=info(y)
  local i=32768
  while i>8 do
    if inf % (i*2) >= i then sum=sum+1 end
    i=math.floor(i/2)
  end
  return sum+leapDays(y)
end
local function toChinaDay(d)
  -- 超出 1900-01-31~2100 数据范围时 solarToLunar 会给出无效日，做防御避免拼接崩溃
  if type(d)~='number' or d<1 or d>30 then return '初一' end
  if d==10 then return '初十' end
  if d==20 then return '二十' end
  if d==30 then return '三十' end
  return DAY1[math.floor(d/10)+1]..CN_NUM[d%10+1]
end

-- 公历日期转“距 1900-01-31 的天数”（不依赖 Date.UTC）
local function daysFrom1900(y,m,d)
  -- 先算距 1900-01-01 的天数，再减 30（到 01-31）
  local function isLeap(yy) return (yy%4==0 and yy%100~=0) or yy%400==0 end
  local mdays={31,28,31,30,31,30,31,31,30,31,30,31}
  local days=0
  for yy=1900,y-1 do days=days+(isLeap(yy) and 366 or 365) end
  for mm=1,m-1 do
    days=days+mdays[mm]
    if mm==2 and isLeap(y) then days=days+1 end
  end
  days=days+d-1
  return days-30 -- 1900-01-31 为 0
end

-- 公历 -> 农历；m: 1-12
function M.solarToLunar(y,m,d)
  local offset=daysFrom1900(y,m,d)
  local i,temp=1900,0
  while i<=2100 and offset>0 do
    temp=yearDays(i); offset=offset-temp; i=i+1
  end
  if offset<0 then offset=offset+temp; i=i-1 end
  local ly=i
  if ly<1900 then ly=1900 elseif ly>2100 then ly=2100 end
  local leap=leapMonth(ly)
  local isLeap,lm=false,1
  i=1
  while i<13 and offset>0 do
    if leap>0 and i==leap+1 and not isLeap then
      i=i-1; isLeap=true; temp=leapDays(ly)
    else
      temp=monthDays(ly,i)
    end
    if isLeap and i==leap+1 then isLeap=false end
    offset=offset-temp; i=i+1
  end
  if offset==0 and leap>0 and i==leap+1 then
    if isLeap then isLeap=false else isLeap=true; i=i-1 end
  end
  if offset<0 then offset=offset+temp; i=i-1 end
  local ld=offset+1
  return {
    y=ly, m=i, d=ld, isLeap=isLeap,
    gz=GAN[(ly-4)%10+1]..ZHI[(ly-4)%12+1],
    sx=SX[(ly-4)%12+1]
  }
end

local LUNAR_FEST={['1-1']='春节',['1-15']='元宵',['2-2']='龙抬头',['5-5']='端午',['7-7']='七夕',['8-15']='中秋',['9-9']='重阳',['12-8']='腊八'}
local SOLAR_FEST={['1-1']='元旦',['2-14']='情人节',['3-8']='妇女节',['3-12']='植树节',['4-1']='愚人节',['5-1']='劳动节',['5-4']='青年节',['6-1']='儿童节',['7-1']='建党节',['8-1']='建军节',['9-10']='教师节',['10-1']='国庆',['12-24']='平安夜',['12-25']='圣诞'}

-- 某公历日显示的农历短标签 -> {text, fest}
function M.label(y,m,d)
  local l=M.solarToLunar(y,m,d)
  local sKey=m..'-'..d
  if SOLAR_FEST[sKey] then return {text=SOLAR_FEST[sKey],fest=true} end
  local lKey=l.m..'-'..l.d
  if LUNAR_FEST[lKey] and not l.isLeap then return {text=LUNAR_FEST[lKey],fest=true} end
  if l.m==12 and not l.isLeap then
    local ny,nm,nd=y,m,d+1
    local dim={31,28,31,30,31,30,31,31,30,31,30,31}
    if (ny%4==0 and ny%100~=0) or ny%400==0 then dim[2]=29 end
    if nd>dim[nm] then nd=1; nm=nm+1; if nm>12 then nm=1; ny=ny+1 end end
    local nl=M.solarToLunar(ny,nm,nd)
    if nl.m==1 and nl.d==1 then return {text='除夕',fest=true} end
  end
  if l.d==1 then return {text=(l.isLeap and '闰' or '')..(MONTHS[l.m] or '')..'月',fest=false} end
  return {text=toChinaDay(l.d),fest=false}
end

-- 完整农历短串（首页顶部用）：优先节日，否则「(闰)X月初X」如「冬月十二」
function M.full(y,m,d)
  local lab=M.label(y,m,d)
  if lab.fest then return lab.text end
  local l=M.solarToLunar(y,m,d)
  return (l.isLeap and '闰' or '')..(MONTHS[l.m] or '')..'月'..toChinaDay(l.d)
end

M.yearDays=yearDays
return M
