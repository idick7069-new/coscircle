# CosCircle 1.0.3（13）發布紀錄

日期：2026-12-02。API／DB 沿用正式 GCP。

## 內容與驗證

- 集合點預設採用活動場館座標；缺少座標時提示手動選點。
- 檢查無效座標及集合時間，保留當日既有集合點原時間的編輯能力。
- 預設時間限制在台北當日，避免跨日建立後無法從當日清單找到。
- 已完成 Flutter 39 項、後端 325 項及正式 API 27 項驗證。
- API／Web 已先部署，詳見 [集合點修正部署紀錄](meetup-fixes-2026-12-02.md)。

## 商店狀態

- Google Play 正式版權限尚未開放：後台顯示 1 名測試人員，須至少 12 名持續參加封閉測試 14 天。新版先沿用 Alpha 封閉測試。
- Google Play Alpha 版本 4：1.0.3（13）已上傳並送審，發布總覽確認顯示「審查中的變更」。先前核准的 1.0.2（12）也已按發布，總覽上次發布日期更新為 12 月 2 日。
- Apple 1.0.3（13）已透過 Xcode 上傳成功，11:06（台北）顯示 Upload succeeded。正式版本已選入 build 13，確認沿用 iPhone 6 張及 iPad 6 張截圖、審查帳號及聯絡資料；於 11:15 送出 App Store 正式審查，結果頁顯示「等待審查」。沿用並確認核准後自動發佈、立即向所有使用者發佈更新的設定。
- Apple 提交 ID：`d6aa4f5c-824b-4339-afaa-a3b3b57ba645`；build ID：`ac9a7cdd-e4e0-45a2-ad23-8176155879e7`。
- [Apple 審查結果頁](https://appstoreconnect.apple.com/apps/6838630547/distribution/reviewsubmissions/details/d6aa4f5c-824b-4339-afaa-a3b3b57ba645)；[Google Play 發布總覽](https://play.google.com/console/u/2/developers/4838689704042403266/app/4974090838524988543/publishing)。
- 本文件不保存任何帳密或私鑰。

## 建置產物

- Android：`build/releases/android/CosCircle-1.0.3-13.aab`，64,203,633 bytes，SHA-256 `adbdf6a8f2694d9f2fd5fdd2c81afb5e1bd36ee107cc0c6b8a429bd4e5b7a8f2`。簽章與 upload 憑證相符，非 debuggable，bundletool 及 16KB ELF 對齊檢查通過。
- iOS：`build/releases/ios/CosCircle-1.0.3-13.ipa`，SHA-256 `b205229afa90c9890706342aaa006aa59eb98e1aedc57677e446464d0d168a68`。正式簽章、production APNs、Apple 登入及 associated domains 檢查通過，最低 iOS 15.0。
