-- DailyInfo for ClocTeck HoloCubic
-- 320x240 / Lua + LVGL 8.3 / 单前景应用
-- 移植自网页版 index.html：天气 / 提醒待办 / 东莞新闻top10 / 农历月历
-- 天气数据源：官方 weather 应用的 CubicServer 代理（和风天气）

local APP = { VERSION = "2.2.0" }
local SCREEN_W, SCREEN_H = 320, 240
local TICK_MS = 60
local APP_DIR = assert(app.current().entry:match("^(.*)/[^/]+$"), "Invalid app entry")

local lunar = dofile(APP_DIR .. "/lunar.lua")
local newsData = dofile(APP_DIR .. "/news_data.lua")
local clock = dofile(APP_DIR .. "/clock.lua")
local weather = dofile(APP_DIR .. "/weather.lua")
local news = dofile(APP_DIR .. "/news.lua")

local root = lv_scr_act()
if lv_obj_clean then pcall(lv_obj_clean, root) end

local function clamp(v, lo, hi) if v < lo then return lo end if v > hi then return hi end return v end

-- ---------- LVGL 能力探测（兼容不同固件绑定） ----------
local PART_MAIN = rawget(_G, "LV_PART_MAIN") or 0
local DEF = rawget(_G, "LV_STATE_DEFAULT") or rawget(_G, "LV_STATE_DEF") or 0
local ALIGN_LEFT = rawget(_G, "LV_TEXT_ALIGN_LEFT") or 0
local ALIGN_CENTER = rawget(_G, "LV_TEXT_ALIGN_CENTER") or 1
local ALIGN_RIGHT = rawget(_G, "LV_TEXT_ALIGN_RIGHT") or 2

local fn_fill   = rawget(_G, "lv_canvas_fill_bg") or rawget(_G, "lv_canvas_fill")
local fn_begin  = rawget(_G, "lv_canvas_frame_begin") or rawget(_G, "lv_canvas_begin")
local fn_finish = rawget(_G, "lv_canvas_frame_end") or rawget(_G, "lv_canvas_end")
local fn_rect   = rawget(_G, "lv_canvas_draw_rect")
local fn_line   = rawget(_G, "lv_canvas_draw_line")
local fn_text   = rawget(_G, "lv_canvas_draw_text")
local fn_create = rawget(_G, "lv_canvas_create")
local fn_fontload = rawget(_G, "lv_font_load")
local fn_fontfree = rawget(_G, "lv_font_free")

local canvas = nil
if fn_create then
  local fmt = rawget(_G, "LV_IMG_CF_TRUE_COLOR") or rawget(_G, "CANVAS_FMT_TRUE_COLOR")
  local ok, c = pcall(function()
    if fmt then return fn_create(root, SCREEN_W, SCREEN_H, fmt) end
    return fn_create(root, SCREEN_W, SCREEN_H)
  end)
  if ok and c then canvas = c end
end
if not canvas then
  if lv_label_create and lv_label_set_text then
    local ok, lab = pcall(lv_label_create, root)
    if ok and lab then pcall(lv_label_set_text, lab, "Canvas unavailable") end
  end
  return
end
if lv_obj_set_pos then pcall(lv_obj_set_pos, canvas, 0, 0) end

-- 中文字库：实机上 lv_canvas_draw_text 的 dsc.font_size 不生效，字号由字库 bin 决定
-- （官方 weather 应用也是 weather_tiny_10/weather_ui_zh_cn_12/weather_ui_zh_cn_16 多套字库，
--  并用 weather_time_40.bin 单独放大时间）。因此按 8/10/12/16/28 五档分别加载，
-- TXT 的 size 即真实字号档，用于选 handle 和算文字宽度；8px 给月历农历、28px 给首页时间。
local font_handles = {}
local fonts = {}
local function loadFont(name)
  if not fn_fontload then return nil end
  local ok, h = pcall(fn_fontload, APP_DIR .. "/font/" .. name)
  if ok and type(h) == "number" and h > 0 then
    font_handles[#font_handles+1] = h
    return h
  end
  return nil
end
fonts[8] = loadFont("dailyinfo_8.bin")      -- 月历农历专用小字
fonts[10] = loadFont("dailyinfo_10.bin")
fonts[12] = loadFont("dailyinfo.bin") or loadFont("dailyinfo_12.bin")
fonts[16] = loadFont("dailyinfo_16.bin")
-- 28px 专用大字库，只给首页时间用（官方 weather 用 weather_time_40.bin 单独放大时间）。
-- 缺该字库时 TXT 传 nil，fontFor() 自动回退到内置 Montserrat 大字体，版面不会塌。
fonts[28] = loadFont("dailyinfo_28.bin")
local bigFont = rawget(_G, "LV_FONT_MONTSERRAT_28") or rawget(_G, "LV_FONT_MONTSERRAT_24")
                or rawget(_G, "LV_FONT_MONTSERRAT_20")

local rect_dsc = { bg_color = 0, bg_opa = 255, radius = 0, border_width = 0,
                   border_color = 0, border_opa = 255 }
local line_dsc = { color = 0, opa = 255, width = 1 }
local text_dsc = { color = 0xFFFFFF, opa = 255, font_size = 12,
                   font_handle = nil, align = ALIGN_LEFT }
-- 名义字号档 -> 已加载的字库 handle（缺档自动回退到最接近的一档）
local function fontFor(size, font)
  if font then return font end
  if size <= 8 then return fonts[8] or fonts[10] or fonts[12]
  elseif size <= 10 then return fonts[10] or fonts[12]
  elseif size <= 14 then return fonts[12] or fonts[10]
  elseif size <= 18 then return fonts[16] or fonts[12]
  else return bigFont or fonts[16] or fonts[12] end
end
local rect_mode, line_mode = 0, 0
do
  if fn_rect then
    local ok = pcall(fn_rect, canvas, 0, 0, 1, 1, rect_dsc)
    if ok then rect_mode = 1 else
      local ok2 = pcall(fn_rect, canvas, 0, 0, 1, 1, 0x000000, 255)
      if ok2 then rect_mode = 2 end
    end
  end
  if fn_line then
    local ok = pcall(fn_line, canvas, { 0, 0, 1, 1 }, 2, line_dsc)
    if ok then line_mode = 1 else
      local ok2 = pcall(fn_line, canvas, 0, 0, 1, 1, 0xFFFFFF, 255, 1)
      if ok2 then line_mode = 2 end
    end
  end
end

-- ---------- 绘图原语 ----------
local function R(x, y, w, h, color, opa, radius, border, bw)
  if not fn_rect or rect_mode == 0 then return end
  x, y, w, h = math.floor(x), math.floor(y), math.floor(w), math.floor(h)
  if w < 1 or h < 1 then return end
  opa = opa or 255
  if rect_mode == 1 then
    rect_dsc.bg_color = color or 0; rect_dsc.bg_opa = opa
    rect_dsc.radius = radius or 0; rect_dsc.border_width = bw or 0
    rect_dsc.border_color = border or 0; rect_dsc.border_opa = opa
    fn_rect(canvas, x, y, w, h, rect_dsc)
  else
    fn_rect(canvas, x, y, w, h, color or 0, opa)
  end
end
local function L(x1, y1, x2, y2, color, width, opa)
  if not fn_line or line_mode == 0 then return end
  x1, y1, x2, y2 = math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2)
  width, opa = width or 1, opa or 255
  if line_mode == 1 then
    line_dsc.color = color or 0xFFFFFF; line_dsc.width = width; line_dsc.opa = opa
    fn_line(canvas, { x1, y1, x2, y2 }, 2, line_dsc)
  else
    fn_line(canvas, x1, y1, x2, y2, color or 0xFFFFFF, opa, width)
  end
