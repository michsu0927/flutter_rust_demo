# flutter_rust_demo

不用 Google API / API key 的 YouTube 訂閱影片清單 App。
資料來源是 YouTube 公開的 Atom feed，Rust 端負責抓取、解析、合併與過濾，
Flutter 端負責路由、狀態與 UI。點影片會以外部 App（YouTube / 瀏覽器）開啟，
App 內不播放影片。

技術組合：

- **flutter_riverpod**：狀態與非同步（對應原本 GetX 的 controller 角色）
- **go_router**：宣告式路由
- **flutter_rust_bridge**：Dart ↔ Rust 綁定（產生的綁定在 `lib/src/rust/`，勿手改）
- **Rust**：feed 抓取（ureq）、Atom XML 解析（quick-xml）、去重 / 排序 / 關鍵字過濾
- 目標平台：Android、Windows

## 功能

- 預設訂閱頻道：PanSci 泛科學、Microsoft（官方）
- 可自行新增最多 **5 個**頻道（加上預設共 7 個），清單存在本機
  （shared_preferences，含頻道名稱）
- 新增訂閱時可輸入**頻道名稱**（例如「泛科學」）或 **@handle**，
  App 會到 YouTube 搜尋並列出候選頻道（頭像 / 名稱 / handle / 訂閱數），
  點選即加入該頻道的 Atom feed；也可直接貼 channel ID 或頻道網址
- 合併所有頻道最新影片，依發布時間由新到舊排序，關鍵字搜尋
  （標題 / 頻道 / 簡介，不分大小寫）
- 「只看長片」開關：排除 Shorts（UULF 播放清單，見下方說明）
- 下拉重新整理

## YouTube Atom feed 說明

每個頻道都有一個公開 feed，不需要 API key：

```text
https://www.youtube.com/feeds/videos.xml?channel_id=UC...
https://www.youtube.com/feeds/videos.xml?playlist_id=PL...
```

限制與特性：

- 頻道 feed 只回傳**最新 15 支**影片；播放清單 feed 回傳清單順序**前 15 支**。
  這是 feed 本身的限制，無法用參數調整，也沒有分頁。
- feed 包含標題、影片 ID、頻道名稱/ID、發布時間、縮圖、簡介，
  以及觀看數（`media:statistics`）與評分人數（`media:starRating count`，
  近似按讚數）——有才顯示。
- **只看長片（UULF 技巧）**：把 channel ID 的 `UC` 前綴換成 `UULF`
  當作 playlist ID，即可取得該頻道「長片上傳」播放清單的 feed，
  排除 Shorts。例如 `UCuHHKbwC0TWjeqxbqdO-N_g` →
  `playlist_id=UULFuHHKbwC0TWjeqxbqdO-N_g`。
  這是社群發現的非官方用法，YouTube 未來可能調整。

### 如何取得 Channel ID

Channel ID 是 `UC` 開頭、共 24 個字元的字串。

1. 在電腦瀏覽器開啟頻道頁，若網址是 `youtube.com/channel/UC...`，
   `UC...` 那串就是。
2. 若網址是 `@handle` 形式：到頻道「關於」頁使用分享連結查看，
   或檢視頁面原始碼搜尋 `channelId`。
3. 一般情況不需要自己找 ID：在新增頻道欄位輸入頻道名稱或 `@handle`，
   App 會搜尋並列出候選，點選即可加入。

### 頻道名稱搜尋說明

名稱 / `@handle` 搜尋不需要 Google API / API key，作法是抓取 YouTube
搜尋結果頁（頻道篩選）並解析頁面內嵌的 `ytInitialData` JSON 裡的
`channelRenderer`；`@handle` 則先抓頻道頁解析 channel ID，失敗再退回搜尋。
這是非官方的頁面結構，YouTube 改版時搜尋可能失效——屆時仍可手動貼
channel ID 或頻道網址新增，已訂閱頻道的影片列表不受影響。

## 專案結構

