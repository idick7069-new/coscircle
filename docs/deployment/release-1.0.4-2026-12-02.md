# CosCircle 1.0.4（14）發布與升級驗證

日期：2026-12-02；最終更新：2026-12-03。所有正式後端／API／DB 使用 GCP；原生與 Web 的 API 為 `https://coscircle.app/api`，分享網址為 `https://coscircle.app/app`。

## 更新內容

- 新增戳友邀請、同意邀請、貼文按讚、留言與回覆的社群推播，設定與現場認親／集合通知分開控制。新增社群類別預設關閉；忽略邀請不通知。
- 預定分享圖支援文字透明背景、獨立拖曳備註、手動補照片與匯出；排除已結束活動。
- 修正空預定導向行事曆、動態按讚捲動位置、活動列表重複顯示。
- 名片分享支援連結及 QRCode PNG、Facebook 連結；主要內容照片可全螢幕預覽；修正掃描畫面遮罩。
- API 與名片分享預設使用正式網域。

## 測試與正式產物

- 完整 Flutter：514 項通過、1 項原有跳過；後端：330 項通過；`flutter analyze` 無問題。
- 完整測試發現舊設定測試假設只有一個通知開關；已改為依「現場認親／集合」定位，等待非同步狀態更新後再驗證。未刪除該斷言。
- Android AAB：`build/releases/android/CosCircle-1.0.4-14.aab`，64,246,053 bytes，SHA256 `a111279f16580867dea54a00e602450a9f03baa2d78e35955cfa7ad05e73116a`。既有 upload 憑證簽章、bundletool、非 debuggable 與 64 位元 ELF 16KB 對齊檢查通過。
- Pixel 9a（Android 16）從既有 1.0.3（13）原地更新至 1.0.4（14）；未清除資料。安裝包由上述正式 AAB 產生，arm64 的 libapp.so／libflutter.so 與 AAB 位元組相同；為沿用手機原簽章採本機 debug 憑證重簽，但執行的是非 debuggable 的 release 程式碼。這不是 Play App Signing 發送版本的實機驗收。
- Android release 程序啟動後無 FATAL EXCEPTION、Fatal signal、OutOfMemoryError、NoClassDefFoundError、MissingPluginException 或 Unhandled Exception 標記；2026-12-03 已完成頁面操作及背景／滑掉 App 推播實測，詳見下方結果。
- 實機目標由原 App 自己的 Firebase 設定取得，只暫存於本機受限檔及 GCP root-only `/run/coscircle-device-push-qa`。測試投遞在最後一層明確過濾為該 token；沒有讀取登入 session 或通知其他使用者。
- 新社群類別維持關閉時，正式服務執行隔離按讚操作，投遞清單為空，符合預期。

## 發布狀態（2026-12-03）

- GCP API：`/opt/coscircle/api/releases/social-push-ILcZyPiq`；Web：`/var/www/coscircle/releases/user-web-Pu2ukJwU`。公開 Web 版本為 1.0.4／14，API 健康正常。
- Apple：正式 IPA 於 2026-12-03 09:40 台北時間上傳成功。建置 UUID `9afd8b4c-63a0-42fd-9bb5-2deb3834c5ca`。1.0.4（14）已送出正式 App Store 審查，頁面確認「正在等待審查」，核准後自動向所有使用者發布。iPhone 與 iPad 各六張既有截圖已保留。此狀態不代表已核准或已上架。
- Google Play：正式 AAB 14 已上傳至 Alpha release 5 並送審，發布總覽確認「審查中的變更」，包含快速檢查；舊建置 13 不含於此新版。此次操作未發布另一筆舊版 13 的待發布變更。控管型發布未開啟，新版通過審查後按既有流程發布。
- Google 正式版存取仍未開放：資訊主頁顯示六名測試人員，要求至少十二名連續參與十四天。此次提交為封閉測試更新，不能稱為 Google 正式上架。

以上驗證無法保證所有廠牌、系統與情境完全不會閃退；未實測真實 iOS App Store 覆蓋安裝或 APNs 收件，不標為通過。

