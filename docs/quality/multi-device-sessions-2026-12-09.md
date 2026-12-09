# 多裝置登入與使用中續期

日期：2026-12-09（Asia/Taipei）。正式服務僅使用 GCP。後端與 MySQL 結構已備份後部署；除了隔離 SQLite／HTTP 測試，也已在正式 GCP 以專用測試資料驗證。保留既有使用者資料及有效登入，沒有取得或輸出真實使用者的登入明碼憑證。

## 行為

Email、LINE、Apple 登入均各自建立新的裝置工作階段。不同手機與 Web 可同時登入，不再以新登入覆蓋舊憑證。裝置在使用有效的登入狀態呼叫 API 時，期限向後延長約 30 天；一般工作階段每小時最多更新一次 DB，因此實際閒置期限約為最後使用後 29 天 23 小時至 30 天；剩餘期限不到一小時的有效工作階段會在使用時立即續期，避免剛遷移且快到期的舊登入被節流擋住。只有未過期、未撤銷且帳號仍有效的工作階段可以續期。

原生 App 的安全儲存憑證不變，不輪換 token；Web 會一併刷新 Secure、HttpOnly、SameSite=Strict Cookie 的 Max-Age。圖片網址下載不續期，必須有正常的已驗證 API 使用。App 已開啟的主動背景位置分享所送出的有效 API 請求亦算使用。

一般登出只撤銷該工作階段及其綁定的推播登記。重設密碼、停權會撤銷帳號全部工作階段；刪除帳號會連同工作階段移除。持續使用不代表繞過上述撤銷，也不會重新啟用已到期的 token。清除裝置登入資料仍需重新登入，已在舊系統過期或遭其他裝置登入取代的憑證無法救回。

## 資料結構與遷移

新增 `user_sessions`：登入憑證雜湊、隨機公開 session ID、user ID、帳號撤銷世代、建立／上次續期／到期時間與撤銷時間。沒有儲存明碼憑證、硬體裝置 ID、位置或 IP。`device_push_tokens` 新增 nullable `session_id` 綁定實際登入工作階段。

`users.session_token` 保留作為帳號層的撤銷世代，不能再當作目前裝置憑證來驗證。新登入不改變此值；密碼重設及停權仍清除此欄，使所有舊世代同時失效。之後的新登入使用全新的世代，不會復活舊工作階段。

API 啟動時會建立新表、補齊推播欄位，並將尚未過期的既有雜湊匯入新表，維持原到期時間與既有 App token。再次執行只會 INSERT IGNORE，不覆寫續期或撤銷狀態。撤銷列保留至到期作為 tombstone，避免重新啟動又把舊登入匯回；舊的 users.session_expires_at 不再因續期延長，逾期清理後也不會再次匯入。

結構見 `backend/db/migrate_user_sessions.sql` 及 `backend/db/schema.sql`；啟動遷移實作在 `user-sessions.js`。部署應先做完整 DB 備份，停止舊 API 後再啟動新版，避免舊程式在匯入完成後又建立單憑證登入。若必須退回單憑證舊版，新增的裝置工作階段無法由舊版驗證，可能需要重新登入；不可為了退版直接還原並覆蓋發布後的使用者資料。

## 安全與相容

- Cookie 登入檢查、法律同意、管理員／檢舉操作、Apple 綁定及帳號刪除均改為驗證實際裝置的有效工作階段。
- 敏感交易、登出與續期採帳號列 → 工作階段列的鎖定順序；敏感操作使用 locking read，避免 transaction snapshot 誤接受已撤銷的登入。
- Email 密碼登入在鎖定帳號後重檢已驗證的密碼雜湊，避免密碼重設期間，用舊密碼的延遲驗證建立新登入。
- 簽名圖片網址帶公開 session ID，HMAC 仍使用私有憑證雜湊；下載時查核該裝置 session 與既有可見權限。舊版短期網址無 sid 時僅接受遷入的原工作階段，不擴大權限。
- 社群、集合及認親推播均查核接收 token 所綁的 session；另一台仍登入不會讓已登出的手機繼續接收社群通知。
- 原有 API 請求與回應格式保持相容，已上架版可直接使用後端的多裝置及續期機制。前端另修正第三方重新驗證的 401 不誤清除 App 登入，這項客戶端修正需發布新版 App／Web。
- App 與官網隱私說明已同步更新原始碼；基本法律接受版本不變。

## 驗證

後端完整回歸 356 項於本機及正式主機測試套件通過，涵蓋刪除帳號、敏感操作、圖片與推播。新增多裝置專項涵蓋舊憑證遷移、兩裝置共存、單裝置登出、推播撤銷、續期節流、閒置過期、重設密碼、停權、圖片 session 隔離與 Web Cookie 續期、發布前恢復舊 API 後再次遷移時重新綁定換世代的推播，以及剛遷移、不到一小時就會到期的舊登入立即續期。

Flutter 完整測試 554 項通過、1 項既有測試略過；涵蓋有效登入失效時清除憑證、第三方重新驗證失敗及未分類的啟動 401 保留憑證、舊請求不得清除新登入。測試替身的 401 回應已改成實際 API 的 authentication_required JSON 格式。靜態分析 lib、test 與現場整合測試入口無問題；Node server 與新增工作階段模組語法檢查、git diff --check 亦通過。

