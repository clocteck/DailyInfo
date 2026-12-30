# DailyInfo · 每日简报

[简体中文](README.md) | [繁體中文](README_zh-TW.md) | [English](README_en.md) | [日本語](README_ja.md)

面向 [HoloCubic](https://www.holocubic.com/api.html)（ESP32-S3）的 320×240 每日简报看板，基于 Lua + LVGL 8.3 的 Canvas 逐帧绘制。一屏呈现时间、日期与农历、天气实况与三日预报、待办提醒、三周月历与本地新闻 TOP10。

![DailyInfo 界面预览](image.png)

## 特性

- **三视图**：首页看板 / 提醒清单 / 新闻榜单，按键、手柄或六轴倾斜切换
- **天气**：和风天气（QWeather）实况 + 三日预报，内置 7 种卡通天气图标
- **三周月历**：上一周 / 本周 / 下周共 21 天，每格公历日 + 农历；整窗 ±21 天平移，长按细调 ±7 天
- **新闻**：腾讯地方频道 TOP10，设备端每 12 小时自动刷新，城市可配置、首页每 3 秒轮播一条，离线有兜底数据
- **待办**：在手机 / 电脑的管理页增删改勾选；首页主区随待办自动在「两列」与「月历拉满」之间切换
- **WebUI**：待办、设备时间、天气城市、新闻城市、操作速查

## 安装

把整个 `package/` 目录拷到设备 SD 卡 `/sd/apps/DailyInfo/`，保持目录结构：

```
/sd/apps/DailyInfo/
├── app.info              应用元数据（多语言名称 / 图标 / 版本）
├── main.png              应用图标（128×128）
├── main.lua              主程序：绘制、输入、生命周期
├── font/                 五档中文子集字库 8/10/12/16/28 + chars.txt
├── lunar.lua             农历算法（1900–2100，含公历 / 农历节日）
├── clock.lua             时间工具（官方 time 模块 + 纯算法兜底）
├── weather.lua           天气数据（CubicServer 代理 + 和风天气）
├── news.lua              新闻自动刷新、缓存与降级
├── news_data.lua         内嵌离线新闻兜底数据
├── cities.json           官方地方频道表（24 个）
├── web.lua               WebUI 后端（httpd 路由）
├── control.html          手机 / 电脑管理页
└── *.json                运行后生成：todos / config / weather_cache / news_cache
```

设备扫描 `app.info` 识别应用（应用列表中显示为「每日简报」）。

> 更新时请**整体覆盖 `package/`**：`main.lua`、`web.lua`、`control.html` 与 `font/*.bin` 经常联动改动，只拷单个文件容易出现设备逻辑与管理页提示不一致。

**固件要求**：Lua + LVGL Canvas（`lv_canvas_create` / `lv_font_load`）、`http.cubicserver.get`（天气代理）、通用 `http.get`（新闻刷新）、`app.on("imu", ...)`（倾斜手势）、`controller`（HID Pad 手柄）。这些能力缺失时逐级降级：新闻改用 `news_data.lua` 内嵌数据，倾斜退化为纯按键，手柄无 `controller.on` 时退回 `controller.state()` 轮询、完全没有 `controller` 时手柄不可用；其余功能不受影响。所有固件能力调用都做了探测与 `pcall` 保护，缺失 API 不会导致启动崩溃。

## 使用

### 操作

| 输入 | 动作 |
|---|---|
| 左键 / 左倾 | 打开**提醒页**；已在提醒页则回首页 |
| 右键 / 右倾 | 打开**新闻页**；已在新闻页则回首页 |
| 上键 / 前倾 | 三周月历**向未来平移 21 天** |
| 下键 / 后倾 | 三周月历**向过去平移 21 天** |
| 长按左 / 右键 | 月历窗口 −7 / +7 天细调 |
| HOME 键 | 退出应用 |

按键与倾斜共用同一组动作函数，效果完全等价；从提醒页右倾直接到新闻页，反之亦然。平移由 `clock.dateAdd()` 处理，跨月跨年自动进位；窗口移开后今日可能不在当前三周内，属预期行为。

### HID Pad 手柄

安装并启用官方「手柄服务」（hidpad）后，蓝牙手柄通过 `controller` 的 `ble-main` 标准映射接入，与机身按键、倾斜手势共用同一组动作函数：

| 手柄键 | 动作 |
|---|---|
| 十字键 左 / 右 | 提醒页 / 新闻页（同方向再触发一次回首页） |
| 十字键 上 / 下 | 首页月历 ±21 天；提醒页 / 新闻页滚动 |
| A / B / START | 回首页 |
| L / R | 首页月历 ±7 天细调 |
| SELECT / HOME | 退出应用 |

固件支持 `controller.on("ble-main", fn)` 时走事件订阅（`event.pressed` 即按下边沿）；老固件自动退回 `controller.state()` 由主定时器轮询，并忽略启动或重连时已按住的键。手柄**不修改待办数据**，与设备端只读约定一致。管理页「设备操作」卡会回显手柄连接状态、当前位图与最近按下位，便于核对按键映射。

### 三个视图

| 视图 | 内容 | 该视图内上 / 下键 |
|---|---|---|
| **首页** | 大时间、日期星期 + 农历、天气实况（温度 / 天气文字 / 图标 / 城市 / 风力）、三日预报、提醒缩略、三周月历、新闻条 | 月历 ±21 天 |
| **提醒** | 完整待办清单（只读浏览） | 上下滚动 |
| **重要信息** | 地方频道新闻 TOP10，前三名高亮，页脚显示当前数据城市 | 上下滚动榜单 |

**设备端待办只读**：新增、勾选、删除统一在 WebUI 管理页操作，按键与六轴都不修改待办数据，避免握持时误触。

**主区自适应**：有待办时提醒缩略与月历各占一半（149 / 146px）；待办清空后提醒缩略整块隐藏、月历拉满 300px；重新添加待办立即恢复两列。左键进入的提醒子页始终可用。

### 倾斜手势

官方 `app.on("imu", fn(_, roll, pitch, ...))` 发布零校正角度（度），其中 **roll = 前后倾角（负为后仰）、pitch = 左右倾角**，与常见命名相反。方向符号未在固件文档中承诺，在 `main.lua` 顶部留了常量，真机方向相反时把对应值取负即可，无需改状态机：

| 常量 | 默认 | 说明 |
|---|---|---|
| `TILT_ANGLE` | 22° | 触发阈值 |
| `TILT_NEUTRAL` | 10° | 回到该角度以内才允许再次触发（滞回，防连发） |
| `TILT_HOLD` | 3 帧 | 连续确认，滤掉手抖 |
| `TILT_COOL_MS` | 900ms | 触发后冷却 |
| `TILT_RIGHT_SIGN` | `1` | `pitch` 方向符号（反了改 `-1`） |
| `TILT_BACK_SIGN` | `-1` | `roll` 方向符号 |

判定取**主导轴**（`|pitch| >= |roll|` 判左右、否则判前后），一次手势只触发一个动作；回调只做数值比较，确认后才整帧重绘，不阻塞 IMU 事件源。退出时 `app.on("imu", nil)` 解绑。

## 数据来源

### 天气

与官方 weather 应用一致，经固件内置 CubicServer 代理请求和风天气（QWeather）：

| 接口 | 用途 | 刷新 |
|---|---|---|
| `/v1/weather/cities?location=<城市>&number=1&lang=zh` | 城市名解析为 location id，缓存到 `weather_cache.json` | 按需 |
| `/v1/weather/now?location=<id>&unit=m&lang=zh` | 实况：温度 / 天气文字 / 湿度 / 风力等级 / 风向 / icon | 60 秒 |
| `/v1/weather/3d?location=<id>&unit=m&lang=zh` | 三日预报：最高 / 最低温、天气文字、icon | 10 分钟 |

城市默认取设备 `/sd/apps/settings.json` 的 `weather_address`（缺省「东莞」），管理页可覆盖、留空则跟随设备设置。响应支持 gzip 解压；`code != "200"` 或 HTTP 失败会记录错误并在管理页显示，30 秒后重试。icon 代码映射为 7 种卡通图标（晴 / 多云 / 阴 / 雨 / 雪 / 雷 / 雾），取不到数据显示 `--`。风力等级缺失时按官方蒲福风级阈值由风速推算。

### 新闻

城市即腾讯地方频道的 **channelKey**（`https://news.qq.com/d/<key>`），不是中文城市名，也不是任意拼音。实测任意 key 都可能返回 HTTP 200，未开通频道是空壳页；判定有效须看页面是否内嵌 `<script type="application/ld+json">` 且 `mainEntity.itemListElement` 有条目。该 JSON-LD 由服务端渲染，直接给出标题、文章 URL、发布时间、作者，无需无头浏览器。

`cities.json` 是 PC 抓取脚本与 WebUI 共用的频道表，收录 24 个逐个验证有数据的频道：

| 类型 | 频道 |
|---|---|
| 直辖市 / 主要城市 | `dg` 东莞（默认）、`bj` 北京、`sh` 上海、`gz` 广州、`sz` 深圳、`cq` 重庆、`tj` 天津、`hz` 杭州、`nj` 南京、`suz` 苏州、`nb` 宁波、`wz` 温州、`hhht` 呼和浩特 |
| 省级地方站 | `gd` 广东、`cd` 四川、`js` 江苏、`zj` 浙江、`sd` 山东、`hb` 湖北、`hn` 湖南、`fj` 福建、`ln` 辽宁、`yn` 云南、`heb` 河北 |

注意 key 并非标准拼音缩写：`suz`=苏州、`hhht`=呼和浩特、`heb`=河北、`cd`=四川。其它频道可在管理页直接填自定义 key（取自官方网页的 `channelKey`）。

**设备端自动刷新**：开机立即请求 `https://news.qq.com/d/<key>`，之后每 12 小时一次（由 1000ms 主定时器计数判断，无额外定时器），失败 5 分钟后重试；解析 JSON-LD 取前 10 条写入 `news_cache.json`，开机先读缓存（城市不匹配则不用）。切换城市后立即强制刷新，配置城市即目标频道，无需电脑端重抓数据。刷新失败或解析失败时保留上次成功 / 内嵌兜底数据，不会把新闻条清空。固件若无通用 `http.get`，自动刷新关闭并使用 `news_data.lua` 内嵌数据，管理页会提示原因。

## WebUI 管理页

同一 WiFi 下用浏览器访问 `http://<设备IP>/apps/DailyInfo/`（`app.route_base()` 对应地址），即可打开 `control.html`。卡片自上而下：✅ 待办清单 → 🕐 设备时间 → 🌤 天气配置 → 📰 新闻配置 → 🎮 设备操作。

- **待办清单**：新增（可选工作 / 生活 / 理财标签）、删除、勾选完成
- **设备时间**：查看当前时间与 NTP 状态；「同步电脑时间」调用 `time.set()`，「启动 NTP」调用 `time.initntp()`
- **天气配置**：修改天气城市，查看实况状态（含湿度，仅管理页显示）
- **新闻配置**：24 个内置频道或自定义 channelKey + 中文名；回显刷新状态、更新时间、来源与下次刷新时间
- **设备操作**：按键与倾斜映射速查

路由基于官方 `httpd.dynamic(method, route, handler)`，handler 返回 `{status, type, headers, body}` 响应表；管理页用自身 `location.pathname` 推导基础路径，不写死宿主地址。所有 POST 均返回完整的 `state`，前端无需二次请求。

| 方法 | 路由 | 说明 |
|---|---|---|
| GET | `/` | 管理页 |
| GET | `/state` | 完整状态：待办、时钟、天气状态、新闻配置与刷新状态 |
| POST | `/api/todos/add` `/api/todos/del` `/api/todos/toggle` | 待办新增 / 删除 / 勾选 |
| POST | `/api/env` | 设置天气城市 |
| POST | `/api/news` | 设置新闻城市（channelKey，可选中文名）并立即刷新 |
| POST | `/api/time` `/api/ntp` | 同步电脑时间 / 启动 NTP |

## 维护

### 抓取脚本

`fetch_news.py` 只读 SSR 页面 + JSON-LD（不依赖浏览器），生成网页版 `news_data.js` 与设备离线兜底 `package/news_data.lua`，清理标题里的组合装饰符，并在出现新汉字时按需扩充字库。

```bash
python fetch_news.py                       # 沿用 news_city.json 记住的城市
python fetch_news.py --city sz             # 抓深圳频道，并记住本次选择
python fetch_news.py --list                # 列出 24 个内置频道
python fetch_news.py --city xx --name 某某  # 自定义未收录的 channelKey
```

设备日常显示不依赖 PC 端；PC 端脚本用于网页版数据与设备端离线兜底数据，已有定时任务每 12 小时按 `news_city.json` 记住的城市自动执行。

### 字库

`gen_font.py` 扫描 `package/*.lua`、`control.html`、`cities.json` 与新闻数据里的全部中文，一次生成 8 / 10 / 12 / 16 / 28 五档 2bpp 子集字库（依赖 `lv_font_conv` 与系统 `Noto Sans SC Medium` 字体，参数与官方一致），共约 250KB、约 870 字。

```bash
python gen_font.py
```

**关键约束**：`lv_canvas_draw_text` 的 `dsc.font_size` 在固件上不生效，字号完全由 `lv_font_load` 加载的字库 bin 决定；因此修改任何会显示的中文文案后都要重跑一次该脚本，并把 `font/*.bin` 全部拷到 SD 卡，否则新字显示为缺字。8px 档专供月历格内农历，28px 档专供首页时间；缺档时 `fontFor()` 自动回退到最接近的档位，版面仍留足空间。

### 官方 API 对照

| 用途 | 官方接口 |
|---|---|
| 帧绘制 | `lv_canvas_create` / `frame_begin` / `frame_end` / `draw_rect` / `draw_text` / `draw_line` |
| 中文 | `lv_font_load(path)` → font handle、`lv_font_free` 逐个释放 |
| 时间 | `time.get` / `time.getlocal` / `time.epoch2cal` / `time.settimezone` / `time.initntp` / `time.set` |
| 天气 | `http.cubicserver.get(path, headers, cb)`、`zlib.isgzip` / `zlib.gunzip` |
| 新闻 | `http.get(url[, options][, cb])`（通用 HTTPS GET） |
| 按键 | `key.on(fn)`，`fn(code, evt)`，事件 `SHORT` / `LONG_START`，退出前 `key.off()` |
| 倾斜 | `app.on("imu", fn)` / `app.on("imu", nil)`，同名事件重复注册会替换旧回调 |
| 手柄 | `controller.on("ble-main", fn)`（事件给出 `buttons` / `pressed` / `released`）、`controller.state("ble-main")`（轮询兜底），退出前 `controller.on("ble-main", nil)` |
| 定时器 | 仅主 `tmr.create():alarm(1000, ALARM_AUTO, cb)` 整帧刷新，退出时 `stop` + `unregister` |
| 持久化 | `file.getcontents` / `file.putcontents`、`sjson.encode` / `sjson.decode` |
| WebUI | `httpd.start({webroot, auto_index, max_handlers})` / `httpd.dynamic` / `httpd.unregister` / `httpd.stop` |
| 生命周期 | `app.current().entry`、`app.route_base()`、`app.exiting()`、`app.exit()` |

## 参考

- [HoloCubic Lua API](https://www.holocubic.com/api.html)
- [holocubic-apps / weather](https://github.com/clocteck/holocubic-apps/tree/main/weather)
- 腾讯新闻地方频道（`news.qq.com/d/<key>`）、和风天气（QWeather）、LVGL 8.3