```text
lib/
├── main.dart                    # RustLib.init() + ProviderScope
├── app.dart                     # MaterialApp.router
├── config/
│   └── subscriptions_config.dart # 預設頻道、新增上限、channel ID 擷取
├── route/
│   └── app_router.dart          # go_router：/ 清單、/channels 頻道設定
├── controller/                  # Riverpod AsyncNotifier
│   ├── subscriptions_controller.dart
│   └── video_list_controller.dart
├── service/
│   └── youtube_service.dart     # 包裝產生的 Rust API、錯誤轉換
├── src/rust/                    # flutter_rust_bridge 產生，勿手改
└── view/                        # 純 UI（ref.watch / ref.read）
    ├── video_list_page.dart
    └── channels_page.dart
rust/
├── src/api/youtube.rs           # feed 抓取 / 解析 / 合併過濾（含單元測試）
└── tests/fixtures/sample_feed.xml
rust_builder/                    # cargokit：Gradle/CMake 建置 Rust crate
```

## 本機開發（Windows）

前置：Flutter stable（本專案以 3.50.3 / Dart 3.14.3 產生）、Rust stable、
Android Studio 或 Android SDK + NDK（Android）、Visual Studio（Windows 桌面）。

```powershell
flutter pub get

# 修改 rust/src/api/ 後重新產生 Dart 綁定
# （codegen 版本需與 pubspec / Cargo.toml 的 flutter_rust_bridge 2.13.0 一致）
cargo install flutter_rust_bridge_codegen --version 2.13.0
flutter_rust_bridge_codegen generate

flutter analyze
flutter test
cd rust; cargo test; cd ..

flutter run -d windows   # 或接上 Android 手機後 flutter run
```

注意：`android/app/build.gradle.kts` 的 `applicationId` 目前是範本預設
`com.example.flutter_rust_demo`，正式發布前請改成自己的 ID。

## 用 Docker 建 APK

不需要在本機裝 Flutter / Android SDK / Rust，只要有 Docker Desktop：

```powershell
docker compose run --rm build-apk
```

- 完成後 APK 在專案的 **`dist/app-release.apk`**。
- 想建 debug 版：`$env:BUILD_MODE="debug"; docker compose run --rm build-apk`
  （產出 `dist/app-debug.apk`；也支援 `profile`）。
- 第一次執行會下載並建置映像（Flutter、Android SDK/NDK、Rust 工具鏈、Gradle 9.5.0），
  合計數 GB，請預留時間與磁碟空間；之後 pub / Gradle / Cargo 快取
  存在 named volumes，第二次起會快很多。
- 映像版本已釘選：Flutter 3.50.3、JDK 21、Android platform 36、
  build-tools 36.0.0、NDK 28.2.13676358、Gradle 9.5.0、Rust 1.100.1
  （含 aarch64 / armv7 / x86_64 Android targets）。
- 若舊版映像曾建立 `root` 擁有的 named volumes（例如 `.gradle` 權限錯誤），
  請執行一次 `docker compose down -v` 重建快取 volumes，再執行 `docker compose run --rm build-apk`。

### 簽章注意

Flutter 範本的 release build 預設使用 **debug 簽章**，產出的 APK
可以側載安裝測試，但**不能上架 Google Play**，也不適合正式散布。
正式發布前請建立自己的 keystore，並依 Flutter 官方文件設定
`android/key.properties` 與 `signingConfigs`（keystore 與密碼不要進版控，
`.gitignore` 已排除 `*.jks` / `key.properties`）。

## 測試

```powershell
cd rust; cargo test; cd ..   # Atom 解析 / 去重排序過濾 / 頻道搜尋解析（離線 fixture）
flutter test                 # channel ID 擷取與預設頻道設定
flutter analyze
```

`integration_test/youtube_test.dart` 需在實機或桌面執行，
驗證 Rust bridge 可呼叫（不打網路）：
`flutter test integration_test -d windows`（或 Android 裝置）。

## License

MIT，見 [LICENSE](LICENSE)。