已完成正式 MySQL 遷移、GCP 部署及隔離測試帳號的 HTTP／Cookie 驗證，不使用真實使用者帳密。既有部署工具中，直接寫入 users.session_token 的歷史 QA 腳本不能代表新版登入；新驗證使用 HTTP 登入或 issueUserSession，並在測試完成後刪除隔離資料。

## 未更新 App 的相容性檢查（2026-12-09）

對照已上架 1.0.6 的來源版本 a80dedc：App 仍以原始 token 傳送 Authorization: Bearer，不需要 session ID 或續期 API；新版後端沿用登入回應 token／user／isNewUser 格式及既有 API 路徑。舊版 logout 的 pushToken 參數仍可傳送，由後端自行辨識並撤銷當前工作階段。推播登記的 session_id 也由後端填入，不要求舊版新增欄位。

舊版 SecureMediaImage 保留所有既有網址 query 參數，僅另加縮圖 w，因此不會移除新版圖片網址的 sid；舊版已取得、尚未到期且沒有 sid 的圖片網址亦保留驗證路徑。可見權限仍會逐次檢查。

部署前正式 GCP 唯讀檢查：API 指向 media-6sSWvYWe；users 為 InnoDB、主鍵 bigint unsigned。54 個 active 帳號中，49 組舊登入仍有效，0 組有 token 卻沒有到期時間，0 組非預期 digest 格式；現有推播登記 25 筆。當時 user_sessions 尚未建立。這些數字為部署前快照。

新增測試以已上架版相同的 64 字元十六進位 token 與 Bearer 格式通過正式 securityBoundary，確認遷移保留原 token、原推播登記可綁定、其他裝置登入不覆蓋、續期後跨越原到期時間仍有效，以及到期／缺少期限的舊登入不會被復活。這仍是隔離資料測試，不能替代正式 MySQL 遷移後的驗收。

部署需先備份並暫停舊 API 寫入，再啟動新版完成遷移，驗證有效舊登入匯入數量及 API 健康。不要讓新舊登入後端同時服務，也不要執行會重寫 session_token 的歷史安全遷移或以該欄直接注入 QA token 的工具。部署切換可能有短暫重啟時間；已過期、已登出或被先前單裝置登入覆蓋的憑證不會救回。舊版仍保有「其他 API 回傳 401 即清除登入」的行為，第三方重新驗證失敗不誤登出的客戶端修正須待更新 App 才生效，不能宣稱只更新後端即可消除所有意外登出。

## 正式部署與驗收結果

- 正式專案 cos-circle，VM coscircle-free-vm，us-west1-b。
- 最終 API：`/opt/coscircle/api/releases/sessions-renewal-oNTvIlor`；前一個同模型版本 sessions-X99lZbAh 留作回復用途。
- 單裝置舊版切換前備份：`/var/backups/coscircle/sessions-KDRPAT3v`，含 before.sql.gz、停止舊 API 後的 cutover.sql.gz、api.env 與舊登入／推播快照。均限 root 讀取，gzip 完整性檢查通過。
- 續期邊界修正前追加備份：`/var/backups/coscircle/sessions-MdnD0N4z`，含完整 DB 備份、設定、356 項測試結果及最終正式驗收報告。
- 原有有效登入 **49／49** 組保留；原有推播登記 **25／25** 筆保留。比對排除本輪刻意登出及刪除的隔離 QA 登記，不把預期的測試清理當成使用者資料遺失。
- 在停止單裝置舊 API 後，以其原先發出的 raw bearer 與無 sid 圖片網址驗證新版候選服務成功；正式 API 再驗證登入回應格式、兩裝置並存、單裝置登出、法律同意、Web HttpOnly Cookie 與續期、原圖、縮圖、ETag 304、推播開關與工作階段隔離。MySQL 實際執行不到十分鐘即將到期、last_seen 剛更新的工作階段續期案例成功。
- Firebase 以 dry-run 驗證 Android、iOS 各一筆，2／2 接受，沒有試送錯誤。這項檢查不等於 iOS 實機收件，本輪沒有 iOS 實機測試。
- 已連線 Android 實體手機保留 **1.0.5（15）**，未重裝、未清除資料；使用者本人完成登入。個人頁頭像顯示正常，關閉重開後仍有已登入導覽。將 App 切至背景後，以正式 createSocialPush／sendSocialPush 程式限定該已核對的單一手機發送測試：FCM successCount=1、failureCount=0，Android 系統新增 1 筆 CosCircle 通知。未通知其他裝置或一般使用者。
- `https://coscircle.app/api/health` 外部 HTTPS 檢查回應 ok=true、database=ok。官網 privacy.html 僅發布多裝置與閒置期限的說明修正，原始 HTML 另有備份；沒有把尚未上架的背景定位或 App／Web 新介面一起發布。
- 隔離帳號、測試圖片、衍生縮圖及 QA 明碼憑證已刪除；本機暫存 QA 帳密亦已移除。正常使用者的手機登入保持不變。前幾次檢查未完成所產生的暫存 API 複本已清除，備份與驗證報告保留。

部署與驗證工具：`deploy/gcp/install-user-sessions-on-vm.sh`、`deploy/gcp/verify-user-sessions-on-vm.mjs`。上傳物只含程式、測試與靜態測試素材，不包含正式 .env、簽章私鑰或 API key。首次切換前需停舊 API，之後只在相同多裝置資料模型間切換；不可在已對外建立新工作階段後自動退回單憑證舊 API，或直接還原 DB 覆蓋發布後資料。
