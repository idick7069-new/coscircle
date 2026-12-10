# 現場步行路線與方向

日期：2026-12-10（Asia/Taipei）。

## 使用方式

在現場地圖點選可查看的同好或小圈圈集合點，按「導航」。第一次使用先確認這次起點與目的地將交由 Google Maps 規劃，之後直接在 App 地圖顯示步行路線、距離與預估時間，可重新規劃或結束。這是路線預覽，不包含語音逐路口指引、自動偏航重算或室內樓層導航。距離與時間是這次查詢的結果，沒有隨每次定位重新計費。

三個主題沿用各自底圖、路線強調色與像素人物／旗標；方向使用無外框、淡色的平滑圓弧扇形，不旋轉人物頭像；左上羅盤依手機朝向與地圖旋轉顯示，不再於右下角或路線面板重複顯示方位文字。Google 地圖標示保留，路線面板可捲動，支援窄螢幕及放大文字。步行路線可能不完整，面板持續顯示人行道／步道注意事項及 Google 回傳警示。

導航不開啟位置分享；查詢只使用本機取得的近期定位，不建立個人行走軌跡。按「我要認親」仍先送出原本認親通知，路線規劃是後續獨立操作。離開現場頁、進入背景、切換活動／日期、登入狀態變更、目的地無法再查看或移動超過 10 公尺時清除舊路線；單次路線最多保留 15 分鐘。篩選不顯示目的地、取得最新可見資料失敗時，也不繼續顯示舊路線。指南針失準只隱藏扇形，不清除路線；位置與集合點定時更新的等待期間保留已有且仍授權的路線。分享、封鎖、小圈圈成員與到期規則維持原樣。

## 方向可靠度

- Android：目前另有靜止／直立握持的相容性修正，支援高可信度但數值誤差未知的裝置及磁力計／加速度計替代來源；仍隱藏明確失準資料。詳細驗證與安裝範圍見 [Android 指南針相容性](android-compass-compatibility-2026-12-10.md)。同時比較原生融合來源與 Google Fused Orientation Provider；0–25 度為一般朝向、25–45 度為較寬較淡的大致朝向，超過 45 度隱藏。磁北／融合來源保留在無障礙語意，不佔用地圖文字版面。沒有使用不對應北方的 game rotation vector。
- iOS：使用 Core Location heading，誤差必須為 0–25 度、時間有效；有真北用真北，否則明確標示磁北。不新增藍牙、鄰近裝置或體能活動權限。
- GPS 移動方向作為替代：定位新於 6 秒、位置誤差不大於 25 公尺、速度至少 0.8 m/s，扣除速度誤差仍至少 0.5 m/s，方向誤差必須明確大於 0 且不大於 25 度。Web 的未知方向誤差 0 不視為完全準確。
- 指南針 5 秒、移動方向 6 秒沒有有效更新即隱藏；未知資料不當成 0 度。裝置／舊原生容器沒有方向橋接時安全降級。電腦 Chrome 通常沒有可靠指南針，因此可能不顯示朝向扇形。感測資料不傳至 API。

## API 與費用限制

`POST /api/events/:eventId/walking-route`

```json
{"dayIndex":1,"origin":{"latitude":25.0334,"longitude":121.5635},"target":{"kind":"meetup","id":"123"}}
```

`kind` 僅接受 `meetup` 或 `user`。目的地由後端重查，不接受客戶端指定目的地座標。必須登入、符合條款及資料隔離、當天已加入活動；同好重用位置同步的可見性 SQL，集合點檢查當天有效、成員資格、建立者帳號及雙向封鎖。Google 回應後再次查權限與位置，計算期間撤回或移動不回傳舊路線。

回傳 encodedPolyline、distanceMeters、durationSeconds、destination、warnings；`Cache-Control: private, no-store`。原有位置及增量同步 API 不變，舊 App 仍可沿用外部地圖導航，不需同步更新。

正式專案 `cos-circle` 使用僅限 `34.187.168.222`、僅允許 Routes API 的專用金鑰，存放 `/etc/coscircle/routes.json`（root:coscircle、0640），不置入 Web／App／Git。全站每日最多 100 次（UTC 換日），每人至少間隔 30 秒；配額在請求前同步預留，供應商失敗也計一次，不自動重試。檔案 `/var/lib/coscircle/routes/usage.json` 只存日期與總數、0600；重啟仍保留上限，讀寫／解析失敗則關閉路線查詢。上限只限制導航，不影響位置分享與地圖。這是應用程式上限，不宣稱所有 Google 帳單必定免費。

瀏覽器慢定位另外放寬至 45 秒，透過可取消的暫時 watch 取第一筆定位；成功及逾時都取消。原生取定位維持 12 秒、已有 10 秒內近期位置仍重查權限。未取得座標不使用 IP 推估、不填假位置、不送出分享。實際定位仍受系統及瀏覽器定位服務影響。

