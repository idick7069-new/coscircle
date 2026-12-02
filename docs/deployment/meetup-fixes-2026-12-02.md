# 集合點座標與當日時間修正

日期：2026-12-02。修正問題見 [現場驗證報告](../product/onsite-verification-2026-12-02.md)。

## 行為

1. 建立及更新集合點都檢查座標型別、有限值及經緯度範圍；無效輸入回傳 400，不寫入資料或通知小圈圈。
2. 集合時間須為帶時區的有效 ISO 時間；拒絕不存在的日期，格式錯誤回傳 400 `invalid_meetup_time`，不再是 500。
3. 新集合點預設使用活動場館座標；若已有使用者手動選取的地圖草稿，或正在編輯既有集合點，保留所選位置。沒有場館座標時要求手動長按選點，不使用固定台北座標。切換活動或關閉頁面後不套用先前的查詢結果。
4. 集合時間以台北當天為界。預設現在加 30 分鐘，超過當天可選範圍時改為 23:59；23:59 起不再建立新的分鐘精度時間。時間選擇與送出前再次檢查，開啟表單後跨午夜也拒絕送出昨天／明天的集合點。後端同步拒絕非今日或新設的過去時間。
5. 既有集合時間今天已過，僅改位置／描述而時間不變時仍可編輯；改成另一個過去時間則拒絕。原有圈友及建立者權限保留。
6. GPS 或時間選擇非同步完成時，先確認面板仍存在，避免已關閉後更新畫面。

## 驗證

- 後端 325 項測試全數通過，包含 59 項集合點輸入與實際 handler 測試；集合通知測試更新為注入真實驗證及固定時鐘。
- Flutter 39 項相關測試通過；包含非台北場館、無座標不代入、手動選點優先、午夜及跨日、過去時間編輯、錯誤提示。flutter analyze 無問題。
- 正式既有資料沒有超出座標範圍的集合點，無需修改現存資料。
- 隔離 API 驗證使用既有測試活動與本輪臨時測試帳號、圈圈及模擬地標。未使用或取代管理員／審查帳號 session，沒有真實推播對象；完成後清除臨時資料。

## 部署

- 工具：`deploy/gcp/install-meetup-validation-on-vm.sh`。
- API release：`/opt/coscircle/api/releases/meetup-validation-qno8NCCA`。
- 前版 API：`/opt/coscircle/api/releases/invite-links-hMx7eEJJ`。
- 回復備份：`/var/backups/coscircle/meetup-validation-dWcxsuoL`。
- 無資料庫 schema/migration 變更；更新 server 與新驗證模組，保留既有環境、依賴及上傳目錄。
- Web 主程式 SHA-256：`7039e082c0cbe44ea30b9f442dabe85b3c24a66b0563e3bdb05f9f02ae4dbd5f`。

部署後正式 API 驗證 27 項全部通過，涵蓋位置分享、可見權限、封鎖、到期、集合點建立／編輯／取消及座標與時間錯誤處理。臨時測試帳號已清除，沒有改動既有使用者登入狀態，也沒有發送真實推播。

正式 Web release：`/var/www/coscircle/releases/user-web-cG4qXEFE`。公開網址 `/app/main.dart.js` 的 SHA-256 與本次建置一致，`/api/health` 回傳正常。驗證結果存於本機 `build/onsite-qa-20261202/fixed-production-report.json`。

## 手機版本

本次修正先部署正式 GCP API 與 Web，後端驗證立即生效。場館預設、時間選擇及新錯誤文案已納入後續建置的 1.0.3（13），並送出 Apple 正式審查與 Google Play 封閉測試審查；手機須安裝新版才會套用這些介面變更。詳見 [1.0.3 發布紀錄](release-1.0.3-2026-12-02.md)。
