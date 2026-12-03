# 官網 iOS 正式下載入口（2026-11-30）

- App Store 正式連結：https://apps.apple.com/tw/app/id6838630547
- 首頁主視覺與頁尾加入「App Store 正式下載」按鈕，並保留 Android 測試指南、Google Play 與 Web App 入口。
- 首頁上架狀態、介紹與分享摘要標示 iOS 已正式上架。
- Android 測試頁的側欄與常見問題改為引導 iPhone 使用者直接到 App Store 下載，不再建議等待 iOS 或只使用 Web App。
- 沿用既有像素風格與可換行按鈕版面；外部商店連結使用 `noopener noreferrer`。
- 驗證：官方網站打包檢查、JavaScript 語法、HTML 商店連結與文案檢查、差異空白檢查。
- 部署：使用 `deploy/gcp/deploy-official-site.sh`，正式專案 `cos-circle`、VM `coscircle-free-vm`（`us-west1-b`）。僅發布官網靜態檔。
- 已發布：`/var/www/coscircle/releases/official-PeQLqcfF`，前一版保留於 `user-web-v1BF0a75`。
- 正式 `/`、`/official/index.html` 與 `/android-testing.html` 均回應 HTTP 200，內容逐位元比對與本機發布檔案一致，各含兩個 App Store 入口。
- API 仍為 `venue-quality-n8kW14Te` 且服務 active；Web App 主程式 SHA-256 仍為 `92b1a7a34e8e0f9f5c31c2441f7401c04a57a3ece5a34f9720ecd2a919d560c0`。
