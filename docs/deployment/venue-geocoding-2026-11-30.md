# 活動地址查座標與分享距離確認

## 行為

- 爬蟲完成來源匯入並提交交易後，執行獨立的展場地址補查；地址查詢失敗不更動來源成功狀態，不重新抓同人誌中心或消耗 ZenRows。
- 同時涵蓋既有已核准活動（包含舊活動），排除測試活動。測試場次沒有正式場地座標時走「無法確認距離」提醒。
- 優先使用完整門牌地址；只有場地名稱時移除分類、樓層及出口備註。查詢經 NFKC、空白與大小寫正規化後作為共用快取鍵；完全相同的查詢共用結果。查詢地址改變即換鍵，不再使用舊座標。
- Google Geocoding API 精度合格的結果才採用。經同日後續修正，部分匹配或多候選可在國家、城市、行政區、道路與門牌可唯一確認時採用；僅有大區域中心或仍有多個完整地址候選時拒絕。詳見[排查與修復紀錄](venue-geocoding-recovery-2026-11-30.md)。
- 查詢每日最多 100 次（台灣日期），相同 VM 的匯入與獨立補查以 MySQL advisory lock 避免併發重複。每日上限只涵蓋本服務。
- 成功座標保存 28 天，到期清除再補查；一般查詢錯誤隔 1 小時重試，查無結果或需人工確認者隔 7 天重試。每小時獨立執行，不觸發活動來源抓取。
- 新增 `GET /api/events/:eventId/venue-location`，須登入、活動須已核准，沿用正式／審查資料隔離。只讀有效快取，不在使用者請求中發出付費地址查詢。
- App 首次分享及手動更新位置都先取得 GPS，再讀取場地座標，計算直線距離。超過 1,000 公尺才詢問「您現在距離活動地點有點距離，是否要分享位置？」。
- 提供「取消」及「仍要分享」，關閉對話框視為取消；取消不呼叫位置寫入 API。缺少座標或讀取失敗改顯示無法確認距離提醒。確認期間切換活動不繼續分享舊場次。
- 分享設定底部面板使用完整可用高度並支援內容捲動，修正原有小螢幕分享按鈕不可見問題。
- 原有活動當天、參加當天預定、分享可見性、封鎖及到期限制維持由後端執行。本次距離確認為使用者端提醒，舊版 App 不會自動得到此提醒。
- 只把展場地址送給地址查詢服務，不把使用者 GPS 送去做地址查詢。

## 設定與維護

- 正式專案 `cos-circle`、VM `coscircle-free-vm`、zone `us-west1-b`。
- 專用 Geocoding 金鑰限制來源 IP `34.187.168.222`，且僅開放 Geocoding API。
- 設定檔 `/etc/coscircle/geocoding.json`：root:coscircle、0640；包含 `apiKey` 與 `dailyLimit`，不納入 Git。可用 `GEOCODING_CONFIG_FILE` 指定其他受限位置。
- migration：`backend/db/migrate_venue_geocoding.sql`，新增 `venue_geocodes` 與 `venue_geocode_usage`，不修改活動原始內容。
- 獨立工具：`backend/scripts/backfill-venue-locations.js --run`，僅在正式 VM 執行；需載入正式 DB 環境，不能直接以無環境的預設 DB 設定操作。
- 部署工具：`deploy/gcp/install-venue-geocoding-on-vm.sh`，檢查原始檔雜湊、備份 DB、套用 migration、補查、切換 API 並檢查健康；失敗保留備份與原版本。
- 手機端需重新建置並安裝新版；部署 Web App 只會更新 Web 版。

## 驗證

- 後端模組：正規化／地址變動、拒絕含糊結果、查詢錯誤脫敏、相同查詢只送一次、快取／退避／每日上限不查供應商、並發鎖、到期清除、有效快取讀取。
- Flutter：近距離不詢問、遠距離及缺座標詢問、取消／點外側不送出、同意才送出；原有現場頁與集合通知回歸測試。
- 部署與實際補查統計見下方部署紀錄。

參考：[Google Geocoding 快取政策](https://developers.google.com/maps/documentation/geocoding/policies)、[結果與 partial_match 定義](https://developers.google.com/maps/documentation/geocoding/guides-v3/requests-geocoding)。

## 正式部署紀錄（2026-11-30，台灣時間）

- 備份並套用 migration 後，第一輪查詢 61 組不同地址：16 組成功、45 組需確認或查無結果。
- 檢查部分匹配後，改善門牌／樓層／分類前綴處理，再補查 22 組變更後的查詢：5 組成功、17 組仍需確認；38 組直接使用既有快取與退避。
- 97 筆正式已核准活動皆已走過補查流程，其中 26 筆有有效座標，71 筆目前無法精確確認。這些活動分享時會顯示無法確認距離提醒，不假裝已有座標。
- 第二輪後重複執行補查：付費供應商請求 0 次，`source_sync_runs` 數量不變。上述兩輪之間另有 1 次納入每日上限的定點診斷請求。
- 正式 API：`/opt/coscircle/api/releases/venue-geocoding-c6WY5Cly`；備份：`/var/backups/coscircle/venue-geocoding-6YoLa4K1`，前一輪備份亦保留。
- 正式 HTTP 驗證：隔離 QA 身分讀取全部已核准活動的場地座標，與有效快取逐筆比對一致；匿名 401、不存在的活動 404。QA 身分於驗證後刪除，未發布任何 GPS 分享。
- 最終後端 277 項測試、Flutter 21 項測試通過，修改檔案的 Flutter analyze 無問題，正式 Web release 建置成功。
- 正式 Web：`/var/www/coscircle/releases/user-web-v1BF0a75`；前版保留，官網與管理後台檔案沿用原部署，不覆蓋本機其他未提交修改。
- Web 主程式 SHA-256：`92b1a7a34e8e0f9f5c31c2441f7401c04a57a3ece5a34f9720ecd2a919d560c0`。

## 同日後續修復

原 71 筆未確認活動已全部修復，目前 97／97 筆已核准活動有有效座標。已補官方場館別名／地址、完整地址與行政區比對、唯一候選判斷及失敗原因碼。最新部署與逐筆結果見[排查與修復紀錄](venue-geocoding-recovery-2026-11-30.md)。
