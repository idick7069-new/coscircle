# CosCircle 1.0.7（17）發布紀錄

日期：2026-12-09，Asia/Taipei。所有正式流量使用 `https://coscircle.app/api`。

## 內容與驗證

- 包含多裝置登入、持續使用延長期限、即時位置分享、位置增量同步、到場提示與 Web 地圖。
- 背景分享預設關閉。使用者主動開啟並按分享後，先顯示獨立揭露視窗，再申請系統背景定位；拒絕或關閉視窗則使用前景分享。
- 揭露精確位置的收集與上傳、背景及鎖屏時機、選定對象、15／30／60 分鐘期限、隨時停止與僅保存最新位置。Android 使用持續定位通知。
- Flutter 完整測試 564 項通過、1 項既有略過；分析通過。新增同意／拒絕揭露視窗測試。
- AAB 的既有 upload 簽章、bundletool validate、非 debuggable、target SDK 36、64 位元 ELF 16KB 對齊皆通過。實際 manifest 包含背景定位、定位前景服務與通知權限；未含地圖測試入口。
- IPA 的 Apple Distribution、production APNs、Apple 登入、associated domains、正式 Firebase 與無伺服器私鑰檢查通過。背景 location mode、Always 與 When-in-use 說明已驗證，最低 iOS 15.0。
- 本輪尚未完成 Android／iOS 背景分享的全新裝置端端到端驗收，不應以套件檢查替代實測。

## 產物

| 產物 | SHA256 |
|---|---|
| `build/releases/android/CosCircle-1.0.7-17.aab` | `2562dfe58d6d979830a4b0079f485ceb46451e2258d47c364b54fd0684c9160e` |
| `build/releases/ios/CosCircle-1.0.7-17.ipa` | `bdf2daed8538268bb27a676ebe29918e08c35b30758c50e1679d0c872aa88ac8` |

建置、測試、上傳與驗證紀錄在 Git 忽略的 `build/qa/release-1.0.7/`。憑證及密碼不納入 Git。

## 正式政策與審查帳號

- 官網已發布至 `/var/www/coscircle/releases/official-uhST2hEP`，保留前版供回復。外部 HTTPS 已確認 `/privacy.html` 提供背景分享與多裝置登入說明。
- 本次沒有重啟 API 或變更 DB schema。Web App 主程式沿用原有發布。
- 兩商店既有主審查帳號均已透過正式 API 驗證可登入、看見已加入的隔離活動。Google 活動 631：11/19–12/18；Apple 活動 641：11/25–12/24。驗證只登出本次建立的 session，不改原有密碼。

## 商店進度（尚未全部完成）

- Google Play：AAB 17 已完成上傳，內部測試 track `4700802202821027903` 的 release `4` 已填版本資訊，確認畫面顯示「已可發布」。已按發布確認，但最後結果尚未重新驗證；恢復瀏覽器後先確認狀態，勿重複上傳。
- Google 精確位置申報：已勾選單次分享、標記位置及即時追蹤，填入精確定位理由並儲存；仍需將變更送交審查。背景定位及前景服務表單需於新套件處理後再次確認，並補真正操作影片，不能用示意影片冒充。
- Google 封閉 Alpha：尚未升級至 17，需沿用原有測試名單與地區。
- Apple：IPA 上傳於 22:09 成功，已建立正式版本 1.0.7；更新說明、背景分享商店介紹及英文審查步驟皆已儲存。帳密沿用原有設定。尚需確認建置處理完成、選入 17、確認截圖保留及送出正式審查。
- 瀏覽器控制中斷後回報 `Debugger unattached`，已交還頁面供恢復。不要將目前進度描述為雙平台完成送審。

## 待補的背景定位審查材料

參照 [Google 背景定位申報](https://support.google.com/googleplay/android-developer/answer/9799150?hl=en) 與 [Apple 審查指引 2.5.4](https://developer.apple.com/app-store/review/guidelines/)：

1. 錄製真實 App：現場頁前景授權、開啟背景分享選項、獨立揭露與肯定同意、系統背景授權、分享成功、背景／鎖屏更新、返回停止。只用隔離審查帳號及模擬位置，影片不得包含密碼或真實使用者位置。
2. 提供可存取影片連結，補上 background location 與 location foreground service 的核心用途、為何切換 App 仍需持續，以及使用者如何停止。
3. Google 資料安全與 Apple 隱私標籤核對精確位置、連結使用者、App 功能用途及無廣告追蹤；資料種類未改變不代表可略過核對。
4. 正式送審前再次確認測試活動仍在有效日期，或只延長隔離審查 namespace，不暴露給一般使用者。
