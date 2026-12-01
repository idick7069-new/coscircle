# 小圈圈邀請開啟 App

日期：2026-12-01。

## 連結契約

- 新分享／QRCode 使用 `https://coscircle.app/join/<inviteCode>`。後端讀取既有圈圈時也回傳新網址，無須修改邀請碼或成員資料。
- Android HTTPS App Links 僅接收 `/join/`；iOS Universal Links 的 AASA 也僅開放此路徑。LINE callback、法律頁與官網不被攔截。
- Flutter 使用內建 deep link handler 與 GoRouter，未新增第二套接收器。未登入時沿用 `next`，完成登入／OOBE 後回到原邀請頁；加入仍需使用者按確認。
- 舊 `/app/#/join/<code>` 仍可在網頁加入，也支援 App 路由正規化；舊網址沒有列入 OS 的網域攔截範圍，不保證點舊網址直接啟動 App。
- 未安裝 App 時顯示邀請入口，提供網頁加入、App Store、Android 測試下載。下載安裝後須再點原邀請，未提供跨商店安裝保留邀請的 deferred deep linking。
- Android 入口按鈕使用指定套件的 HTTPS intent 並附網頁備援；iOS 手動入口使用 `coscircle:///join/<code>`，避免 Safari 同網域連結留在瀏覽器。內建瀏覽器可能需要「用系統瀏覽器開啟」。桌面可直接使用網頁。

## 網域與簽章

- `/.well-known/assetlinks.json`：Google Play Console 的應用程式簽署頁，複製「所有 SHA-256 憑證指紋」取得三組 Play 指紋，另加入本機正式 upload certificate 指紋供直接簽章 APK 使用；沒有加入 debug key。
- Play 公開指紋（包含現行與歷史金鑰）：
  - `C4:5A:49:2D:17:EA:20:2F:59:48:18:34:F0:FA:19:54:AB:27:AA:F2:5D:E7:DD:2C:9F:E7:3A:77:64:5F:9E:5A`
  - `87:B0:B5:2E:EF:33:BF:E5:70:D0:02:2E:2F:B4:2C:85:66:30:DF:33:70:01:5D:4B:33:A3:A0:09:F0:6B:B0:C3`
  - `37:77:11:25:CA:5B:34:09:B5:50:20:19:98:B2:EA:2B:D9:3D:CE:4F:E5:BC:5B:46:3E:F3:44:82:8F:03:F4:1A`
- `/.well-known/apple-app-site-association`：`UF6P9B6PBV.com.hikakineame.coscircle`，只允許 `/join/*`。
- Apple App ID 已啟用 Associated Domains，重新產生 `CosCircle App Store 2026` profile，UUID `89ca71ce-9180-43e3-956a-529d4a4993c2`；本機安全目錄保留前版 profile。
- 兩份公開 JSON 須 HTTP 200、`application/json`、無轉址。Nginx 對邀請頁停用 access log 並傳回 no-store / no-referrer；不提供圈圈成員資訊。

## 部署與復原

先執行正式官網發布工具，加入入口與驗證檔，再以 `install-invite-links-on-vm.sh` 發布 API 與 Nginx 路由。工具保留舊 API、Nginx 配置並在失敗時復原；不變更資料庫。

手機端必須安裝含此修改的新版；僅部署網站不會讓已上架的 1.0.1(10) 自動取得能力。本次未授權／執行商店上傳。App 更新後系統與 Apple CDN 可能需要時間刷新驗證。

## 驗證

- Flutter 29 項邀請／登入等待／OOBE 回歸全部通過，flutter analyze 無問題。包含 URL 正規化、外部來源／錯誤格式拒絕、QRCode 相容及登入返回邀請頁。
- 後端 264 項測試與入口腳本 3 項測試全部通過；包含邀請網址 origin／編碼，以及 Android intent／iOS 備援／錯誤連結。
- 正式 `/.well-known/assetlinks.json`、`/.well-known/apple-app-site-association` 均 HTTP 200、application/json、無轉址；`/join/CC-LINKTEST` HTTP 200、no-store／no-referrer，入口 JS 可正常讀取。
- 正式 API 專用備用審查帳號登入成功，取得 1 個測試圈圈，確認 inviteUrl 已使用新網址；未變更成員、活動或個人資料，結束後登出。
- Android 新 APK 與 Pixel 9a 現有 App 均為同一 upload key，保留資料覆蓋安裝成功。`pm get-app-links` 顯示 `coscircle.app: verified`。一般 HTTPS VIEW intent（未指定套件）冷啟動至 MainActivity，App 開啟中第二次邀請也交付同一 Activity。手機目前未登入，因此顯示登入畫面；未在手機執行加入操作。
- Android APK 版本 1.0.1(10) 為本機驗證用：`build/releases/android/CosCircle-1.0.1-10-invite-links.apk`，SHA-256 `53e8a09ec7b0b7d97e3e7047f3007a615928368c2fa45b64e2ce37ebc9936693`。後續 Play 上傳需重建並使用未用過的 versionCode。
- iOS 正式 IPA 1.0.1(11)：`build/releases/ios/CosCircle-1.0.1-11-invite-links.ipa`，SHA-256 `73286b319740daf97ee4d62a9b67c4c7fdbbb6f4e35c68188a724f2d8c5b5914`。實際 archive 通過 codesign 嚴格驗證、production APNs／Apple 登入／關聯網域 entitlement、coscircle URL scheme 及不含伺服器私鑰檢查；尚未經 iOS 實機或 TestFlight 驗證。
- 正式 API release：`invite-links-hMx7eEJJ`，回復備份：`/var/backups/coscircle/invite-links-xP22t1FN`。

- 官網最終 release：`official-EbDCeaIj`，保留前版 `official-36cbosRu`。Chrome 實際開啟邀請入口與「使用網頁版加入」，確認登入畫面正常顯示，網址保留 `#/login?next=/join/CC-LINKTEST`。