## 驗證與部署

- Flutter 全套：586 通過、1 項既有略過；新增測試涵蓋路線解碼、方向失準／過期／靜止、狹窄大字排版、按鈕操作、計算中取消、集合點撤回、原有位置分享與 Web 慢定位。
- Backend：376 項通過。新增路線測試涵蓋輸入、權限、到期、計算中撤回、每日上限持久化／損壞、錯誤清理與單次供應商請求。
- 正式 VM 隔離帳號：實際 Google WALK 路線及集合點路線成功，未登入／錯誤日期／封鎖／到期／退出小圈圈／集合點刪除均拒絕；30 秒限制及 no-store 正常。使用公用地標的人工座標，未讀真實裝置 GPS；測試帳號、活動、集合點、圈圈及暫存測試憑證已移除。
- 原有位置增量同步的完整正式隔離測試在候選／正式版本各通過一次。
- Android 編譯通過；iOS arm64 模擬器 Xcode 編譯通過（保留 iOS 15）。Flutter 預設雙架構模擬器打包遇到工具架構判定錯誤，改用 `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES` 完成驗證。
- 後續 Pixel 9a 實機驗證已通過原生地圖扇形、58 次方向更新與背景恢復，當時原生誤差約 30 度，呈現大致朝向；固定測試路線保留。另以正式頁測試驗證指南針失準／恢復與定時刷新不移除路線。未獨立校驗實際指北誤差，也未宣稱完成真實場地步行導航測試；詳見 Android 指南針相容性文件。

正式 API：`/opt/coscircle/api/releases/walking-routes-iVr7OkoG`；前版 `location-sync-bGCdZ9kA` 保留。已驗證的資料庫／設定備份：`/var/backups/coscircle/location-sync-mki9INvH`（沿用既有隔離位置 QA 工具要求的目錄前綴）。候選及正式驗證報告存於該目錄；備份含受限服務設定，不應提交 Git 或分享。

上架不是本輪範圍；Google Play／App Store 現有套件不會因部署 GCP 自動得到新原生功能，需要另行建置發布。

## 官方參考

- [Google Routes ComputeRoutes](https://developers.google.com/maps/documentation/routes/reference/rest/v2/TopLevel/computeRoutes)
- [步行路線與必要警示](https://developers.google.com/maps/documentation/routes/reference/rest/v2/RouteTravelMode)
- [Android 方位感測器](https://developer.android.com/develop/sensors-and-location/sensors/sensors_position)
- [Apple heading 與 course](https://developer.apple.com/documentation/corelocation/getting-heading-and-course-information)

正式 Web：`/var/www/coscircle/releases/user-web-6c8bJIE0`；前版 `user-web-HApGbQ3o` 與原本的 `user-web-cskRkTFh` 保留。外部 Web 與隱私頁均 HTTP 200，SHA256 與本機一致；Web 主程式 SHA256 `4a666a170e956ccf9cb46bb540d82a3fe16d00462390cf2e88c983b109185d9e`。公開未登入路線請求 401，API／DB health 正常。

Android 真實 Google Maps 元件測試已通過：`build/qa/walking-route-20261210-complete/` 與 `/tmp/coscircle-walking-native-complete.log`。三個主題都斷言路線存在，實際切換 Activity 背景／前景，確認僅建立一個地圖；五張原生及合成畫面均非空白。圖中人物、集合點、路線皆為人工示意，沒有真實 GPS 或位置分享寫入。模擬器曾被 Play 商店 ANR 遮住，排除後重新完成驗證；暫停的模擬器 Play 商店已恢復。

最後版面會為路線面板保留地圖空間，避免終點旗標被遮住；地圖晚於路線準備完成時仍會對焦，鏡頭失敗不清掉有效路線。可靠方向另顯示八方位文字，方便扇形被圖示部分遮住時辨認；系統時間倒退也不把未來時間的舊資料當成有效。

正常 App 入口的 Android debug APK 已重新建置，確認不含地圖測試入口字串，並包含正式 API 設定。沒有安裝／覆蓋實體手機上的 App。iOS 橫向螢幕已處理方向參考基準切換，舊方向事件不沿用；最後 Swift 編譯亦通過。

最後同步曾因 VM 磁碟空間不足而在切換前停止，正式服務仍指向前版。已清理本輪的失敗候選與被取代中間版本，以及 `/tmp` 超過七天的 19 個 Web 部署上傳壓縮檔（約 433 MB）；未刪使用者資料或資料庫備份。重試改用未變動靜態檔的 hard link，替換檔案前 unlink，壓縮檔用原子 replace，並比對前版 JS／隱私頁 hash 未變。部署前先檢查至少 300 MB 可用空間。最後發布成功，公開 JS／隱私頁 hash 正確，API／DB health 正常；當時主機約剩 874 MiB。不可把 hard link 當成可原地改寫的資產，後續替換應維持原子更新。
