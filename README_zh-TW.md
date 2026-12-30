# DailyInfo · 每日簡報

[简体中文](README.md) | [繁體中文](README_zh-TW.md) | [English](README_en.md) | [日本語](README_ja.md)

> 本頁由[簡體中文主文件](README.md)翻譯維護。

面向 [HoloCubic](https://www.holocubic.com/api.html)（ESP32-S3）的 320×240 每日簡報看板，基於 Lua + LVGL 8.3 的 Canvas 逐幀繪製。一屏呈現時間、日期與農曆、天氣實況與三日預報、待辦提醒、三週月曆與本地新聞 TOP10。

![DailyInfo 介面預覽](image.png)

## 特性

- **三個視圖**：首頁看板 / 提醒清單 / 新聞榜單，按鍵、手把或六軸傾斜切換
- **天氣**：和風天氣（QWeather）實況 + 三日預報，內建 7 種卡通天氣圖示
- **三週月曆**：上一週 / 本週 / 下一週共 21 天，每格公曆日 + 農曆；整窗 ±21 天平移，長按細調 ±7 天
- **新聞**：騰訊地方頻道 TOP10，設備端每 12 小時自動更新，城市可設定、首頁每 3 秒輪播一則，離線有備援資料
- **待辦**：在手機 / 電腦的管理頁新增、刪除、勾選；首頁主區隨待辦自動在「兩欄」與「月曆拉滿」之間切換
- **WebUI**：待辦、設備時間、天氣城市、新聞城市、操作速查

## 安裝

把整個 `package/` 目錄拷到設備 SD 卡 `/sd/apps/DailyInfo/`，保持目錄結構：

```
/sd/apps/DailyInfo/
├── app.info              應用中繼資料（多語系名稱 / 圖示 / 版本）
├── main.png              應用圖示（128×128）
├── main.lua              主程式：繪製、輸入、生命週期
├── font/                 五檔中文子集字庫 8/10/12/16/28 + chars.txt
├── lunar.lua             農曆演算法（1900–2100，含公曆 / 農曆節日）
├── clock.lua             時間工具（官方 time 模組 + 純演算法備援）
├── weather.lua           天氣資料（CubicServer 代理 + 和風天氣）
├── news.lua              新聞自動更新、快取與降級
├── news_data.lua         內嵌離線新聞備援資料
├── cities.json           官方地方頻道表（24 個）
├── web.lua               WebUI 後端（httpd 路由）
├── control.html          手機 / 電腦管理頁
└── *.json                執行後產生：todos / config / weather_cache / news_cache
```

設備掃描 `app.info` 辨識應用（應用清單中顯示為「每日簡報」）。

> 更新時請**整體覆蓋 `package/`**：`main.lua`、`web.lua`、`control.html` 與 `font/*.bin` 經常連動改動，只拷單一檔案容易出現設備邏輯與管理頁提示不一致。

**韌體需求**：Lua + LVGL Canvas（`lv_canvas_create` / `lv_font_load`）、`http.cubicserver.get`（天氣代理）、通用 `http.get`（新聞更新）、`app.on("imu", ...)`（傾斜手勢）、`controller`（HID Pad 手把）。這些能力缺失時逐級降級：新聞改用 `news_data.lua` 內嵌資料，傾斜退化為純按鍵，手把無 `controller.on` 時退回 `controller.state()` 輪詢、完全沒有 `controller` 時手把不可用；其餘功能不受影響。所有韌體能力呼叫都做了偵測與 `pcall` 保護，缺失 API 不會導致啟動崩潰。

## 使用

### 操作

| 輸入 | 動作 |
|---|---|
| 左鍵 / 左傾 | 開啟**提醒頁**；已在提醒頁則回首頁 |
| 右鍵 / 右傾 | 開啟**新聞頁**；已在新聞頁則回首頁 |
| 上鍵 / 前傾 | 三週月曆**向未來平移 21 天** |
| 下鍵 / 後傾 | 三週月曆**向過去平移 21 天** |
| 長按左 / 右鍵 | 月曆視窗 −7 / +7 天細調 |
| HOME 鍵 | 離開應用 |

按鍵與傾斜共用同一組動作函式，效果完全等價；從提醒頁右傾直接到新聞頁，反之亦然。平移由 `clock.dateAdd()` 處理，跨月跨年自動進位；視窗移開後今日可能不在目前三週內，屬預期行為。

### HID Pad 手把

安裝並啟用官方「手把服務」（hidpad）後，藍牙手把透過 `controller` 的 `ble-main` 標準映射接入，與機身按鍵、傾斜手勢共用同一組動作函式：

| 手把按鍵 | 動作 |
|---|---|
| 十字鍵 左 / 右 | 提醒頁 / 新聞頁（同方向再觸發一次回首頁） |
| 十字鍵 上 / 下 | 首頁月曆 ±21 天；提醒頁 / 新聞頁捲動 |
| A / B / START | 回首頁 |
| L / R | 首頁月曆 ±7 天細調 |
| SELECT / HOME | 離開應用 |

韌體支援 `controller.on("ble-main", fn)` 時走事件訂閱（`event.pressed` 即按下邊沿）；舊韌體自動退回 `controller.state()` 由主計時器輪詢，並忽略啟動或重連時已按住的鍵。手把**不修改待辦資料**，與設備端唯讀約定一致。管理頁「設備操作」卡會回顯手把連線狀態、目前位元遮罩與最近按下位，便於核對按鍵映射。

### 三個視圖

| 視圖 | 內容 | 該視圖內上 / 下鍵 |
|---|---|---|
| **首頁** | 大時間、日期星期 + 農曆、天氣實況（溫度 / 天氣文字 / 圖示 / 城市 / 風力）、三日預報、提醒縮圖、三週月曆、新聞條 | 月曆 ±21 天 |
| **提醒** | 完整待辦清單（唯讀瀏覽） | 上下捲動 |
| **重要資訊** | 地方頻道新聞 TOP10，前三名高亮，頁尾顯示目前資料城市 | 上下捲動榜單 |

**設備端待辦唯讀**：新增、勾選、刪除統一在 WebUI 管理頁操作，按鍵與六軸都不修改待辦資料，避免握持時誤觸。

**主區自適應**：有待辦時提醒縮圖與月曆各占一半（149 / 146px）；待辦清空後提醒縮圖整塊隱藏、月曆拉滿 300px；重新加入待辦立即恢復兩欄。左鍵進入的提醒子頁始終可用。

### 傾斜手勢

官方 `app.on("imu", fn(_, roll, pitch, ...))` 發佈零校正角度（度），其中 **roll = 前後傾角（負為後仰）、pitch = 左右傾角**，與常見命名相反。方向符號未在韌體文件中承諾，在 `main.lua` 頂部留了常數，真機方向相反時把對應值取負即可，無需改狀態機：

| 常數 | 預設 | 說明 |
|---|---|---|
| `TILT_ANGLE` | 22° | 觸發閾值 |
| `TILT_NEUTRAL` | 10° | 回到該角度以內才允許再次觸發（遲滯，防連發） |
| `TILT_HOLD` | 3 幀 | 連續確認，濾掉手抖 |
| `TILT_COOL_MS` | 900ms | 觸發後冷卻 |
| `TILT_RIGHT_SIGN` | `1` | `pitch` 方向符號（反了改 `-1`） |
| `TILT_BACK_SIGN` | `-1` | `roll` 方向符號 |

判定取**主導軸**（`|pitch| >= |roll|` 判左右、否則判前後），一次手勢只觸發一個動作；回呼只做數值比較，確認後才整幀重繪，不阻塞 IMU 事件源。離開時 `app.on("imu", nil)` 解綁。

## 資料來源

### 天氣

與官方 weather 應用一致，經韌體內建 CubicServer 代理請求和風天氣（QWeather）：

| 端點 | 用途 | 更新 |
|---|---|---|
| `/v1/weather/cities?location=<城市>&number=1&lang=zh` | 城市名解析為 location id，快取到 `weather_cache.json` | 按需 |
| `/v1/weather/now?location=<id>&unit=m&lang=zh` | 實況：溫度 / 天氣文字 / 濕度 / 風力等級 / 風向 / icon | 60 秒 |
| `/v1/weather/3d?location=<id>&unit=m&lang=zh` | 三日預報：最高 / 最低溫、天氣文字、icon | 10 分鐘 |

城市預設取設備 `/sd/apps/settings.json` 的 `weather_address`（未設定時為「東莞」），管理頁可覆蓋、留空則跟隨設備設定。回應支援 gzip 解壓；`code != "200"` 或 HTTP 失敗會記錄錯誤並在管理頁顯示，30 秒後重試。icon 代碼對應到 7 種卡通圖示（晴 / 多雲 / 陰 / 雨 / 雪 / 雷 / 霧），取不到資料顯示 `--`。風力等級缺失時按官方蒲福風級閾值由風速推算。

### 新聞

城市即騰訊地方頻道的 **channelKey**（`https://news.qq.com/d/<key>`），不是中文城市名，也不是任意拼音。實測任意 key 都可能回傳 HTTP 200，未開通頻道是空殼頁；判定有效須看頁面是否內嵌 `<script type="application/ld+json">` 且 `mainEntity.itemListElement` 有條目。該 JSON-LD 由伺服器端渲染，直接給出標題、文章 URL、發佈時間、作者，無需無頭瀏覽器。

`cities.json` 是 PC 抓取腳本與 WebUI 共用的頻道表，收錄 24 個逐個驗證有資料的頻道：

| 類型 | 頻道 |
|---|---|
| 直轄市 / 主要城市 | `dg` 東莞（預設）、`bj` 北京、`sh` 上海、`gz` 廣州、`sz` 深圳、`cq` 重慶、`tj` 天津、`hz` 杭州、`nj` 南京、`suz` 蘇州、`nb` 寧波、`wz` 溫州、`hhht` 呼和浩特 |
| 省級地方站 | `gd` 廣東、`cd` 四川、`js` 江蘇、`zj` 浙江、`sd` 山東、`hb` 湖北、`hn` 湖南、`fj` 福建、`ln` 遼寧、`yn` 雲南、`heb` 河北 |

注意 key 並非標準拼音縮寫：`suz`=蘇州、`hhht`=呼和浩特、`heb`=河北、`cd`=四川。其它頻道可在管理頁直接填自訂 key（取自官方網頁的 `channelKey`）。

**設備端自動更新**：開機立即請求 `https://news.qq.com/d/<key>`，之後每 12 小時一次（由 1000ms 主計時器計數判斷，無額外計時器），失敗 5 分鐘後重試；解析 JSON-LD 取前 10 條寫入 `news_cache.json`，開機先讀快取（城市不符則不用）。切換城市後立即強制更新，設定城市即目標頻道，無需電腦端重抓資料。更新失敗或解析失敗時保留上次成功 / 內嵌備援資料，不會把新聞條清空。韌體若無通用 `http.get`，自動更新關閉並使用 `news_data.lua` 內嵌資料，管理頁會提示原因。

## WebUI 管理頁

同一 WiFi 下用瀏覽器開啟 `http://<設備IP>/apps/DailyInfo/`（`app.route_base()` 對應地址），即可載入 `control.html`。卡片自上而下：✅ 待辦清單 → 🕐 設備時間 → 🌤 天氣設定 → 📰 新聞設定 → 🎮 設備操作。

- **待辦清單**：新增（可選工作 / 生活 / 理財標籤）、刪除、勾選完成
- **設備時間**：檢視目前時間與 NTP 狀態；「同步電腦時間」呼叫 `time.set()`，「啟動 NTP」呼叫 `time.initntp()`
- **天氣設定**：修改天氣城市，檢視實況狀態（含濕度，僅管理頁顯示）
- **新聞設定**：24 個內建頻道或自訂 channelKey + 中文名；回顯示更新狀態、更新時間、來源與下次更新時間
- **設備操作**：按鍵與傾斜對應速查

路由基於官方 `httpd.dynamic(method, route, handler)`，handler 回傳 `{status, type, headers, body}` 回應表；管理頁用自身 `location.pathname` 推導基礎路徑，不寫死宿主位址。所有 POST 均回傳完整的 `state`，前端無需二次請求。

| 方法 | 路由 | 說明 |
|---|---|---|
| GET | `/` | 管理頁 |
| GET | `/state` | 完整狀態：待辦、時鐘、天氣狀態、新聞設定與更新狀態 |
| POST | `/api/todos/add` `/api/todos/del` `/api/todos/toggle` | 待辦新增 / 刪除 / 勾選 |
| POST | `/api/env` | 設定天氣城市 |
| POST | `/api/news` | 設定新聞城市（channelKey，可選中文名）並立即更新 |
| POST | `/api/time` `/api/ntp` | 同步電腦時間 / 啟動 NTP |

## 維護

### 抓取腳本

`fetch_news.py` 只讀 SSR 頁面 + JSON-LD（不依賴瀏覽器），產生網頁版 `news_data.js` 與設備離線備援 `package/news_data.lua`，清理標題裡的組合裝飾符，並在出現新漢字時按需擴充字庫。

```bash
python fetch_news.py                       # 沿用 news_city.json 記住的城市
python fetch_news.py --city sz             # 抓深圳頻道，並記住本次選擇
python fetch_news.py --list                # 列出 24 個內建頻道
python fetch_news.py --city xx --name 某某  # 自訂未收錄的 channelKey
```

設備日常顯示不依賴 PC 端；PC 端腳本用於網頁版資料與設備端離線備援資料，已有排程每 12 小時按 `news_city.json` 記住的城市自動執行。

### 字庫

`gen_font.py` 掃描 `package/*.lua`、`control.html`、`cities.json` 與新聞資料裡的全部中文，一次產生 8 / 10 / 12 / 16 / 28 五檔 2bpp 子集字庫（依賴 `lv_font_conv` 與系統 `Noto Sans SC Medium` 字型，參數與官方一致），共約 250KB、約 870 字。

```bash
python gen_font.py
```

**關鍵限制**：`lv_canvas_draw_text` 的 `dsc.font_size` 在韌體上不生效，字號完全由 `lv_font_load` 載入的字庫 bin 決定；因此修改任何會顯示的中文文案後都要重跑一次該腳本，並把 `font/*.bin` 全部拷到 SD 卡，否則新字顯示為缺字。8px 檔專供月曆格內農曆，28px 檔專供首頁時間；缺檔時 `fontFor()` 自動回退到最接近的檔位，版面仍留足空間。

### 官方 API 對照

| 用途 | 官方介面 |
|---|---|
| 幀繪製 | `lv_canvas_create` / `frame_begin` / `frame_end` / `draw_rect` / `draw_text` / `draw_line` |
| 中文 | `lv_font_load(path)` → font handle、`lv_font_free` 逐個釋放 |
| 時間 | `time.get` / `time.getlocal` / `time.epoch2cal` / `time.settimezone` / `time.initntp` / `time.set` |
| 天氣 | `http.cubicserver.get(path, headers, cb)`、`zlib.isgzip` / `zlib.gunzip` |
| 新聞 | `http.get(url[, options][, cb])`（通用 HTTPS GET） |
| 按鍵 | `key.on(fn)`，`fn(code, evt)`，事件 `SHORT` / `LONG_START`，離開前 `key.off()` |
| 傾斜 | `app.on("imu", fn)` / `app.on("imu", nil)`，同名事件重複註冊會取代舊回呼 |
| 手把 | `controller.on("ble-main", fn)`（事件給出 `buttons` / `pressed` / `released`）、`controller.state("ble-main")`（輪詢備援），離開前 `controller.on("ble-main", nil)` |
| 計時器 | 僅主 `tmr.create():alarm(1000, ALARM_AUTO, cb)` 整幀更新，離開時 `stop` + `unregister` |
| 持久化 | `file.getcontents` / `file.putcontents`、`sjson.encode` / `sjson.decode` |
| WebUI | `httpd.start({webroot, auto_index, max_handlers})` / `httpd.dynamic` / `httpd.unregister` / `httpd.stop` |
| 生命週期 | `app.current().entry`、`app.route_base()`、`app.exiting()`、`app.exit()` |

## 參考

- [HoloCubic Lua API](https://www.holocubic.com/api.html)
- [holocubic-apps / weather](https://github.com/clocteck/holocubic-apps/tree/main/weather)
- 騰訊新聞地方頻道（`news.qq.com/d/<key>`）、和風天氣（QWeather）、LVGL 8.3
