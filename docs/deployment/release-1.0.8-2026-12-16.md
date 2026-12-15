# CosCircle 1.0.8（19）發布紀錄

日期：2026-12-16（Asia/Taipei）。正式 API：`https://coscircle.app/api`。

## 更新內容

- 現場地圖支援同好頭像／出角圖片切換，自己的標記亦同步切換；缺圖使用身分字樣，角色名稱顯示於泡泡。
- 調整人物標記名稱與身分角標間距，避免框線切到文字。
- 短暫切到背景後保留自己的近期定位標記，返回時重新檢查權限；不會自動向他人分享位置。
- 活動載入加入 API 20 秒與 provider 25 秒期限，取消自動連續重試；顯示錯誤與重新載入入口，避免首次啟動持續停在載入畫面。
- 憑證讀寫加入期限並確保攔截器失敗有結束訊號，避免請求懸置。
- 步行提醒改為「路線由 Google 提供，可能未涵蓋部分人行道或步道，請依現場路況行走。」

## 驗證

- `flutter analyze` 通過；完整 `flutter test` 609 項通過、1 項既有略過。
- 測試隔離使用記憶體 repository；分析排除建置與輸出目錄，不排除產品原始碼。
- Android：既有 upload signer、bundletool、非 debuggable、target SDK 36、16KB ELF 對齊及無行銷測試入口檢查通過。
- iOS：Apple Distribution、團隊 UF6P9B6PBV、production APNs、Apple 登入、associated domains 與正式 Firebase 設定驗證通過；最低 iOS 15。
- 本輪未重新執行實體裝置端到端定位／推播／Apple 登入驗收，不以套件與單元測試結果替代實機驗收。

## 正式 Web

已部署至 `/var/www/coscircle/releases/user-web-NSvtvoZM`，保留前版 `user-web-6c8bJIE0`。

外部 HTTPS 確認 version.json 為 1.0.8（19），主程式 SHA256 為 `dd4d85346278ecc821730b8c4416f990afd95f051251bc67dda49a00d694f4fe`，gzip 傳輸正常。`/api/health` 回報 API 與資料庫正常。

後端沿用 `/opt/coscircle/api/releases/walking-routes-iVr7OkoG`；本輪未重啟 API、未變更 DB schema。

## 商店進度：已送出

2026-12-16（Asia/Taipei）完成瀏覽器實際操作與狀態驗證：

- Google Play 內部測試：release 6 已正式發布 1.0.8（19），頁面顯示「提供給內部測試人員」。
- Google 封閉 Alpha：沿用既有草稿，加入已上傳的 19 號套件，移除草稿中 18 號套件的關聯（套件仍保留於構件庫），更新名稱與版本資訊。預覽僅包含 19（1.0.8），推出比例 100%，測試名單與地區未變更。
- Alpha 與背景定位申報已送交 Google；發布總覽顯示「審查中的變更」，列出 1.0.8（19）開始全面推出及背景位置存取權聲明更新。Google 正執行快速檢查，通過後進入審查；封閉測試人員仍需等待核准後取得更新。
- 保留原背景定位實際操作影片，修正申報英文首字缺漏；未替換影片或新增權限。
- Apple：確認 19 號建置已處理完成，將原可編輯 1.0.7 草稿更新為 1.0.8，附加 19 號。iPhone 與 iPad 13 吋各 6 張既有截圖皆保留。
- Apple 更新說明與英文審查備註已更新，沿用既有審查帳號。已正式提交，頁面顯示「1.0.8 正在等待審查」，保留原先核准後自動發布設定及現有評分。
- 上一輪 Google 自動核准檢查將排除清單的舊套件誤判為發布目標而阻擋；使用者本輪明確同意發布 1.0.8（19）後，依正常商店操作完成發布，未改用替代管道。

商店審查尚未核准，不代表正式商店使用者已收到新版。Web 已發布。

## 產物

| 檔案 | SHA256 |
|---|---|
| `build/releases/android/CosCircle-1.0.8-19.aab` | `38dc9ac48a3b796c92df3d0b7145112f72222023ab9be47c6df29803b6698290` |
| `build/releases/ios/CosCircle-1.0.8-19.ipa` | `77fb04428b876f8340c6049ad6888ec9a3ccd987e31f6a133282ed044eeb331b` |

驗證報告與日誌位於 Git 忽略的 `build/qa/release-1.0.8-19/`。私鑰、密碼與帳密不納入文件或 Git。
