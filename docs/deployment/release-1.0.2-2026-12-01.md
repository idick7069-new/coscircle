# CosCircle 1.0.2（12）發布紀錄

日期：2026-12-01。正式 API／DB 使用 GCP cos-circle，不切換測試環境。

## 內容

- 小圈圈新 HTTPS 邀請支援 Android App Links／iOS Universal Links，未登入保留邀請，網頁提供備援入口。
- 小圈圈邀請頁「一起加入小圈圈」置中；完整邀請網址旁加入複製按鈕，列表與 QRCode 對話框同步。
- 修正窄螢幕活動詳細資料置中：資訊容器與窄版欄位撐滿寬度，標籤與內容靠左。
- 納入已部署的展場座標查詢與超過 1 公里位置分享確認。
- iOS 建置／驗證工具改從 pubspec.yaml 取得行銷版本與預設 build，避免後續版本仍寫死 1.0.1。
- Android AAB 驗證工具分離 stderr，避免 Java 提示混入 XML 造成解析失敗。

## 驗證

- Flutter：42 項活動詳細、社群及邀請回歸全部通過；flutter analyze 無問題。
- Android：正式 upload key 相符、非 debuggable、bundletool validate 通過；所有 64 位元 ELF 載入區段至少 16KB 對齊。minSdk 24、targetSdk 36。
- iOS：codesign 嚴格驗證、production APNs、Apple 登入、associated domains、備援 URL scheme，以及不含伺服器私鑰檢查通過。最低 iOS 15.0。
- 沿用已儲存的 iPhone 6 張與 iPad 6 張原生截圖，並保留審查帳號、聯絡資訊、隱私申報與手動發佈設定。

## 正式 GCP

Web release：`/var/www/coscircle/releases/user-web-jpFZFRp3`；前版 `official-EbDCeaIj` 保留。

Web 主程式 SHA-256：`9fd816557862430318576efe519112dffd4d90979527d3521d2bbb000367834e`。

API 保持既有 `invite-links-hMx7eEJJ`。部署工具確認健康檢查及 served main hash，沒有資料庫 migration。

## 建置產物

- AAB：`build/releases/android/CosCircle-1.0.2-12.aab`，64,192,725 bytes，SHA-256 `b0bfe7856cdc00936ac8f7e18050069b8616f270bad863dc1fb998d69e7d6028`。
- IPA：`build/releases/ios/CosCircle-1.0.2-12.ipa`，SHA-256 `202da1b2e6ed27caa5da47d7797ed2cb7f1800d4bc572971bedbbe4af2449530`。

## 商店操作

- Apple：1.0.2（12）已完成處理、選入正式版本並於台北時間 2026-12-01 11:34 送出 App Store 正式審查；結果頁顯示「等待審查」。提交 ID：`82ed2e7e-05a1-4a61-83e8-ac4b41181975`，build ID：`47896423-a5ae-46df-9aa3-6b6100e25708`。維持手動發佈，核准後仍需發佈才會提供商店更新。
- Google Play：Alpha 版本 3，選用 12（1.0.2），推出比例 100% 測試人員，更新說明已儲存並上傳完成；已按「將變更送審」，發布總覽顯示「審查中的變更」；Google 快速檢查完成後接續審查，核准後提供測試人員更新。

本文件不保存登入密碼、私鑰或審查帳密。

審查結果頁：[App Store 正式審查](https://appstoreconnect.apple.com/apps/6838630547/distribution/reviewsubmissions/details/82ed2e7e-05a1-4a61-83e8-ac4b41181975)、[Google Play 發布總覽](https://play.google.com/console/u/2/developers/4838689704042403266/app/4974090838524988543/publishing)。