## iOS 模擬器資料驗證補充

單一 arm64 simulator 建置通過，已將舊 1.0.1（10）替換為 1.0.4（14），新版可啟動並顯示登入頁（舊版原本也是登出狀態）。模擬器每次安裝會更換資料容器 UUID，因此不以路徑相等作為資料保留判斷。另以覆蓋安裝前後的 Documents 測試標記與既有偏好 plist 的 SHA256 實測，兩者內容完全保留；標記完成後刪除。此為模擬器覆蓋安裝驗證，不能代替真實 iOS 裝置從 App Store 更新的實測。

## 正式 iOS 產物

`build/releases/ios/CosCircle-1.0.4-14.ipa`，35,696,816 bytes，SHA256 `e02d46ab47616a8aca43c94e8a50cf89123211752cdb6fa47ac05c54464ecd51`。正式簽章、production APNs、Apple 登入、associated domains 與伺服器憑證未混入產物的檢查通過；application identifier、team identifier 與 Keychain access groups 和已上架 1.0.2（12）相同。

模擬器的無簽章測試包出現 Keychain -34018，不能標成登入驗證通過；目前改由 Xcode 自動產生模擬器簽章後重測。這項模擬器測試簽章的調整不改變正式 archive／IPA。

## iOS 啟動檢查結果

改由 Xcode 自動產生 simulator 簽章後，1.0.4（14）可正常啟動並顯示完整登入頁，不再出現無簽章包的 Keychain -34018 錯誤。正式 IPA 始終使用 Apple Distribution 簽章，未修改正式 entitlement 以繞過測試問題。證據：`build/qa/release-1.0.4/ios-xcode-signed-ready.png`。

## Android 實機推播與偏好驗證（2026-12-03）

Pixel 9a 維持 AAB 衍生的非 debuggable 1.0.4（14），未安裝診斷 debug 包、未清除資料。重新啟動保持原帳號登入，crash buffer 未發現 CosCircle 崩潰紀錄。

- 背景：戳友邀請、同意邀請、留言、回覆、按讚、集合、認親請求皆由 FCM 傳送成功，Android notification service 實際出現對應通知。
- 最近使用畫面滑掉：確認 CosCircle 可見 recent task 數為零後，再送戳友邀請、留言、按讚及認親回覆，均實際收到通知。此為滑掉工作卡片，不是系統設定中的「強制停止」。
- 社群開／現場關：留言送達；集合及認親回覆投遞為零。
- 社群關／現場開：留言及按讚投遞為零；集合及認親回覆送達。
- 兩者關：社群與現場均不傳送。測試後手機保留兩者開啟。
- 通知證據僅保存 CosCircle 的紀錄：`build/qa/release-1.0.4/android-background-notifications.json` 與 `android-dismissed-notifications.json`；未輸出原始推播 token、登入 session 或其他 App 通知。

所有實測通知均由正式業務服務產生，以額外的 sender 過濾限制至先前已確認的單一手機 token。測試用貼文、小圈圈、活動及角色均隔離；完成後已移除這一輪資料、VM QA 腳本與 root-only token 暫存。既有商店審查帳號與其示範資料保留。

## 補修正式 DB 的舊認親狀態欄位

實測認親回覆時發現 `event_recognition_requests.status` 仍為 `pending/come/busy`，與現行 API 使用的 `accepted/declined` 不符，會導致回覆寫入失敗。既有 `migrate_beta_roadmap.sql` 已有轉換，但正式資料庫遺漏這部分。

新增可單獨執行的 `backend/db/migrate_recognition_status.sql`，先擴充 ENUM、轉換舊值，再收斂為現行五種狀態，保留語義。執行前已在 VM root-only `/var/backups/coscircle/recognition-status-wZegz7Lo/event_recognition_requests.sql.gz` 備份並驗證 gzip。當時僅一筆 pending，遷移後仍一筆 pending，欄位確認為 `pending/accepted/declined/expired/cancelled`。遷移後認親回覆寫入及實機通知均成功，不涉及原生程式碼變更，既有 14 號產物不需重建。