end
local function TXT(x, y, maxw, text, color, size, font, align)
  if not fn_text then return end
  size = size or 12
  text_dsc.color = color or 0xFFFFFF; text_dsc.opa = 255
  text_dsc.font_size = size
  text_dsc.font_handle = fontFor(size, font)
  text_dsc.align = align or ALIGN_LEFT
  fn_text(canvas, math.floor(x), math.floor(y), math.floor(maxw), tostring(text), text_dsc)
end
-- 中文按字号等宽、ASCII 约 0.6 字号（向上取整偏保守，保证裁剪后不会被 LVGL 折行）
local function textWidth(s, size)
  size = size or 12
  local n, i = 0, 1
  while i <= #s do
    local b = s:byte(i)
    if b >= 128 then n = n + size; i = i + (b < 224 and 2 or 3)
    else n = n + math.ceil(size * 0.6); i = i + 1 end
  end
  return n
end
-- 按 UTF-8 字符安全截断，避免半个汉字
local function clipText(s, size, maxw)
  s = tostring(s or "")
  if textWidth(s, size) <= maxw then return s end
  local out, i = "", 1
  while i <= #s do
    local b = s:byte(i)
    local step = (b >= 128) and ((b < 224) and 2 or 3) or 1
    local ch = s:sub(i, i + step - 1)
    if textWidth(out .. ch .. "...", size) > maxw then break end
    out = out .. ch
    i = i + step
  end
  return out .. "..."
end
-- 窄格内纯裁剪（不加省略号，用于月历农历等一个字的位置）
local function cutText(s, size, maxw)
  s = tostring(s or "")
  if textWidth(s, size) <= maxw then return s end
  local out, i = "", 1
  while i <= #s do
    local b = s:byte(i)
    local step = (b >= 128) and ((b < 224) and 2 or 3) or 1
    local ch = s:sub(i, i + step - 1)
    if textWidth(out .. ch, size) > maxw then break end
    out = out .. ch
    i = i + step
  end
  return out
end

-- ---------- 配色 ----------
-- 配色参考网页版 index.html .device：深蓝紫主渐变 + 右下橙光 rgba(251,146,60,.32)
-- 与左上靛蓝光 rgba(99,102,241,.28)。1.8.2 起把主渐变的蓝/紫分量与靛蓝光晕一起
-- 提上来（网页版在桌面屏上偏蓝紫，小屏实机按原值会显得近黑），卡片仍保持蓝灰以分层。
local C = {
  bg=0x1E1C50, bg2=0x171A44, card=0x20264E, card2=0x283060,
  stroke=0x303A5E, txt=0xF7F8FF, txt2=0x9AA5C8, txt3=0x5E6A91,
  green=0x34D399, amber=0xFBBF24, orange=0xFB923C, red=0xF87171,
  blue=0x60A5FA, violet=0xA78BFA, cyan=0x22D3EE, today=0xF59E0B,
  indigo=0x6366F1,
  -- 顶部专用冷白色系：时间与右侧天气共用，避免左右色差过大
  top=0xE9EDFF, top2=0xBFC8E6,
}

-- ---------- 数据层 ----------
local TODO_KEY = APP_DIR .. "/todos.json"
local CFG_KEY = APP_DIR .. "/config.json"
local defaultTodos = {
  {id=1, text="完成 Q4 产品路线图评审材料", tag="work", done=false},
  {id=2, text="复盘本周 A 股持仓", tag="finance", done=false},
  {id=3, text="整理 BSS 计费系统需求清单", tag="work", done=true},
  {id=4, text="预约周日体检", tag="life", done=false},
  {id=5, text="同步竞品分析结论给团队", tag="work", done=false},
}
local NEWS = newsData.items or {}
local NEWS_UPDATED = newsData.updated or ""
-- 内嵌兜底数据的真实城市（官方网页 window.channelInfo.channelKey 与中文名），
-- 由 PC 端 fetch_news.py --city <key> 抓取时写入；固定常量用于配置回退。
local DEFAULT_NEWS_CITY = newsData.city or "dg"
local DEFAULT_NEWS_NAME = newsData.city_name or "东莞"
-- 当前显示数据的城市：开机为内嵌兜底值，设备端刷新成功后随 news.state 更新
local NEWS_CITY_KEY = DEFAULT_NEWS_CITY
local NEWS_CITY_NAME = DEFAULT_NEWS_NAME
local tagName = { work="工作", life="生活", finance="理财" }
local tagColor = { work=C.blue, life=C.violet, finance=C.green }

local function jsonLoad(path, fallback)
  if not (file and file.getcontents) then return fallback end
  local ok, s = pcall(file.getcontents, path)
  if not ok or not s or s == "" then return fallback end
  if not sjson then return fallback end
  local ok2, v = pcall(sjson.decode, s)
  if ok2 and type(v) == "table" then return v end
  return fallback
end
local function jsonSave(path, val)
  if not (file and file.putcontents and sjson) then return end
  local ok, s = pcall(sjson.encode, val)
  if ok then pcall(file.putcontents, path, s) end
end

local todos = jsonLoad(TODO_KEY, defaultTodos)

-- 应用配置：天气城市 + 新闻城市（官方地方频道 channelKey）
local cfg = jsonLoad(CFG_KEY, {})
cfg.city = tostring(cfg.city or "")
cfg.news_city = tostring(cfg.news_city or NEWS_CITY_KEY)
cfg.news_city_name = tostring(cfg.news_city_name or NEWS_CITY_NAME)
local function saveCfg() jsonSave(CFG_KEY, cfg) end
local function saveTodos() jsonSave(TODO_KEY, todos) end

-- 天气模块初始化（城市：应用配置 > 设备 settings.json > 东莞）
weather.dir = APP_DIR
weather.city = (cfg.city ~= "" and cfg.city) or weather.loadCity()
weather.state.city = weather.city
weather.loadCache()

-- 新闻模块初始化：设备端每 12 小时自动刷新官方地方频道。
-- 固件无通用 http.get 时自动退回 news_data.lua 内嵌数据（见 news.lua 降级说明）。
news.dir = APP_DIR
news.city = cfg.news_city
news.city_name = cfg.news_city_name

-- ---------- 通用组件 ----------
-- 背景比照 index.html 的 .screen（1.8.2 起略带蓝紫）：165deg 线性渐变 + 右下橙/左上靛蓝径向光晕
-- + 120deg 斜向高光 + inset 暗角。Canvas 只有矩形/线，因此：
--   · 渐变用逐行插值的细色带（20 条，相邻色差 <2/255，看不出条带边界）
--   · 光晕按椭圆方程切成 2px 细带，透明度随距中心做双平方衰减
--   · 斜向高光用几条极低透明度斜线，暗角用边缘递减的半透明黑矩形
-- 颜色插值只用算术，不依赖 Lua 5.3 位运算符（固件 Lua 不保证支持）
-- 与网页版 #0f1530→#171636→#24183f 同色系、同方向，只把蓝/紫分量提亮一档，
-- 让 320×240 小屏上也能看出蓝紫调（原值在实机上接近纯黑）。
local BG_STOPS = { {0.00, 0x151A42}, {0.45, 0x1E1C50}, {1.00, 0x2E1E5C} }
local function mixColor(a, b, t)
  local function chan(c, div) return math.floor(c / div) % 256 end
  local r  = math.floor(chan(a,65536)*(1-t) + chan(b,65536)*t + 0.5)
  local g  = math.floor(chan(a,256)*(1-t) + chan(b,256)*t + 0.5)
  local bl = math.floor(chan(a,1)*(1-t) + chan(b,1)*t + 0.5)
  return r*65536 + g*256 + bl
