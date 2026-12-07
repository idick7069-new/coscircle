# CosCircle 1.0.6（16）發布紀錄

日期：2026-12-06，Asia/Taipei。正式 API 為 `https://coscircle.app/api`，沒有切回測試環境。

## 更新內容

- 定位流程僅接受明確授權；取回座標及送出分享、更新前重新確認。權限不明、失效或定位服務關閉時停止。
- 進入現場頁先拒絕、分享時才授權後，恢復自己的本機定位；本機定位不會自行上傳。
- 活動資料最初載入時只顯示 loading，避免提前建立原生地圖後又移除重建；已有資料的刷新保留地圖。
- 手機版加入圖片縮圖與記憶體快取。全螢幕預覽及預定圖匯出保留原圖，重用快取前仍檢查當前可見權限，登出清除。
- 保留 Android 原有地圖合成預設。模擬器未重現 vivo 灰色底圖，更新說明不宣稱已修復該裝置的灰圖。

## 驗證

- Flutter 完整測試 536 項通過，1 項既有略過；程式碼分析通過。
- Android 15 真正 Maps SDK：未授予 FINE／COARSE 定位下，預設及相容合成模式皆通過初次進入、分頁切換、實際 Activity 背景及返回；SDK 圖像與實際畫面均有底圖，只建立一張地圖。
- Android AAB：既有 upload 簽章、bundletool、非 debuggable、target SDK 36、64 位元 ELF 16KB 對齊檢查通過。
- iOS：Apple Distribution、production APNs、Apple 登入、associated domains、正式 Firebase、無後端私鑰、無 Always 背景定位 API 檢查通過；部署下限 iOS 15.0。
- 兩平台的正式二進位均確認不含 `native-map-fixture` 或 `[map-probe]` 診斷 entry point。
- 本輪沒有宣稱完成 vivo 實機、Play 發送版本、iOS 原生授權或推播的全新端到端驗收。

## 產物

| 產物 | 大小 bytes | SHA256 |
|---|---:|---|
| `build/releases/android/CosCircle-1.0.6-16.aab` | 64,294,990 | `4e5b43da4dca5d4694983e8ac41842771157228ecbb198be514f7ce238a05fa7` |
| `build/releases/ios/CosCircle-1.0.6-16.ipa` | 35,713,039 | `0e64db48aee71865f85958559508cfc0a7ed0ba80e847e39246e02cb143f9d20` |

產物、建置、驗證與上傳紀錄位於 Git 忽略的 `build/qa/release-1.0.6/`。簽章與登入憑證不納入 Git。

## 正式 GCP

Web 已發布：`/var/www/coscircle/releases/user-web-xl9Oy3rd`。前版 `/var/www/coscircle/releases/media-KkqGVSJQ` 保留供回復。

API 沿用已部署縮圖與權限檢查的 `/opt/coscircle/api/releases/media-6sSWvYWe`，沒有重啟 API、修改 DB 或測試資料。公開檔案重新壓縮，main.dart.js SHA256 為 `037c55c5fc96ace84ea7dcf643ebc145b2013f9ad79646d45f6b3fa44fdb75d3`。

外部 `/app/version.json` 已回傳 1.0.6／16，主程式回傳 gzip 與 `Vary: Accept-Encoding`，`/api/health` 為 HTTP 200、DB 正常。首次預檢曾回傳一次 503，後續三次內部及一次外部檢查恢復正常，未為此重啟資料庫。

## 商店進度

2026-12-07（Asia/Taipei）已完成以下操作，沿用既有測試名單、發行範圍及審查資料：

- Google Play 內部測試：原本停留在 1.0.1（10），現已發布 1.0.6（16）。Console 顯示「提供給內部測試人員」，發布時間 12 月 7 日上午 9:37。軌道 `4700802202821027903`、release `3`。
- Google Play 封閉測試 Alpha：原本為 1.0.5（15），已將同一份 AAB 推送至 1.0.6（16）、設定 100% 推出並送交審查。發布總覽顯示「審查中的變更」，送出後仍在快速檢查階段；通過檢查後進入 Google 審查，核准後自動發布。軌道 `4700272541770339756`、release `7`。不是正式版生產軌道。
- App Store：沿用 12 月 6 日上傳的 IPA，已確認建置 16 處理完成，建立正式版本 1.0.6 並選入該建置。繁中更新說明已儲存，iPhone 與 iPad 各 6 張截圖仍保留；既有審查帳號及資料沿用。12 月 7 日上午 9:42 已提交正式審查，Console 顯示「等待審查」。提交 ID：`3c489181-2170-4480-9783-f120781f0d14`。通過後自動發布，立即向所有使用者提供更新，保留現有評分。

Google Alpha 與 App Store 尚未核准，不能視為已公開上架；內部測試版本則已發布，商店端可能需要時間傳播。
