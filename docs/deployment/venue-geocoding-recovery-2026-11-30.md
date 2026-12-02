# 場地座標補查失敗排查與修正（2026-11-30）

## 已確認的原因

- 原 71 筆失敗活動集中在 42 組不同查詢，多數場次只有場館名稱，沒有門牌。
- 同一場地的分類、樓層、出口、子展區與別名造成不同查詢，例如花博公園爭艷館／花博爭艷館、臺大體育館樓層、台北地下街第一廣場／Y27。
- Geocoding 主要用於地址轉座標。舊程式將 `partial_match=true` 一律拒絕，即使回傳的國家、城市、道路及門牌都與原輸入吻合，也被歸為 `needs_review`。
- 舊資料只保存 `needs_review`，沒有區分部分匹配、多筆結果、過粗位置、無效座標或供應商錯誤，無法直接從歷史快取還原每一筆 Google 回應細節；本次沒有把推測寫成已確認原因。

## 修正

- 新增 `backend/src/venue-catalog.js`：以場館、政府或場館經營者公布的地址與名稱建立精確別名對照。每筆附來源，保留展館 1 館／2 館差異，不做模糊相似度猜測。
- 場館對照只用於查詢，不改動活動原始地址、來源或顯示名稱。活動提供不同的明確門牌時，以該門牌為準，不套用過時對照。
- 部分匹配僅在國家 TW、城市、道路、門牌完全相符，且為唯一與精度合格的結果時接受。錯號、不同城市／行政區、只到行政區、仍有多個完整匹配者一律拒絕。
- 修正 Google 回應混用「东区」與「東區」時的比對；若一個候選是完整門牌、另一個只是行政區中心，僅採用唯一完整地址候選。
- 同一場館共用查詢與快取，例如花博、臺大、龍山及大臺南會展中心可沿用已取得且有效的場館座標。
- 新增 `failure_reason` 與 `resolution_version` 欄位；舊失敗資料在新解析版本補查一次，後續失敗仍遵守退避。已成功且有效的快取不強制重查。
- `ensureVenueGeocodingSchema` 同時支援新資料庫及既有資料庫欄位升級；不在使用者查詢請求中執行 migration。
- 修正異常時 advisory lock 連線釋放，釋放失敗則銷毀連線，避免佔滿連線池。
- 本次手動恢復流程最多計入台灣當日 150 次請求；僅此次操作使用此界線，受限設定檔的自動每日上限維持 100。
- 新增不包含經緯度、Google 完整回應或憑證的逐活動診斷報表，保存原查詢、修正查詢、結果與具體原因。

## 場館資料來源

來源已記錄在場館對照表。部分例子：

- [臺北客家文化中心](https://ssl.thcp.org.tw/tours/culture-center)
- [高雄捷運美麗島站](https://www.krtc.com.tw/Guide/station_map?id=6d709285233f48249ff3668e5851e6a0)
- [台北地下街／臺北市市場處](https://www.tcma.gov.taipei/News_Content.aspx?n=0D4E37187A7154F0&s=3CDB32A9AC16BEEA&sms=42464882E656FEC0)
- [南港展覽館一館、二館](https://www.tainex.com.tw/about/operator)
- [台中世界貿易中心](https://www.wtctxg.org.tw/wtctxg/equipment/intro)
- [沃茲新創空間](https://space.wordslive.com.tw/)
- [高雄展覽館](https://www.kecc.com.tw/zh-tw/traffic)
- [Google Geocoding 結果與部分匹配說明](https://developers.google.com/maps/documentation/geocoding/guides-v3/requests-geocoding)

## 驗證

後端 281 項測試通過，涵蓋：

- 部分匹配在相同城市、道路、門牌與國家時可接受；錯號、錯城市、錯道路、缺少國家仍拒絕。
- 已知別名共用查詢、相鄰但不同場館名稱不誤配、明確衝突地址優先、一館二館不合併。
- 來源成功／失敗重試、交易與去重回歸。
- 部署會先備份活動與補查資料、記錄前後逐活動報表，確認活動內容及來源抓取紀錄不變，再驗證正式 HTTP。

正式部署結果見下方紀錄。

## 正式部署結果

- 原 71 筆未確認活動已全數修復，正式 97 筆已核准活動目前 97 筆都有有效座標，原成功的 26 筆沒有退步。
- 第一輪恢復：21 次新查詢、20 組成功，活動有效座標由 26 筆增至 96 筆。最後一筆為臺南文創園區 Google 回傳完整門牌與行政區中心兩個候選。
- 以 1 次有每日上限的診斷確認臺南候選結構，再以 1 次補查完成最後一筆；本輪共 23 次供應商請求，台灣當日累計 107 次，受限設定檔的自動每日上限仍為 100。
- 重新補查驗證：新增供應商請求 0 次，活動原始內容與 `source_sync_runs` 數量均不變，沒有使用 ZenRows。
- 正式逐筆 HTTP 比對 97 筆皆與有效快取一致；匿名 401、不存在活動 404，隔離 QA 身分已於驗證結束後刪除。公開 HTTPS API 健康檢查正常，Web／官網發布目錄未改動。
- 最終 API：`/opt/coscircle/api/releases/venue-quality-n8kW14Te`；備份與最終前後報表：`/var/backups/coscircle/venue-quality-kn8BkWif`；原 26／71 的初始報表位於前一輪備份 `/var/backups/coscircle/venue-quality-nIJWj7El`。
- [原 71 筆活動逐筆修復清單](venue-geocoding-recovery-events-2026-11-30.md)。
