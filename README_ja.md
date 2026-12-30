# DailyInfo · デイリーダッシュボード

[简体中文](README.md) | [繁體中文](README_zh-TW.md) | [English](README_en.md) | [日本語](README_ja.md)

> 本ページは[簡体字中国語の README](README.md)からの翻訳です。原文がマスター文書です。

[HoloCubic](https://www.holocubic.com/api.html)（ESP32-S3）向けの 320×240 デイリー情報ダッシュボードです。Lua + LVGL 8.3 の Canvas でフレーム単位に描画します。時刻、日付と旧暦、現在の天気と 3 日予報、ToDo、3 週間カレンダー、ローカルニュース TOP10 を 1 画面にまとめます。

![DailyInfo のホーム画面](image.png)

## 特徴

- **3 つのビュー**：ホーム / リマインダー一覧 / ニュースランキングを、ボタン・コントローラーまたは 6 軸の傾きで切り替え
- **天気**：和風天気（QWeather）の実況 + 3 日予報、カートゥーン調の天気アイコン 7 種を内蔵
- **3 週間カレンダー**：先週 / 今週 / 来週の 21 日分。各セルにグレゴリオ暦の日と旧暦を表示。ウィンドウ全体を ±21 日シフト、長押しで ±7 日の微調整
- **ニュース**：騰訊の地方チャンネル TOP10。デバイス側で 12 時間ごとに自動更新、都市を設定可能、ホームでは 3 秒ごとに 1 件を切り替え表示、オフライン用のフォールバックデータあり
- **ToDo**：スマートフォン / PC の管理ページで追加・削除・チェック。ホームのメイン領域は ToDo の有無で「2 カラム」と「カレンダー全幅」を自動切替
- **WebUI**：ToDo、デバイス時刻、天気の都市、ニュースの都市、操作早見表

## インストール

`package/` ディレクトリ全体をデバイスの SD カード `/sd/apps/DailyInfo/` に、構造を保ったままコピーします。

```
/sd/apps/DailyInfo/
├── app.info              アプリのメタデータ（多言語名 / アイコン / バージョン）
├── main.png              アプリアイコン（128×128）
├── main.lua              メインプログラム：描画・入力・ライフサイクル
├── font/                 5 段階の中文サブセットフォント 8/10/12/16/28 + chars.txt
├── lunar.lua             旧暦計算（1900–2100、グレゴリオ暦 / 旧暦の祝日を含む）
├── clock.lua             時刻ユーティリティ（公式 time モジュール + 純アルゴリズムによるフォールバック）
├── weather.lua           天気データ（CubicServer プロキシ + 和風天気）
├── news.lua              ニュースの自動更新・キャッシュ・フォールバック
├── news_data.lua         組み込みのオフライン用ニュースデータ
├── cities.json           公式地方チャンネル一覧（24 件）
├── web.lua               WebUI バックエンド（httpd ルート）
├── control.html          スマートフォン / PC 用の管理ページ
└── *.json                実行時に生成：todos / config / weather_cache / news_cache
```

デバイスは `app.info` をスキャンしてアプリを認識します（アプリ一覧での表示名は中国語で「每日简报」）。

> 更新時は **`package/` 全体を上書きしてください**。`main.lua`、`web.lua`、`control.html`、`font/*.bin` は連動して変更されることが多く、単一ファイルだけをコピーすると「デバイスのロジックは新しいのに管理ページの表示は古い」といった不整合が起きます。

**ファームウェア要件**：Lua + LVGL Canvas（`lv_canvas_create` / `lv_font_load`）、`http.cubicserver.get`（天気プロキシ）、汎用の `http.get`（ニュース更新）、`app.on("imu", ...)`（傾きジェスチャ）、`controller`（HID Pad コントローラー）。これらは個別にフォールバックします：ニュースは `news_data.lua` の組み込みデータ、傾きはボタン操作のみ、`controller.on` が無ければ `controller.state()` のポーリング、`controller` 自体が無ければコントローラーは利用不可、となり他の機能には影響しません。ファームウェア機能の呼び出しはすべて検出と `pcall` で保護しているため、API が無くても起動時にクラッシュしません。

## 使い方

### 操作

| 入力 | 動作 |
|---|---|
| 左ボタン / 左に傾ける | **リマインダー**を表示。既にリマインダーならホームに戻る |
| 右ボタン / 右に傾ける | **ニュース**を表示。既にニュースならホームに戻る |
| 上ボタン / 前に傾ける | 3 週間カレンダーを**未来へ 21 日シフト** |
| 下ボタン / 後ろに傾ける | 3 週間カレンダーを**過去へ 21 日シフト** |
| 左 / 右ボタンの長押し | ウィンドウを −7 / +7 日微調整 |
| HOME ボタン | アプリを終了 |

ボタンと傾きは同じアクション関数を共有し、効果は完全に等価です。リマインダーから右に傾ければニュースへ、その逆も直接移動します。シフトは `clock.dateAdd()` が処理し、月・年の繰り上がりは自動です。ウィンドウを動かすと今日が現在の 3 週間に含まれなくなることがありますが、これは想定どおりの動作です。

### HID Pad コントローラー

公式の「手柄服务」（hidpad）をインストールして有効にすると、Bluetooth コントローラーが `controller` の `ble-main` 標準マッピング経由でつながり、本体ボタンや傾きジェスチャと同じアクション関数を共有します。

| コントローラーのボタン | 動作 |
|---|---|
| 十字キー 左 / 右 | リマインダー / ニュース（同じ方向の再操作でホームへ） |
| 十字キー 上 / 下 | ホームではカレンダー ±21 日、リマインダー / ニュースではスクロール |
| A / B / START | ホームへ戻る |
| L / R | ホームでカレンダー ±7 日の微調整 |
| SELECT / HOME | アプリを終了 |

`controller.on("ble-main", fn)` が使える場合はイベント購読（`event.pressed` がそのまま押下エッジ）、古いファームウェアでは `controller.state()` をメインタイマーからポーリングし、起動時・再接続時に押しっぱなしのボタンは無視します。コントローラーは **ToDo データを変更しません**（デバイス側は読み取り専用）。管理ページの「デバイス操作」カードに接続状態・現在のボタンビットマップ・直近の押下ビットを表示するので、マッピングの確認が簡単です。

### 3 つのビュー

| ビュー | 内容 | このビュー内の上 / 下ボタン |
|---|---|---|
| **ホーム** | 大きな時刻、日付・曜日 + 旧暦、天気実況（気温 / 天気テキスト / アイコン / 都市 / 風力）、3 日予報、ToDo プレビュー、3 週間カレンダー、ニュースバー | カレンダー ±21 日 |
| **リマインダー** | ToDo の完全な一覧（読み取り専用） | 上下スクロール |
| **重要情報** | 地方チャンネルのニュース TOP10。上位 3 件をハイライト、フッターにデータの都市を表示 | ランキングをスクロール |

**デバイス側の ToDo は読み取り専用**：追加・チェック・削除は WebUI の管理ページで行い、ボタンも 6 軸も ToDo データを変更しません。手持ちの際の誤操作を防ぐためです。

**メイン領域の自動切替**：ToDo がある場合はプレビューとカレンダーが半分ずつ（149 / 146px）、空になるとプレビュー全体が非表示になりカレンダーが 300px に拡がります。ToDo を再追加すると即座に 2 カラムへ戻ります。左ボタンで入るリマインダーのサブビューは常に利用できます。

### 傾きジェスチャ

公式の `app.on("imu", fn(_, roll, pitch, ...))` はゼロ補正済みの角度（度）を通知します。**roll が前後方向の角度（負＝後ろ）、pitch が左右方向の角度**で、一般的な命名とは逆です。符号の規約はファームウェアのドキュメントで保証されていないため、`main.lua` 先頭に定数を用意しています。実機で左右・前後が逆なら対応する値の符号を反転するだけで、ステートマシンの変更は不要です。

| 定数 | デフォルト | 意味 |
|---|---|---|
| `TILT_ANGLE` | 22° | 発火しきい値 |
| `TILT_NEUTRAL` | 10° | この角度以内に戻って初めて次の発火を許可（ヒステリシス） |
| `TILT_HOLD` | 3 フレーム | 連続確認で手ぶれを除去 |
| `TILT_COOL_MS` | 900ms | 発火後のクールダウン |
| `TILT_RIGHT_SIGN` | `1` | `pitch` の符号（逆なら `-1`） |
| `TILT_BACK_SIGN` | `-1` | `roll` の符号 |

判定は**支配的な軸**で行います（`|pitch| >= |roll|` なら左右、そうでなければ前後）。1 回のジェスチャで発火するアクションは 1 つだけです。コールバックは数値比較のみ行い、確定後に全体再描画するため IMU のイベント源をブロックしません。終了時に `app.on("imu", nil)` で解除します。

## データソース

### 天気

公式の weather アプリと同じく、ファームウェア内蔵の CubicServer プロキシ経由で和風天気（QWeather）にアクセスします。

| エンドポイント | 用途 | 更新間隔 |
|---|---|---|
| `/v1/weather/cities?location=<都市>&number=1&lang=zh` | 都市名を location id に解決し `weather_cache.json` にキャッシュ | 必要時 |
| `/v1/weather/now?location=<id>&unit=m&lang=zh` | 実況：気温 / 天気テキスト / 湿度 / 風力等級 / 風向 / icon | 60 秒 |
| `/v1/weather/3d?location=<id>&unit=m&lang=zh` | 3 日予報：最高 / 最低気温、天気テキスト、icon | 10 分 |

都市はデバイスの `/sd/apps/settings.json` にある `weather_address` をデフォルトとし（未設定時は東莞）、管理ページで上書きできます。空欄ならデバイス設定に従います。レスポンスは gzip に対応し、`code != "200"` や HTTP 失敗時はエラーを記録して管理ページに表示し、30 秒後に再試行します。icon コードは 7 種のカートゥーンアイコン（晴 / 一部曇り / 曇り / 雨 / 雪 / 雷 / 霧）にマッピングされ、データが取れない場合は `--` を表示します。風力等級が無い場合は公式のビューフォート風級しきい値に基づき風速から推算します。

### ニュース

「都市」とは騰訊の地方チャンネルの **channelKey**（`https://news.qq.com/d/<key>`）のことです。中国語の都市名でも、任意のピンインでもありません。実際にはどんな key でも HTTP 200 が返り得ますが、未開設のチャンネルは空の殻ページです。有効かどうかは、ページに `<script type="application/ld+json">` が埋め込まれ `mainEntity.itemListElement` に項目があるかで判定します。この JSON-LD はサーバーサイドレンダリングで、タイトル・記事 URL・公開時刻・著者を直接提供するため、ヘッドレスブラウザは不要です。

`cities.json` は PC 側の取得スクリプトと WebUI が共有するチャンネル一覧で、個別にデータ確認済みの 24 チャンネルを収録しています。

| 種別 | チャンネル |
|---|---|
| 直轄市 / 主要都市 | `dg` 東莞（デフォルト）、`bj` 北京、`sh` 上海、`gz` 広州、`sz` 深圳、`cq` 重慶、`tj` 天津、`hz` 杭州、`nj` 南京、`suz` 蘇州、`nb` 寧波、`wz` 温州、`hhht` フフホト |
| 省級の地方サイト | `gd` 広東、`cd` 四川、`js` 江蘇、`zj` 浙江、`sd` 山東、`hb` 湖北、`hn` 湖南、`fj` 福建、`ln` 遼寧、`yn` 雲南、`heb` 河北 |

key は標準的なピンイン略記ではない点に注意してください：`suz` = 蘇州、`hhht` = フフホト、`heb` = 河北、`cd` = 四川。その他のチャンネルは管理ページでカスタム key（公式ページの `channelKey`）を直接入力できます。

**デバイス側の自動更新**：起動直後に `https://news.qq.com/d/<key>` へリクエストし、以降 12 時間ごとに実行します（1000ms のメインタイマーのカウントで判定し、追加タイマーは無し）。失敗時は 5 分後に再試行します。JSON-LD を解析して先頭 10 件を `news_cache.json` に書き込み、起動時はまずキャッシュを読みます（都市が不一致なら使用しません）。都市を切り替えると即座に強制更新され、設定した都市がそのまま対象チャンネルになるため、PC 側での再取得は不要です。更新・解析に失敗しても前回成功したデータ / 組み込みのフォールバックデータを保持し、ニュースバーが空になることはありません。ファームウェアに汎用 `http.get` が無い場合は自動更新を無効にして `news_data.lua` を使い、管理ページに理由を表示します。

## WebUI 管理ページ

同じ WiFi 内でブラウザから `http://<デバイスIP>/apps/DailyInfo/`（`app.route_base()` に対応するアドレス）を開くと `control.html` が表示されます。カードは上から順に：✅ ToDo → 🕐 デバイス時刻 → 🌤 天気設定 → 📰 ニュース設定 → 🎮 デバイス操作。

- **ToDo**：追加（仕事 / 生活 / 資産運用のタグ付き可）、削除、完了チェック
- **デバイス時刻**：現在時刻と NTP 状態の確認。「PC 時刻と同期」は `time.set()`、「NTP 起動」は `time.initntp()` を呼びます
- **天気設定**：天気の都市を変更し、実況状態を確認（湿度は管理ページのみで表示）
- **ニュース設定**：24 の内蔵チャンネル、またはカスタム channelKey + 表示名。更新状態・更新時刻・ソース・次回更新を表示
- **デバイス操作**：ボタンと傾きの対応早見表

ルートは公式の `httpd.dynamic(method, route, handler)` を使用し、ハンドラは `{status, type, headers, body}` のレスポンステーブルを返します。管理ページは自身の `location.pathname` からベースパスを導出し、ホストアドレスをハードコードしません。すべての POST は完全な `state` を返すため、フロントエンドの 2 回目のリクエストは不要です。

| メソッド | ルート | 用途 |
|---|---|---|
| GET | `/` | 管理ページ |
| GET | `/state` | 完全な状態：ToDo、時刻、天気状態、ニュース設定と更新状態 |
| POST | `/api/todos/add` `/api/todos/del` `/api/todos/toggle` | ToDo の追加 / 削除 / チェック切替 |
| POST | `/api/env` | 天気の都市を設定 |
| POST | `/api/news` | ニュースの都市（channelKey、表示名は任意）を設定し即時更新 |
| POST | `/api/time` `/api/ntp` | PC 時刻と同期 / NTP 起動 |

## メンテナンス

### 取得スクリプト

`fetch_news.py` は SSR ページ + JSON-LD のみを読み（ブラウザ不要）、Web 版の `news_data.js` とデバイス側オフライン用の `package/news_data.lua` を生成し、タイトルから結合装飾文字を除去し、新しい漢字が現れた場合はフォントを拡張します。

```bash
python fetch_news.py                          # news_city.json に記録された都市を使用
python fetch_news.py --city sz                # 深圳を取得し、今回の選択を記録
python fetch_news.py --list                   # 24 の内蔵チャンネルを一覧表示
python fetch_news.py --city xx --name 某市     # 一覧に無い channelKey を指定
```

デバイスの日常表示は PC に依存しません。PC 側スクリプトは Web 版データとオフライン用データのためのもので、`news_city.json` に記録された都市を対象に 12 時間ごとの定期タスクが既に設定されています。

### フォント

`gen_font.py` は `package/*.lua`、`control.html`、`cities.json`、ニュースデータに含まれる全ての中国語文字をスキャンし、8 / 10 / 12 / 16 / 28 の 5 段階の 2bpp サブセットフォントを一度に生成します（`lv_font_conv` とシステムの `Noto Sans SC Medium` が必要。パラメータは公式アプリと同じ）。合計約 250KB、約 870 グリフです。

```bash
python gen_font.py
```

**重要な制約**：このファームウェアでは `lv_canvas_draw_text` の `dsc.font_size` が効かず、サイズは `lv_font_load` で読み込んだフォント bin だけで決まります。そのため、表示される中国語の文言を変更したら必ずこのスクリプトを再実行し、`font/*.bin` をすべて SD カードへコピーしてください。そうしないと、新しい文字はグリフが不足して表示されません。8px はカレンダーセル内の旧暦、28px はホームの時刻専用です。該当サイズが無い場合 `fontFor()` が最も近い段階へフォールバックし、レイアウトには十分な余白が確保されています。

### 公式 API 対応表

| 用途 | 公式 API |
|---|---|
| フレーム描画 | `lv_canvas_create` / `frame_begin` / `frame_end` / `draw_rect` / `draw_text` / `draw_line` |
| 中国語表示 | `lv_font_load(path)` → font handle、`lv_font_free` で個別に解放 |
| 時刻 | `time.get` / `time.getlocal` / `time.epoch2cal` / `time.settimezone` / `time.initntp` / `time.set` |
| 天気 | `http.cubicserver.get(path, headers, cb)`、`zlib.isgzip` / `zlib.gunzip` |
| ニュース | `http.get(url[, options][, cb])`（汎用 HTTPS GET） |
| ボタン | `key.on(fn)`、`fn(code, evt)`、イベント `SHORT` / `LONG_START`、終了前に `key.off()` |
| 傾き | `app.on("imu", fn)` / `app.on("imu", nil)`。同名イベントの再登録は旧コールバックを置き換え |
| コントローラー | `controller.on("ble-main", fn)`（イベントに `buttons` / `pressed` / `released`）、`controller.state("ble-main")`（ポーリング時）、終了前に `controller.on("ble-main", nil)` |
| タイマー | 全体再描画は `tmr.create():alarm(1000, ALARM_AUTO, cb)` の 1 本のみ、終了時に `stop` + `unregister` |
| 永続化 | `file.getcontents` / `file.putcontents`、`sjson.encode` / `sjson.decode` |
| WebUI | `httpd.start({webroot, auto_index, max_handlers})` / `httpd.dynamic` / `httpd.unregister` / `httpd.stop` |
| ライフサイクル | `app.current().entry`、`app.route_base()`、`app.exiting()`、`app.exit()` |

## 参考リンク

- [HoloCubic Lua API](https://www.holocubic.com/api.html)
- [holocubic-apps / weather](https://github.com/clocteck/holocubic-apps/tree/main/weather)
- 騰訊新聞の地方チャンネル（`news.qq.com/d/<key>`）、和風天気（QWeather）、LVGL 8.3
