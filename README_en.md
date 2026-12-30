# DailyInfo · Daily Dashboard

[简体中文](README.md) | [繁體中文](README_zh-TW.md) | [English](README_en.md) | [日本語](README_ja.md)

> Translated from the [Simplified Chinese README](README.md), which is the maintained source.

A 320×240 daily dashboard for [HoloCubic](https://www.holocubic.com/api.html) (ESP32-S3), rendered frame by frame with Lua + LVGL 8.3 Canvas. Time, date and lunar calendar, current weather and a 3-day forecast, todos, a 3-week calendar and local news TOP10 — all on one screen.

![DailyInfo home screen](image.png)

## Features

- **Three views**: home dashboard / reminder list / news ranking, switched by buttons, controller or 6-axis tilt
- **Weather**: QWeather current conditions + 3-day forecast, with 7 built-in cartoon weather icons
- **3-week calendar**: last week / this week / next week, 21 days; each cell shows the Gregorian day and the lunar date; shift the whole window by ±21 days, or fine-tune by ±7 days with a long press
- **News**: Tencent local channel TOP10, auto-refreshed on the device every 12 hours, configurable city, one headline rotating every 3 seconds on the home screen, with offline fallback data
- **Todos**: add / delete / check off from the management page on a phone or PC; the home main area automatically switches between two columns and a full-width calendar
- **WebUI**: todos, device time, weather city, news city, and a control quick reference

## Installation

Copy the whole `package/` directory to `/sd/apps/DailyInfo/` on the device SD card, keeping the structure:

```
/sd/apps/DailyInfo/
├── app.info              App metadata (localized names / icon / version)
├── main.png              App icon (64x64)
├── main.lua              Main program: drawing, input, lifecycle
├── font/                 Five CJK subset font sizes 8/10/12/16/28 + chars.txt
├── lunar.lua             Lunar calendar (1900-2100, Gregorian / lunar festivals)
├── clock.lua             Time helpers (official time module + pure-algorithm fallback)
├── weather.lua           Weather data (CubicServer proxy + QWeather)
├── news.lua              News auto-refresh, cache and fallback
├── news_data.lua         Embedded offline news fallback
├── cities.json           Official local channel table (24 entries)
├── web.lua               WebUI backend (httpd routes)
├── control.html          Management page for phone / PC
└── *.json                Generated at runtime: todos / config / weather_cache / news_cache
```

The device scans `app.info` to recognize the app (shown as「每日简报」in the app list).

> When updating, **replace the whole `package/` directory**: `main.lua`, `web.lua`, `control.html` and `font/*.bin` often change together. Copying only a single file can leave device logic and the management page out of sync.

**Firmware requirements**: Lua + LVGL Canvas (`lv_canvas_create` / `lv_font_load`), `http.cubicserver.get` (weather proxy), the generic `http.get` (news refresh), `app.on("imu", ...)` (tilt gestures) and `controller` (HID Pad). These capabilities degrade independently: news falls back to the embedded `news_data.lua`, tilt falls back to buttons, and the pad falls back to polling `controller.state()` when `controller.on` is absent (or is unavailable entirely without `controller`). All other features are unaffected. All firmware capability calls are probed and wrapped in `pcall`, so a missing API never crashes startup.

## Usage

### Controls

| Input | Action |
|---|---|
| Left button / tilt left | Open the **Reminders** view; back to Home if already there |
| Right button / tilt right | Open the **News** view; back to Home if already there |
| Up button / tilt forward | Shift the 3-week calendar **21 days into the future** |
| Down button / tilt backward | Shift the 3-week calendar **21 days into the past** |
| Long press left / right | Fine-tune the window by −7 / +7 days |
| HOME button | Exit the app |

Buttons and tilt share the same action functions and are fully equivalent; tilting right from Reminders goes straight to News and vice versa. Shifting uses `clock.dateAdd()` with automatic month/year rollover. Once the window moves away, today may no longer be inside the current three weeks — this is expected.

### HID Pad controller

With the official "Controller Service" (hidpad) installed and enabled, a Bluetooth pad connects through the standard `ble-main` mapping of `controller` and shares the same action functions as the device buttons and tilt gestures:

| Pad button | Action |
|---|---|
| D-pad left / right | Reminders / News (same direction again returns Home) |
| D-pad up / down | Calendar ±21 days on Home; scroll in Reminders / News |
| A / B / START | Back to Home |
| L / R | Calendar ±7 days fine-tune on Home |
| SELECT / HOME | Exit the app |

When `controller.on("ble-main", fn)` is available the app subscribes to events (`event.pressed` is already the press edge); older firmware falls back to polling `controller.state()` from the main timer and ignores buttons already held at startup or reconnect. The pad **never modifies todo data**, consistent with the read-only device policy. The "Controls" card on the management page shows connection status, the current button bitmap and the most recent press, which makes it easy to verify the mapping.

### Three views

| View | Content | Up / Down inside this view |
|---|---|---|
| **Home** | Large clock, date + weekday + lunar date, current weather (temperature / condition text / icon / city / wind), 3-day forecast, todo preview, 3-week calendar, news ticker | Calendar ±21 days |
| **Reminders** | Full todo list (read-only browsing) | Scroll up / down |
| **Important Info** | Local channel news TOP10, top three highlighted, current data city in the footer | Scroll the ranking |

**Todos are read-only on the device**: adding, checking and deleting are done exclusively in the WebUI management page; neither buttons nor the IMU modify todo data, which avoids accidental input while holding the device.

**Adaptive main area**: with todos present, the preview and the calendar split the area in half (149 / 146px); once the list is empty, the preview is hidden entirely and the calendar expands to the full 300px; adding a todo restores the two columns immediately. The Reminders sub-view reached with the left button is always available.

### Tilt gestures

The official `app.on("imu", fn(_, roll, pitch, ...))` publishes zero-corrected angles in degrees, where **roll is the fore/aft angle (negative = backward) and pitch is the left/right angle** — the opposite of the usual naming. The sign conventions are not guaranteed by the firmware docs, so constants are exposed at the top of `main.lua`; if a direction is inverted on your device, just negate the corresponding value without touching the state machine:

| Constant | Default | Meaning |
|---|---|---|
| `TILT_ANGLE` | 22° | Trigger threshold |
| `TILT_NEUTRAL` | 10° | Must return within this angle before the next trigger (hysteresis) |
| `TILT_HOLD` | 3 frames | Consecutive samples required, filters hand shake |
| `TILT_COOL_MS` | 900ms | Cooldown after a trigger |
| `TILT_RIGHT_SIGN` | `1` | `pitch` sign (use `-1` if inverted) |
| `TILT_BACK_SIGN` | `-1` | `roll` sign |

The **dominant axis** wins (`|pitch| >= |roll|` selects left/right, otherwise fore/aft), so one gesture triggers exactly one action. The callback only compares numbers and a full-frame redraw happens after confirmation, without blocking the IMU event source. `app.on("imu", nil)` unbinds on exit.

## Data sources

### Weather

Same as the official weather app: requests to QWeather through the firmware's built-in CubicServer proxy.

| Endpoint | Purpose | Refresh |
|---|---|---|
| `/v1/weather/cities?location=<city>&number=1&lang=zh` | Resolve a city name to a location id, cached in `weather_cache.json` | On demand |
| `/v1/weather/now?location=<id>&unit=m&lang=zh` | Current: temperature / condition text / humidity / wind scale / wind direction / icon | 60 s |
| `/v1/weather/3d?location=<id>&unit=m&lang=zh` | 3-day forecast: high / low, condition text, icon | 10 min |

The city defaults to `weather_address` in `/sd/apps/settings.json` on the device (fallback: Dongguan), and can be overridden in the management page; leaving it blank follows the device setting. gzip responses are supported; a `code != "200"` or HTTP failure is logged and shown in the management page, with a retry after 30 seconds. Icon codes map to 7 cartoon icons (sunny / partly / cloudy / rain / snow / thunder / fog); unavailable data shows `--`. If the wind scale is missing, it is derived from wind speed using the official Beaufort thresholds.

### News

A "city" is the **channelKey** of a Tencent local channel (`https://news.qq.com/d/<key>`) — not a Chinese city name, and not an arbitrary pinyin string. In practice any key may return HTTP 200, but an unopened channel is an empty shell; a valid one must embed `<script type="application/ld+json">` with entries in `mainEntity.itemListElement`. That JSON-LD is server-rendered and exposes titles, article URLs, publish times and authors directly, so no headless browser is needed.

`cities.json` is the channel table shared by the PC fetch script and the WebUI, containing 24 individually verified channels:

| Type | Channels |
|---|---|
| Municipalities / major cities | `dg` Dongguan (default), `bj` Beijing, `sh` Shanghai, `gz` Guangzhou, `sz` Shenzhen, `cq` Chongqing, `tj` Tianjin, `hz` Hangzhou, `nj` Nanjing, `suz` Suzhou, `nb` Ningbo, `wz` Wenzhou, `hhht` Hohhot |
| Provincial sites | `gd` Guangdong, `cd` Sichuan, `js` Jiangsu, `zj` Zhejiang, `sd` Shandong, `hb` Hubei, `hn` Hunan, `fj` Fujian, `ln` Liaoning, `yn` Yunnan, `heb` Hebei |

Note that keys are not standard pinyin abbreviations: `suz` = Suzhou, `hhht` = Hohhot, `heb` = Hebei, `cd` = Sichuan. Other channels can be entered as a custom key in the management page (take it from the official page's `channelKey`).

**On-device auto-refresh**: requests `https://news.qq.com/d/<key>` immediately at startup and then every 12 hours (decided by the 1000ms main timer counter, no extra timer), retrying 5 minutes after a failure; parses JSON-LD, keeps the first 10 items and writes `news_cache.json`, which is loaded at startup (ignored if the city does not match). Changing the city forces an immediate refresh — the configured city *is* the target channel, so no PC-side re-fetch is needed. On refresh or parse failure the last successful / embedded fallback data is kept, so the news ticker is never emptied. If the firmware lacks the generic `http.get`, auto-refresh is disabled and `news_data.lua` is used; the management page explains why.

## WebUI management page

On the same WiFi, open `http://<device IP>/apps/DailyInfo/` (the address behind `app.route_base()`) in a browser to load `control.html`. Cards from top to bottom: ✅ Todos → 🕐 Device time → 🌤 Weather → 📰 News → 🎮 Controls.

- **Todos**: add (optional Work / Life / Finance tags), delete, check off
- **Device time**: view current time and NTP status; "Sync PC time" calls `time.set()`, "Start NTP" calls `time.initntp()`
- **Weather**: change the weather city, inspect current conditions (including humidity, shown only here)
- **News**: one of 24 built-in channels or a custom channelKey + display name; shows refresh status, update time, source and next refresh
- **Controls**: quick reference for button and tilt mappings

Routes use the official `httpd.dynamic(method, route, handler)`; a handler returns `{status, type, headers, body}` and the page derives its base path from its own `location.pathname` instead of hardcoding a host. Every POST returns the full `state`, so the frontend needs no second request.

| Method | Route | Purpose |
|---|---|---|
| GET | `/` | Management page |
| GET | `/state` | Full state: todos, clock, weather status, news config and refresh status |
| POST | `/api/todos/add` `/api/todos/del` `/api/todos/toggle` | Add / delete / toggle a todo |
| POST | `/api/env` | Set weather city |
| POST | `/api/news` | Set news city (channelKey, optional display name) and refresh immediately |
| POST | `/api/time` `/api/ntp` | Sync PC time / start NTP |

## Maintenance

### Fetch script

`fetch_news.py` reads only the SSR page + JSON-LD (no browser needed), generates `news_data.js` for the web version and `package/news_data.lua` as the offline fallback, strips combining marks from titles, and extends the font when new Chinese characters appear.

```bash
python fetch_news.py                          # reuse the city stored in news_city.json
python fetch_news.py --city sz                # fetch Shenzhen, remember the choice
python fetch_news.py --list                   # list the 24 built-in channels
python fetch_news.py --city xx --name "Foo"   # custom channelKey not in the list
```

Everyday on-device display does not depend on the PC; the script serves the web version and the offline fallback, and a scheduled task already runs it every 12 hours for the city stored in `news_city.json`.

### Fonts

`gen_font.py` scans all Chinese characters in `package/*.lua`, `control.html`, `cities.json` and the news data, then generates five 2bpp subset fonts at 8 / 10 / 12 / 16 / 28 (requires `lv_font_conv` and the system `Noto Sans SC Medium` font, with the same parameters as the official apps) — roughly 250KB and about 870 glyphs in total.

```bash
python gen_font.py
```

**Key constraint**: `dsc.font_size` in `lv_canvas_draw_text` has no effect on this firmware; the size is entirely determined by the font bin loaded through `lv_font_load`. Therefore, after changing any displayed Chinese string, rerun this script and copy all `font/*.bin` files to the SD card, otherwise new characters show as missing glyphs. The 8px font is used only for lunar dates inside calendar cells and the 28px font only for the home clock; if a size is missing, `fontFor()` falls back to the nearest available one with enough layout space reserved.

### Official API reference

| Purpose | Official API |
|---|---|
| Frame drawing | `lv_canvas_create` / `frame_begin` / `frame_end` / `draw_rect` / `draw_text` / `draw_line` |
| Chinese text | `lv_font_load(path)` → font handle, `lv_font_free` to release each |
| Time | `time.get` / `time.getlocal` / `time.epoch2cal` / `time.settimezone` / `time.initntp` / `time.set` |
| Weather | `http.cubicserver.get(path, headers, cb)`, `zlib.isgzip` / `zlib.gunzip` |
| News | `http.get(url[, options][, cb])` (generic HTTPS GET) |
| Buttons | `key.on(fn)`, `fn(code, evt)`, events `SHORT` / `LONG_START`, `key.off()` before exit |
| Tilt | `app.on("imu", fn)` / `app.on("imu", nil)`; registering the same event again replaces the old callback |
| Controller | `controller.on("ble-main", fn)` (event carries `buttons` / `pressed` / `released`), `controller.state("ble-main")` (poll fallback), `controller.on("ble-main", nil)` before exit |
| Timer | A single `tmr.create():alarm(1000, ALARM_AUTO, cb)` for full-frame refresh, `stop` + `unregister` on exit |
| Persistence | `file.getcontents` / `file.putcontents`, `sjson.encode` / `sjson.decode` |
| WebUI | `httpd.start({webroot, auto_index, max_handlers})` / `httpd.dynamic` / `httpd.unregister` / `httpd.stop` |
| Lifecycle | `app.current().entry`, `app.route_base()`, `app.exiting()`, `app.exit()` |

## References

- [HoloCubic Lua API](https://www.holocubic.com/api.html)
- [holocubic-apps / weather](https://github.com/clocteck/holocubic-apps/tree/main/weather)
- Tencent News local channels (`news.qq.com/d/<key>`), QWeather, LVGL 8.3