end
local function bgColor(t)
  for i=2,#BG_STOPS do
    if t <= BG_STOPS[i][1] then
      local p0, p1 = BG_STOPS[i-1], BG_STOPS[i]
      return mixColor(p0[2], p1[2], (t-p0[1])/(p1[1]-p0[1]))
    end
  end
  return BG_STOPS[#BG_STOPS][2]
end
local function drawBackground()
  local BANDS = 20
  local band = math.ceil(SCREEN_H / BANDS)
  for i=1,BANDS do
    R(0, (i-1)*band, SCREEN_W, band+1, bgColor((i-0.5)/BANDS), 255)
  end
  -- 每条水平细带按椭圆方程取半宽、按距中心距离衰减透明度，近似径向渐变。
  -- 帧率吃紧时 step=3：比旧版 4 平滑（无色块边界），比 2 少约 1/3 矩形调用。
  local function glow(cx, cy, rx, ry, color, peak)
    local step = 3
    for y = math.max(0, math.floor(cy-ry)), math.min(SCREEN_H, math.ceil(cy+ry)), step do
      local dy = (y + step/2 - cy) / ry
      if dy > -1 and dy < 1 then
        local hw = rx * math.sqrt(1 - dy*dy)
        local x = math.max(0, math.floor(cx-hw))
        local w = math.min(SCREEN_W, math.ceil(cx+hw)) - x
        local d = math.abs(dy)
        local opa = math.floor(peak*(1-d)*(1-d))
        if w > 0 and opa > 0 then R(x, y, w, step, color, opa) end
      end
    end
  end
  -- 靛蓝光晕峰值 46→72、范围贴近网页版 55%×40%@15%/12%；橙光略降到 48，
  -- 让蓝紫成为主调、橙色只作右下角点缀，避免整体偏暖冲淡蓝紫。
  glow(250, 187, 150, 110, C.orange, 48)
  glow(52, 28, 168, 100, C.indigo, 72)
  -- 120deg 斜向白色高光，只覆盖左上区域，透明度 12/255 极淡（5 条，减负）
  for k=0,4 do
    L(24 + k*48, 0, 0, 18 + k*36, 0xFFFFFF, 1, 12)
  end
  -- 四边暗角：2 层 × 3px = 6px，不越过 10px 外边距，卡片内部不受影响
  for _, v in ipairs({{0,46},{3,20}}) do
    local o, opa = v[1], v[2]
    R(o, o, SCREEN_W-2*o, 3, 0x000000, opa)
    R(o, SCREEN_H-o-3, SCREEN_W-2*o, 3, 0x000000, opa)
    R(o, o, 3, SCREEN_H-2*o, 0x000000, opa)
    R(SCREEN_W-o-3, o, 3, SCREEN_H-2*o, 0x000000, opa)
  end
end

local function cardBox(x, y, w, h)
  R(x, y, w, h, C.card, 235, 10, C.stroke, 1)  -- 网页版 .panel border-radius:10px
end

local function header(y, title, right)
  TXT(10, y, 200, title, C.txt, 12, nil)
  if right then TXT(230, y+1, 80, right, C.txt2, 10, nil, ALIGN_CENTER) end
  L(10, y+18, 310, y+18, C.stroke, 1, 200)
end

-- ---------- 卡通天气图标 ----------
-- Canvas 只有矩形/线，用「圆 = radius 等于半宽的圆角矩形」拼圆润造型。
-- 实机反馈低饱和浅色在深色背景上发灰、轮廓糊，故改为「深色描边 + 高饱和亮色主体
-- + 加粗线条」三重提升对比：每个主体先铺一层略大的深色圆角底勾边，再画亮色填充。
-- 小尺寸（预报）只保留大轮廓，大尺寸（顶部）才加笑脸细节。
local IC = {
  outline=0x1A2348, sun=0xFFC233, sunRay=0xFFD966, face=0x7A3F08,
  cloud=0xFFFFFF, shade=0x8FA0D0,
  drop=0x3FC0FF, snow=0xFFFFFF, bolt=0xFFD23F, fog=0xDDE6FA,
}
local function circle(cx, cy, r, color)
  R(cx-r, cy-r, 2*r, 2*r, color, 255, math.floor(r))
end
-- 深色勾边圆：只多一次矩形调用，换来任何背景上都清晰的轮廓
local function circleO(cx, cy, r, color)
  circle(cx, cy, r+1.1, IC.outline)
  circle(cx, cy, r, color)
end
local function sunFace(cx, cy, s, lw)
  circleO(cx, cy, 4*s, IC.sun)
  -- 8 道粗光芒（≥3px），小屏上不再发虚
  for a=0,7 do
    local ang = a*math.pi/4
    L(cx+math.cos(ang)*5.8*s, cy+math.sin(ang)*5.8*s,
      cx+math.cos(ang)*8.4*s, cy+math.sin(ang)*8.4*s, IC.sunRay, lw, 255)
  end
end
-- 轻量云：平底 + 三个错落圆弧，深色整体外扩 1.2*s 形成连续描边。
-- 旧版「大胶囊底 + 三颗圆球 + 阴影胶囊」层层堆叠，实机显臃肿；新版去掉阴影块、
-- 底条由胶囊改扁矩形（底边干净的水平线），高度压到 9.6*s（旧版约 13.7*s）。
local function cloudBody(cx, cy, s, col)
  local o = 1.2*s
  local rad = math.max(1, math.floor(2*s))
  -- 深色轮廓（先整体铺一层，亮色内嵌后自然留出一圈描边）
  R(cx-7*s-o, cy-0.6*s-o, 14*s+2*o, 4.2*s+2*o, IC.outline, 255, rad)
  circle(cx-3.9*s, cy-0.8*s, 2.6*s+o, IC.outline)
  circle(cx+0.4*s, cy-2.4*s, 3.6*s+o, IC.outline)
  circle(cx+4.7*s, cy-0.2*s, 2.3*s+o, IC.outline)
  -- 亮色填充
  R(cx-7*s, cy-0.6*s, 14*s, 4.2*s, col, 255, rad)
  circle(cx-3.9*s, cy-0.8*s, 2.6*s, col)
  circle(cx+0.4*s, cy-2.4*s, 3.6*s, col)
  circle(cx+4.7*s, cy-0.2*s, 2.3*s, col)
end
local function wxIcon(cx, cy, kind, s)
  s = s or 1
  local lw = math.max(2, math.floor(2.5*s))
  if kind == "sunny" then
    sunFace(cx, cy, s, lw)
    if s >= 1.2 then  -- 只有顶部大图标画笑脸，预报小图标避免糊成一团
      circle(cx-1.5*s, cy-0.6*s, 1*s, IC.face)
      circle(cx+1.5*s, cy-0.6*s, 1*s, IC.face)
      L(cx-1.6*s, cy+1.7*s, cx+1.6*s, cy+1.7*s, IC.face, 2, 255)
    end
  elseif kind == "partly" then
    sunFace(cx-4*s, cy-3*s, 0.7*s, 2)
    cloudBody(cx+1*s, cy+1.5*s, s, IC.cloud)
  elseif kind == "cloudy" then
    -- 后层一片浅色小云（不勾深色边，避免小尺寸下变成一根深色小棍），
    -- 主云后画压住左下，只露出右上圆弧，形成两层云的层次
    R(cx+1.8*s, cy-3.6*s, 7.6*s, 2.6*s, IC.shade, 255, math.max(1, math.floor(1.3*s)))
    circle(cx+4.4*s, cy-3.6*s, 2.6*s, IC.shade)
    cloudBody(cx-1*s, cy+1*s, s, IC.cloud)
  elseif kind == "rain" or kind == "snow" or kind == "thunder" or kind == "fog" then
    cloudBody(cx, cy-1.5*s, s, IC.cloud)  -- 云底在 cy+2.1*s
    if kind == "rain" then
      for i=-1,1 do
        L(cx+i*4.5*s, cy+3.2*s, cx+i*4.5*s-1.5*s, cy+6.7*s, IC.drop, lw, 255)
      end
    elseif kind == "snow" then
      for i=-1,1 do circleO(cx+i*4.5*s, cy+4.3*s, 1.1*s, IC.snow) end
    elseif kind == "thunder" then
      L(cx+1*s, cy+2.8*s, cx-1.5*s, cy+5.3*s, IC.bolt, lw, 255)
      L(cx-1.5*s, cy+5.3*s, cx+1*s, cy+5.3*s, IC.bolt, lw, 255)
      L(cx+1*s, cy+5.3*s, cx-1*s, cy+7.8*s, IC.bolt, lw, 255)
    else
      for i=0,2 do
        L(cx-5*s, cy+3.2*s+i*2*s, cx+5*s, cy+3.2*s+i*2*s, IC.fog, 2, 255)
      end
    end
  end
end

-- 和风天气 icon 代码 → 卡通图标类型
local function iconKind(code)
  local n = tonumber(code) or 0
  if n == 302 or n == 303 or n == 304 then return "thunder" end
  if n >= 500 and n < 600 then return "fog" end
  if n >= 300 and n < 400 then return "rain" end
  if n >= 400 and n < 500 then return "snow" end
  if n == 100 or n == 150 then return "sunny" end
  if n == 104 or (n >= 151 and n <= 154) then return "cloudy" end
  return "partly"
end

local function tempText(v)
  if type(v) ~= "number" then return "--" end
  return tostring(math.floor(v + 0.5))
end

local WEEK_CN = {"日","一","二","三","四","五","六"}  -- nowTable().wday: 0=周日
local function weekdayText(t)
  return "周" .. (WEEK_CN[(t.wday or 0) % 7 + 1])
end
-- 风力：优先和风 windScale（3 → "3级"），否则按官方 weather app 的
-- windSpeed(km/h) 蒲福风级阈值表推算；都没有则 "--级"
local function windText(w)
  local s = tonumber(w.wind_scale or "")
  if s and s >= 0 then return tostring(math.floor(s)) .. "级" end
  local v = w.wind_speed
  if type(v) ~= "number" then return "--级" end
  local levels = { 1, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118 }
  local idx = 0
  while idx < #levels and v >= levels[idx+1] do idx = idx + 1 end
  return tostring(idx) .. "级"
end

-- ---------- 视图1：首页 ----------
local titleClock = "--:--"
local newsIdx = 1   -- 需在 drawHome 之前声明，否则闭包里取到的是全局 nil
local NEWS_EVERY = 3 -- 每 3 个 1000ms 主 tick 切一条新闻，即 3s
local newsTicks = 0
-- 比照 index.html 的 .home 网格：外边距 10、gap 5、卡片内边距 5px 7px、内容宽 300。
-- 实机字库 --size 是字号，实际渲染高比标称大 3~4px（10→13 / 12→15 / 16→20 / 22→26），
-- 且 10px 字库若缺失会退化成 12px。因此所有 y 坐标按「12px 字 = 15px 行高」排布，
-- 保证即使字库退化也不会重叠。纵向分区：顶部 50 / 预报 30 / 主区 129 / 新闻 20，间隙 4/4/3。
local PAD, CARD_GAP = 10, 5
local BOX_PX, BOX_PY = 7, 5          -- 网页版 .box{padding:5px 7px}
local CONTENT_W = SCREEN_W - PAD*2  -- 300
local TOP_H = 50
local FC_Y, FC_H = 54, 30
local MAIN_Y, MAIN_H = 88, 129
local NEWS_Y, NEWS_H = 220, 20
local REM_X, REM_W = PAD, 149        -- 网页版 .main 左列 minmax(0,1fr)=149
local CAL_X, CAL_W = 164, 146        -- 网页版 .main 右列 146px

-- ---------- 首页新闻条 ----------
-- 实机帧率吃紧：200ms 局部重绘定时器 + invalidate 反而拖垮刷新，画面变 1fps 跳进。
-- 现改为跟随主定时器的 1000ms 整帧刷新、每 3s 切换一条静态标题，零额外定时器。
local function drawNewsBar()
  cardBox(PAD, NEWS_Y, CONTENT_W, NEWS_H)
  R(PAD+9, NEWS_Y+5, 3, 10, C.orange, 255, 1)
  local n = NEWS[newsIdx]
  if n then
    -- 视口 [29..262] 共 233px；clipText 按真实字宽裁剪并加 ...，
    -- 保证绘制宽度不超过 maxw，LVGL 不会折行到第二行。
    TXT(PAD+19, NEWS_Y+3, 233, clipText(n.title, 12, 233), C.txt, 12)
    R(272, NEWS_Y+3, 30, 14, C.card2, 255, 7)
    TXT(272, NEWS_Y+4, 30, newsIdx.."/"..#NEWS, C.txt2, 10, nil, ALIGN_CENTER)
  else
    TXT(PAD+19, NEWS_Y+3, 233, "新闻 · 暂无数据", C.txt2, 12)
  end
end
local function drawHome()
  drawBackground()
  -- 顶部条降低不透明度，与整体渐变更融合；左右文字统一用 C.top / C.top2 冷白色系
  R(0, 0, SCREEN_W, TOP_H, C.bg2, 80)
  -- 顶部左：时间(28px 专用大字库，真实字高 32) → 日期+星期+农历(12，同一行)；秒不再单独绘制
  -- 时间从 y=0 下移到 y=2 离开屏幕上沿；日期行随之下移到 y=35，
  -- 按真实字高 时间 2~34 / 日期 35~50，留 1px 间隙且刚好不压分隔线(50)。
  -- 缺 dailyinfo_28.bin 时 fontFor() 回退内置 Montserrat 大字体(26px 高)，间隙变为 3px。
  TXT(PAD, 2, 110, titleClock, C.top, 28, fonts[28])
  local today = clock.nowTable()
  -- 不写「农历」二字，直接给农历串（如「12月23日 周三 冬月十五」）
  local dateLine = string.format("%d月%d日 %s %s", today.month, today.day,
                                 weekdayText(today), lunar.full(today.year, today.month, today.day))
  TXT(PAD, 35, 216, clipText(dateLine, 12, 216), C.top2, 12)
  -- 顶部右：整体比原来下移一点，且拆成左右两列，图标/地点与温度拉开约 8px。
  -- 左列 图标 → 地点（图标正下方）；右列 温度(16) 在上，下方一行 天气文字(10，如「阴」「多云」)
  -- + 右端风力。次要行三段（地点 / 天气文字 / 风力）统一 y=31 平齐；温度再下移一点到 y=8。
  -- 风力段宽 22 才容得下「12级」(12+10=22)，否则两位数风级会被裁成「12」；
  -- 天气文字段相应收到 20（2 字刚好），两段之间仍留 2px。
  -- 每段 maxw 与内容宽贴合，避免 LVGL 在窄区按 max_w 自动折行。
  -- 温度与时间同为 C.top、次要行同为 C.top2，左右色差收敛到同一冷白色系。
  local w = weather.state
  wxIcon(246, 18, iconKind(w.code), 1.4)
  TXT(268, 8, 44, w.temp and (tempText(w.temp).."°") or "--°", C.top, 16)
  TXT(268, 31, 20, cutText(w.text or "--", 10, 20), C.top2, 10)
  TXT(290, 31, 22, cutText(windText(w), 10, 22), C.top2, 10, nil, ALIGN_RIGHT)
  TXT(230, 31, 32, cutText(w.city, 10, 32), C.top2, 10, nil, ALIGN_CENTER)
  L(0, TOP_H, SCREEN_W, TOP_H, C.stroke, 1, 255)

  -- 三天预报（/v1/weather/3d），y 54~84；三等分内容宽，与网页版 repeat(3,1fr) 一致
  -- 卡片内：图标在左跨两行，标签(10) 与温度(12) 上下各占 15px，互不压叠
  local fw = (CONTENT_W - 2*CARD_GAP) / 3
  local labels = {"今天", "明天", "后天"}
  for i = 1, 3 do
    local f = w.days[i]
    local x = PAD + (i-1)*(fw+CARD_GAP)
    cardBox(x, FC_Y, fw, FC_H)
    wxIcon(x+12, FC_Y+15, iconKind(f and f.code or ""), 0.9)
    TXT(x+24, FC_Y, 68, labels[i], C.txt2, 10)
    TXT(x+24, FC_Y+15, 70,
        cutText(tempText(f and f.hi).."°/"..tempText(f and f.lo).."°", 12, 70), C.txt, 12)
  end

  -- 主区：有待办时 提醒(左 149) + 月历(右 146) 各占一半，gap 5，y 88~217；
  -- 无待办时隐藏整个提醒缩略卡片，月历独占 CONTENT_W=300 把空白撑满（x 10~310）。
  -- drawCalendar 全参数化，格宽 (w-6)/7 由 20 变 42，文字仍居中、不越界。
  local hasTodos = #todos > 0
  local calX, calW = hasTodos and CAL_X or PAD, hasTodos and CAL_W or CONTENT_W
  if hasTodos then
    cardBox(REM_X, MAIN_Y, REM_W, MAIN_H)
    TXT(REM_X+BOX_PX, MAIN_Y+BOX_PY, 90, "提醒 ›", C.green, 12)
    local done = 0
    for _, t in ipairs(todos) do if t.done then done = done + 1 end end
    TXT(122, MAIN_Y+6, 30, done.."/"..#todos, C.txt3, 10, nil, ALIGN_CENTER)
    -- 网页版 .box padding 5px 7px + .box-head margin-bottom 3px；行高 22（12px 字留 6px 行距）
    for i=1,math.min(5,#todos) do
      local t = todos[i]
      local yy = MAIN_Y+20+(i-1)*22
      if t.done then
        R(REM_X+BOX_PX, yy+4, 11, 11, C.green, 255, 3)
        TXT(REM_X+BOX_PX, yy+3, 11, "✓", C.bg, 10, nil, ALIGN_CENTER)
      else
        R(REM_X+BOX_PX, yy+4, 11, 11, C.card2, 255, 3, C.txt3, 1)
      end
      TXT(33, yy+1, 110, clipText(t.text, 12, 110), t.done and C.txt3 or C.txt, 12)
      R(147, yy+7, 5, 5, tagColor[t.tag] or C.txt3, 255, 3)  -- 网页版 tag 色点在行尾
      L(17, yy+18, 152, yy+18, C.stroke, 1, 120)
    end
  end

  -- 月历（宽度随有无待办切换）
  cardBox(calX, MAIN_Y, calW, MAIN_H)
  drawCalendar(calX, MAIN_Y, calW, MAIN_H)

  -- 底部新闻条 y 220~240，随主定时器每 3s 切换一条
  drawNewsBar()
end

-- ---------- 三周日历（上一周 / 本周 / 下周，共 21 天） ----------
local WEEK = {"一","二","三","四","五","六","日"}
local realToday = clock.nowTable()
-- 窗口锚点：锚点所在周为「本周」；上下键 / 前后倾整体 ±21 天，长按左右键 ±7 天细调（不再翻月）
local anchorY, anchorM, anchorD = realToday.year, realToday.month, realToday.day
local function isToday(y,m,d) return y==realToday.year and m==realToday.month and d==realToday.day end

function drawCalendar(x, y, w, h)
  -- 3 行 × 7 列，列 = 周一..周日；内边距由 7px 收到 3px，使格宽 20px 容得下 2 字农历。
  -- 每格：公历日(12px) + 农历(8px 小字库) 双行；不画事件绿点，也不画底部「农历X月」条。
  local gx = x + 3
  local cw = (w - 6)/7
  local gridY = y + 19             -- 星期头 y+3 起 13px 行高 + 余量
  for i=1,7 do
    local we = i>=6
    TXT(gx+(i-1)*cw, y+3, cw, WEEK[i], we and C.orange or C.txt2, 10, nil, ALIGN_CENTER)
  end
  local rows = 3
  local cellH = math.floor((y + h - 2 - gridY) / rows)
  -- 本周行（第 2 行）淡底高亮，与上周/下周区分
  R(gx, gridY + cellH, w-6, cellH-1, C.bg2, 55)
  -- 起点：锚点所在周的周一，再往前 7 天 = 上周一；逐日递增跨月跨年
  local dow = clock.weekdayMon(anchorY, anchorM, anchorD) -- 0=周一
  local yy, mm, dd = clock.dateAdd(anchorY, anchorM, anchorD, -dow - 7)
  for i=0,20 do
    local row, col = math.floor(i/7), i%7
    local cx = gx + col*cw
    local cy = gridY + row*cellH
    local we = col>=5
    local today = isToday(yy, mm, dd)
    local other = (yy ~= anchorY or mm ~= anchorM)  -- 非锚点月的日期压暗
    if today then R(cx, cy+2, cw-1, 32, C.today, 255, 3) end
    -- 数字 12px(真实高 15) + 农历 8px(真实高 11) + 间隙 2 = 28，在 cellH 内垂直居中
    local ny = cy + math.max(0, math.floor((cellH-28)/2))
    local dtx = today and C.bg or (other and C.txt3 or (we and C.orange or C.txt))
    TXT(cx, ny, cw, tostring(dd), dtx, 12, nil, ALIGN_CENTER)
    local lab = lunar.label(yy, mm, dd)
    local lcol = today and 0x7C3A00 or (lab.fest and C.red or (other and C.txt3 or C.txt2))
    TXT(cx, ny+17, cw, cutText(lab.text, 8, cw), lcol, 8, nil, ALIGN_CENTER)
    dd = dd + 1
    if dd > clock.monthDays(yy, mm) then
      dd = 1; mm = mm + 1
      if mm > 12 then mm = 1; yy = yy + 1 end
    end
  end
end

-- ---------- 视图2：提醒（待办） ----------
local remScroll = 0
local REM_VISIBLE = 6
-- 子页顶部对齐网页版 .sub-top：高 26、返回/新增按钮 20×20 圆角 6、标题 12、右对齐 meta
local function subTop(title, meta, addBtn)
  R(0, 0, SCREEN_W, 26, C.bg2, 120)
  R(PAD, 3, 20, 20, C.card2, 255, 6, C.stroke, 1)
  TXT(PAD, 5, 20, "‹", C.txt2, 12, nil, ALIGN_CENTER)
  TXT(37, 7, 120, title, C.txt, 12)
  if meta then TXT(240, 8, 44, meta, C.txt3, 10, nil, ALIGN_RIGHT) end
  if addBtn then
    R(290, 3, 20, 20, C.green, 45, 6, C.stroke, 1)
    TXT(290, 5, 20, "+", C.green, 12, nil, ALIGN_CENTER)
  end
end
local function drawReminder()
  drawBackground()
  local done = 0
  for _, t in ipairs(todos) do if t.done then done = done+1 end end
  subTop("提醒", done.."/"..#todos, true)
  -- 网页版 .sec-head：左侧小标题 9px，右侧 .n 计数右对齐
  TXT(14, 34, 100, "待办清单", C.txt2, 10)
  TXT(240, 34, 60, done.."/"..#todos, C.txt3, 10, nil, ALIGN_RIGHT)
  -- 每条只一行（标签色点 + 标签名 + 正文单行裁剪），行高 28
  local y0, lineH = 50, 28
  local start = 1 + remScroll
  for i=start,math.min(#todos, start+REM_VISIBLE-1) do
    local t = todos[i]
    local yy = y0 + (i-start)*lineH
    if t.done then
      R(12, yy+3, 12, 12, C.green, 255, 3)
      TXT(13, yy+2, 12, "✓", C.bg, 10)
    else
      R(12, yy+3, 12, 12, C.card2, 255, 3, C.txt3, 1)
    end
    R(29, yy+7, 5, 5, tagColor[t.tag] or C.txt3, 255, 3)
    TXT(39, yy+2, 26, tagName[t.tag] or "其他", C.txt3, 10)
    TXT(68, yy+2, 238, clipText(t.text, 12, 232), t.done and C.txt3 or C.txt, 12)
    L(10, yy+24, 310, yy+24, C.stroke, 1, 120)
  end
  TXT(10, 220, 300, "短按上键勾选 · 下键滚动 · 长按上键新增", C.txt3, 10)
end

-- ---------- 视图3：重要信息（新闻榜） ----------
local newsScroll = 0
local NEWS_VISIBLE = 5
local function drawNews()
  drawBackground()
  subTop("重要信息", NEWS_CITY_NAME.."新闻", false)
  TXT(14, 34, 200, "新闻榜 TOP10", C.txt2, 10)
  -- 网页版 .news-row：序号块 15×15 圆角 4、正文、右侧 ›，padding 6px 4px
  local y0, lineH = 50, 32
  local start = 1 + newsScroll
  for i=start,math.min(#NEWS, start+NEWS_VISIBLE-1) do
    local n = NEWS[i]
    local yy = y0 + (i-start)*lineH
    local nc = i<=3 and (i==1 and C.red or (i==2 and C.orange or C.amber)) or C.txt3
    R(10, yy+3, 16, 16, nc, 90, 4)
    TXT(10, yy+3, 16, tostring(i), C.txt, 12, nil, ALIGN_CENTER)
    TXT(34, yy+2, 250, clipText(n.title, 12, 244), C.txt, 12)
    TXT(298, yy+2, 12, "›", C.txt3, 12, nil, ALIGN_CENTER)
    L(10, yy+26, 310, yy+26, C.stroke, 1, 120)
  end
  -- 页脚用当前数据自带的城市名（真实内容来源），不跟随配置虚构城市；
  -- 2.0.0 起设备端自动刷新，配置城市切换后会立即变为新的数据城市
  TXT(10, 220, 300, "腾讯新闻·"..NEWS_CITY_NAME.." · 更新于 "..NEWS_UPDATED, C.txt3, 10, nil, ALIGN_RIGHT)
end

-- ---------- 主渲染 ----------
local VIEW_HOME, VIEW_REM, VIEW_NEWS = 1, 2, 3
local view = VIEW_HOME
local function draw()
  if not canvas then return end
  -- 官方建议：高频刷新时用 frame_begin/frame_end 包住整帧，减少重复失效与刷新
  local explicit = false
  if fn_begin then local ok = pcall(fn_begin, canvas); explicit = ok and true or false end
  if fn_fill then pcall(fn_fill, canvas, C.bg) end
  if view == VIEW_HOME then drawHome()
  elseif view == VIEW_REM then drawReminder()
  else drawNews() end
  if explicit and fn_finish then pcall(fn_finish, canvas)
  elseif lv_obj_invalidate then pcall(lv_obj_invalidate, canvas) end
end

-- ---------- 交互 ----------
local function toggleTodo(id)
  for _, t in ipairs(todos) do if t.id == id then t.done = not t.done; break end end
  saveTodos(); draw()
end
local function scrollRem(delta)
  remScroll = clamp(remScroll + delta, 0, math.max(0, #todos - REM_VISIBLE))
  draw()
end

local function exitApp()
  if app and app.exit then pcall(app.exit) end
end

-- 左右键 / 左右倾共用的视图定向：左 → 提醒，右 → 新闻；同方向再触发一次回首页。
local function showView(v)
  view = v
  remScroll, newsScroll = 0, 0
  draw()
end
local function activateLeft()
  if view == VIEW_REM then showView(VIEW_HOME) else showView(VIEW_REM) end
end
local function activateRight()
  if view == VIEW_NEWS then showView(VIEW_HOME) else showView(VIEW_NEWS) end
end
-- 三周窗口整体平移（天）：正数向未来、负数向过去，跨月跨年由 clock.dateAdd 处理
local function shiftCalendar(days)
  anchorY, anchorM, anchorD = clock.dateAdd(anchorY, anchorM, anchorD, days)
  draw()
end
-- 上 / 下动作抽成函数，机身按键与 HID Pad 手柄共用，保证两者完全等价
local function onUp()
  if view == VIEW_REM then
    scrollRem(-1)                  -- 只读浏览：不勾选、不新增
  elseif view == VIEW_NEWS then
    newsScroll = clamp(newsScroll-1, 0, math.max(0, #NEWS-NEWS_VISIBLE)); draw()
  else
    shiftCalendar(21)              -- 首页：月历向未来推 21 天
  end
end
local function onDown()
  if view == VIEW_REM then
    scrollRem(1)
  elseif view == VIEW_NEWS then
    newsScroll = clamp(newsScroll+1, 0, math.max(0, #NEWS-NEWS_VISIBLE)); draw()
  else
    shiftCalendar(-21)             -- 首页：月历向过去退 21 天
  end
end

if key and key.on then
  key.on(function(code, evt)
    if evt == key.SHORT then
      if code == key.LEFT then activateLeft()
      elseif code == key.RIGHT then activateRight()
      elseif code == key.UP then onUp()
      elseif code == key.DOWN then onDown()
      elseif code == key.HOME then
        exitApp()
      end
    elseif evt == key.LONG_START then
      -- 2.1.4: no todo add/toggle on device (IMU and keys cause accidental edits);
      -- all editing now happens in the WebUI control page
      if code == key.LEFT and view == VIEW_HOME then shiftCalendar(-7)
      elseif code == key.RIGHT and view == VIEW_HOME then shiftCalendar(7)
      end
    end
  end)
end

-- ---------- 倾斜手势（官方 app.on("imu")） ----------
-- 回调 fn(name, roll, pitch, gx, gy, gz, ts_ms)：roll/pitch 是零校正后的角度（度）。
-- 官方 fishing_input.lua 注释：roll = fore/aft angle (atan2(ay,az))，negative is backward；
-- 官方 aquarium.lua 的 update_orientation 用 pitch 驱动 target_x（水平）、roll 驱动 target_y，
-- 因此 pitch = 左右倾角、roll = 前后倾角。符号常量留作真机方向校准，实测反了把值取负即可。
local TILT_ANGLE      = 22    -- 越过该角度才算一次倾斜
local TILT_NEUTRAL    = 10    -- 回到该角度以内才允许下一次触发（滞回）
local TILT_HOLD       = 3     -- 连续 3 个 IMU 样本（约 180ms）才确认，滤掉抖动
local TILT_COOL_MS    = 900   -- 触发后冷却，防止回中立瞬间的连发
local TILT_RIGHT_SIGN = 1     -- pitch * 该值 > 0 视为右倾
local TILT_BACK_SIGN  = -1    -- roll * 该值 > 0 视为后倾（官方：negative is backward）
local tiltDir, tiltHold, tiltArmed, tiltLastFire = nil, 0, true, nil

local function tiltFire(dir)
  if dir == "left" then activateLeft()
  elseif dir == "right" then activateRight()
  elseif dir == "front" then shiftCalendar(21)
  elseif dir == "back" then shiftCalendar(-21) end
end
local function tiltNow(ts)
  if type(ts) == "number" and ts ~= 0 then return ts end
  if type(millis) == "function" then local ok, v = pcall(millis); if ok and type(v) == "number" then return v end end
  return nil
end
-- 只在 IMU 回调里做数值比较与状态迁移；整帧 draw 仅在确认手势后由动作函数触发一次
local function tiltSample(roll, pitch, ts)
  if type(roll) ~= "number" or type(pitch) ~= "number" then return end
  if roll ~= roll or pitch ~= pitch then return end   -- NaN
  local side, fore = math.abs(pitch), math.abs(roll)
  local big = math.max(side, fore)
  if big < TILT_NEUTRAL then
    tiltArmed = true; tiltDir, tiltHold = nil, 0
    return
  end
  if not tiltArmed then return end
  -- 主导轴判定：斜着倾时只认角度更大的那个轴，避免一次手势触发两个动作
  local dir
  if side >= TILT_ANGLE and side >= fore then
    dir = (pitch * TILT_RIGHT_SIGN > 0) and "right" or "left"
  elseif fore >= TILT_ANGLE then
    dir = (roll * TILT_BACK_SIGN > 0) and "back" or "front"
  end
  if dir ~= tiltDir then tiltDir, tiltHold = dir, 0 end
  if not dir then tiltHold = 0; return end
  tiltHold = tiltHold + 1
  if tiltHold < TILT_HOLD then return end
  local now = tiltNow(ts)
  if now and tiltLastFire and (now - tiltLastFire) < TILT_COOL_MS then return end
  tiltLastFire = now or tiltLastFire
  tiltArmed = false; tiltDir, tiltHold = nil, 0
  tiltFire(dir)
end
if app and app.on then
  pcall(app.on, "imu", function(_, roll, pitch, _gx, _gy, _gz, ts)
    tiltSample(roll, pitch, ts)
  end)
end

-- ---------- HID Pad 手柄（官方 ble-main 标准映射） ----------
-- 手柄服务 hidpad 把 16 个标准按键发布成位图：UP/DOWN/LEFT/RIGHT=1/2/4/8，
-- A/B/X/Y=16/32/64/128，L/R/LS/RS=256/512/1024/2048，
-- SELECT/START/SHARE/HOME=4096/8192/16384/32768。
-- 优先用官方 controller.on("ble-main", fn) 订阅事件（event.pressed 已是按下边沿）；
-- 老固件没有 controller.on 时退回 controller.state() 在主 tick 里轮询，
-- 与官方 CyberAquarium / StrivingCat 的做法一致。
-- 位判断只用算术，不依赖 Lua 5.3 位运算符。
local PAD_UP, PAD_DOWN, PAD_LEFT, PAD_RIGHT = 1, 2, 4, 8
local PAD_A, PAD_B, PAD_L, PAD_R = 16, 32, 256, 512
local PAD_SELECT, PAD_START, PAD_HOME = 4096, 8192, 32768
local padMode, padPrev = "none", nil
local padSubscribed = false
local padState = { connected = false, buttons = 0, pressed = 0, mode = "none" }
local function padBit(v, b) return math.floor(v / b) % 2 == 1 end
local function padEdge(cur, prev)
  local out, b = 0, 1
  while b <= 32768 do
    if padBit(cur, b) and not padBit(prev, b) then out = out + b end
    b = b * 2
  end
  return out
end
-- 手柄与机身按键 / 倾斜共用同一组动作，且从不修改待办（只读约定）
local function padAction(pressed)
  if pressed == 0 then return end
  if padBit(pressed, PAD_SELECT) or padBit(pressed, PAD_HOME) then exitApp(); return end
  if padBit(pressed, PAD_LEFT) then activateLeft()
  elseif padBit(pressed, PAD_RIGHT) then activateRight()
  elseif padBit(pressed, PAD_A) or padBit(pressed, PAD_B) or padBit(pressed, PAD_START) then
    if view ~= VIEW_HOME then showView(VIEW_HOME) end
  elseif padBit(pressed, PAD_UP) then onUp()
  elseif padBit(pressed, PAD_DOWN) then onDown()
  elseif padBit(pressed, PAD_L) and view == VIEW_HOME then shiftCalendar(-7)
  elseif padBit(pressed, PAD_R) and view == VIEW_HOME then shiftCalendar(7)
  end
end
local function padHandle(connected, buttons, pressed)
  padState.connected = connected and true or false
  padState.buttons, padState.pressed = buttons, pressed
  if padState.connected and pressed ~= 0 then padAction(pressed) end
end
if controller and controller.on then
  local ok = pcall(controller.on, "ble-main", function(_, ev)
    if type(ev) ~= "table" then return end
    local conn = ev.connected
    if conn == nil then conn = true end
    padHandle(conn, math.floor(tonumber(ev.buttons) or 0), math.floor(tonumber(ev.pressed) or 0))
  end)
  if ok then padMode, padSubscribed = "on", true end
end
if padMode == "none" and controller and controller.state then padMode = "poll" end
padState.mode = padMode
local function padPoll()
  local ok, st = pcall(controller.state, "ble-main")
  if not ok or type(st) ~= "table" or st.connected == false then
    padPrev = nil; padState.connected = false; return
  end
  local cur = math.floor(tonumber(st.buttons) or 0)
  if padPrev == nil then          -- 忽略启动 / 重连时已按住的键
    padPrev = cur; padHandle(true, cur, 0); return
  end
  local e = (st.pressed ~= nil) and math.floor(tonumber(st.pressed) or 0) or padEdge(cur, padPrev)
  padPrev = cur
  padHandle(true, cur, e)
end

-- ---------- 启动 / 生命周期 ----------
local function updateClock()
  local t = clock.nowTable()
  titleClock = string.format("%02d:%02d", t.hour, t.min)
end

-- 官方 time 模块：设置东八区并启动 NTP 自动对时（失败时自动回退到纯算法时钟）
pcall(clock.initNtp)
updateClock()

-- 天气模块启动：数据到位后重绘，首次立即请求
weather.on_update = function() draw() end
weather.tick()

-- 新闻模块启动：把 news.state.items 原地同步到 NEWS（所有绘制代码持有的是同一个表引用）
local function applyNews()
  -- 刷新未完成 / 降级路径下 state.items 为空时保留内嵌兜底或上次成功的数据，
  -- 否则切城市瞬间会把新闻条清空。
  if #news.state.items == 0 then return end
  for i = #NEWS, 1, -1 do NEWS[i] = nil end
  for i, it in ipairs(news.state.items) do NEWS[i] = it end
  NEWS_UPDATED = news.state.updated
  NEWS_CITY_KEY = news.state.city
  NEWS_CITY_NAME = news.state.city_name
  if newsIdx > #NEWS then newsIdx = 1 end
  newsScroll = 0
end
if news.loadCache() then applyNews() end   -- 无缓存时保留内嵌兜底数据
news.on_update = function() applyNews(); draw() end
news.tick()                                -- 开机立即尝试刷新，之后每 12 小时一次

-- ---------- WebUI 管理页（待办增删 / 时间校准 / 天气配置） ----------
local webUI
local ctlOk, ctl = pcall(function() return dofile(APP_DIR .. "/web.lua") end)
if ctlOk and type(ctl) == "table" and ctl.start then
  ctl.directory = APP_DIR
  ctl.get_todos  = function() return todos end
  ctl.get_clock  = function() return clock.nowTable() end
  ctl.get_ntp    = function() return clock.ntpEnabled() end
  ctl.get_news_updated = function() return NEWS_UPDATED end
  ctl.get_pad = function() return padState end   -- 管理页显示手柄连接 / 位图状态
  -- 新闻城市配置：官方网页 window.channelInfo.channelKey（见 cities.json）。
  -- 2.0.0 起设备端每 12 小时自行刷新，配置城市即目标频道，无需 PC 重抓数据。
  ctl.get_news = function()
    local s = news.state
    return { city = cfg.news_city, city_name = cfg.news_city_name,
             data_city = NEWS_CITY_KEY, data_city_name = NEWS_CITY_NAME,
             updated = NEWS_UPDATED, count = #NEWS,
             auto = s.auto and true or false, status = s.status or "",
             error = s.error or "", source = s.source or "",
             interval_h = 12, last_refresh = s.last_refresh or 0,
             next_refresh = s.next_refresh or 0 }
  end
  ctl.set_news = function(city, name)
    local k = tostring(city or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if k == "" then k = DEFAULT_NEWS_CITY end
    if not k:match("^[a-z0-9_]+$") then return false end
    local n = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if n == "" then n = (k == DEFAULT_NEWS_CITY) and DEFAULT_NEWS_NAME or k end
    cfg.news_city, cfg.news_city_name = k, n
    saveCfg()
    news.setCity(k, n)   -- 立即按新频道刷新，fire_update 会重绘
    return true
  end
  ctl.get_env = function()
    return { city = cfg.city, weather = weather.state }
  end
  ctl.set_env = function(city)
    local c = tostring(city or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if c ~= cfg.city then
      cfg.city = c
      weather.setCity((c ~= "" and c) or weather.loadCity())
    end
    saveCfg(); draw()
  end
  ctl.set_time   = function(ts) clock.setNow(ts); updateClock(); draw() end
  ctl.start_ntp  = function() pcall(clock.initNtp); updateClock(); draw() end
  ctl.add_todo   = function(text, tag)
    local nid = (type(millis)=="function" and millis() or (#todos+1)*1000)
    todos[#todos+1] = { id=nid, text=text or "新待办", tag=tag or "work", done=false }
    saveTodos(); draw()
  end
  ctl.del_todo = function(id)
    local out = {}
    for _, t in ipairs(todos) do if t.id ~= id then out[#out+1] = t end end
    todos = out; saveTodos(); draw()
  end
  ctl.toggle_todo = function(id) toggleTodo(id) end
  local okStart = pcall(ctl.start)
  if okStart then webUI = ctl end
end

local stopped = false
local mainTimer
local function cleanup()
  if stopped then return end
  stopped = true
  if mainTimer then
    pcall(function() mainTimer:stop() end)
    pcall(function() mainTimer:unregister() end)
    mainTimer = nil
  end
  if key and key.off then pcall(key.off) end
  if app and app.on then pcall(app.on, "imu", nil) end   -- 退出前解绑 IMU 事件
  if padSubscribed and controller and controller.on then
    pcall(controller.on, "ble-main", nil)               -- 退出前解绑手柄事件
  end
  padSubscribed = false
  padMode = "none"
  if weather and weather.stop then pcall(weather.stop) end
  if news and news.stop then pcall(news.stop) end
  if webUI and webUI.stop then pcall(webUI.stop); webUI = nil end
  if lv_obj_clean then pcall(lv_obj_clean, root) end
  for _, h in ipairs(font_handles) do if fn_fontfree then pcall(fn_fontfree, h) end end
  font_handles = {}
end

local function tick()
  if stopped then return end
  if app and app.exiting then
    local ok, ex = pcall(app.exiting)
    if ok and ex then cleanup(); if app.exit then pcall(app.exit) end; return end
  end
  if padMode == "poll" then padPoll() end   -- 无 controller.on 时轮询手柄状态
  updateClock()
  weather.tick()
  news.tick()   -- 内部按 12 小时周期判断，绝大多数 tick 直接返回
  -- 新闻每 3s（3 个 1000ms 主 tick）切换一条；不再有额外滚动定时器
  if #NEWS > 0 then
    newsTicks = newsTicks + 1
    if newsTicks >= NEWS_EVERY then
      newsTicks = 0
      newsIdx = newsIdx + 1; if newsIdx > #NEWS then newsIdx = 1 end
    end
  end
  draw()
end

draw()
if tmr and tmr.create then
  mainTimer = tmr.create()
  mainTimer:alarm(1000, tmr.ALARM_AUTO, function()
    local ok, err = pcall(tick)
    if not ok then
      if file and file.putcontents then
        pcall(file.putcontents, APP_DIR .. "/last-error.txt", tostring(err))
      end
      cleanup()
      if app and app.exit then pcall(app.exit) end
    end
  end)
end
APP.cleanup = cleanup
