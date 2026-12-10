# Android 靜止指南針相容性

日期：2026-12-10（Asia/Taipei）。本輪範圍是 Android 程式、方向判斷及實機安裝；後端、資料庫與位置分享規則不變。

## 問題與重現

使用者回報站著不動、正常拿手機時仍顯示「方向暫不可用」。手機為 Pixel 9a，具有磁力計、加速度計與陀螺儀；唯讀檢查其原本安裝的 1.0.7（17）APK，確認已包含原生指南針橋接，因此不能直接判定為版本太舊。

原本 Android 只處理 rotation vector、要求一定提供 0–25 度的數值誤差，並在 pitch／roll 超過約 69 度時停用。一般直立看手機因而被停用；Android 允許數值誤差無法取得，也會被直接當成失準。原本可信度另依賴 onAccuracyChanged 的初始回呼，沒有直接使用每筆 SensorEvent.accuracy。

先將原本的投影及判斷抽成生產程式實際使用的 CompassProjection，再建立 JVM 測試。原始邏輯下，80 度直立握持與「高可信度、數值誤差未知」皆失敗；Flutter 接收未知數值誤差的測試亦實際失敗。額外橫向直立測試也指出不能只用螢幕上緣投影決定參考方向。

## 修正

- 平放／輕微傾斜時使用螢幕上方的水平投影；正常直立握持改用後鏡頭軸的水平投影，兼容直向、橫向及反向螢幕。以鏡頭軸的水平長度和遲滯門檻切換，避免姿勢在邊界來回變動時跳方向。這代表手機朝向，不能用來推測使用者眼睛或頭部朝向。
- 不用 GPS 速度決定指南針是否有效；站著不動仍可持續顯示手機朝向。GPS 移動方向仍保留原先獨立的可信度條件。
- 直接採用每筆 SensorEvent.accuracy。明確誤差大於 25 度、低可信度、過期、非法旋轉矩陣與非法數值仍拒絕。
- 數值誤差未知時，僅接受 Android HIGH 可信度；保留 accuracy=null，透過 confidence=high 傳給 Flutter，不捏造 0 度或其他誤差值。MEDIUM 且沒有數值誤差仍不顯示；已明確回報的壞誤差不能被 HIGH 覆蓋。
- 同時註冊可用的 rotation vector 與 geomagnetic rotation vector，各自通過精度、新鮮度及姿勢檢查後選擇誤差較小的來源；兩個合格來源矛盾時不顯示。未知精度的來源不能蓋過另一來源明確回報的壞誤差。沒有可註冊的融合感測器時，改用加速度計與磁力計，要求新鮮資料、合理的重力／磁場強度、有效旋轉矩陣與 HIGH 磁力計可信度。加速度／磁場使用低通處理，沒有使用不能指向北方的 game rotation vector。
- 訊號無效時立即移除前一個方向，提供「指南針校正中」「指南針訊號不穩」等狀態。資料停止更新仍沿用五秒失效保護。
- 感測器僅在訂閱且前景時啟用，背景／取消／引擎清理會停止；返回前景重新註冊。此流程不停止或更改原本 Geolocator 位置分享服務，不新增鄰近裝置、體能活動或其他權限，也不上傳方向、磁力或加速度資料。

## 驗證方式

- 原生 JVM 測試：7 項，涵蓋平放、35／65／80／90 度、各方位、四種螢幕旋轉、姿勢切換遲滯、高可信度但數值誤差缺漏、低可信度、壞誤差、非法矩陣。
- Flutter 全套 588 項通過、1 項既有略過；針對方向、路線、現場定位與即時分享的 39 項測試也通過；未知誤差不再錯誤拒絕，高可信度也不會蓋過明確失準值；失準後移除舊箭頭，恢復可信資料後重新顯示。
- `integration_test/android_compass_test.dart` 透過實際 MapHeading.start 的生產通道讀取手機指南針；不呼叫 GPS 或網路 API。只保存是否顯示及次數、不保存角度或位置。主機工具會真的將 Activity 切至背景再恢復。
- `tools/android/verify_compass.py` 先比對簽章及版本，避免 Flutter 安裝時遭遇簽章不同或降版；目前明確改用 `flutter drive --keep-app-running`；測試結束（含失敗）使用正常入口 APK 覆蓋安裝及啟動，並核對 firstInstallTime 與測試建立的私有目錄標記仍存在。測試期間暫時保持 USB 充電螢幕亮起，結束後還原原本系統設定。僅清掉這個測試自己建立的檔案及目錄。

測試中間產物與報告在 Git 忽略的 `build/qa/android-compass-20261210/`。正常入口 APK 位於其下 `coscircle-compass-app.apk`；原本 APK 也暫存於同目錄供必要的回復，不包含使用者的帳號資料區。

## 參考

- [Android SensorEvent：誤差未知可為 -1，每筆事件有自己的 accuracy](https://developer.android.com/reference/android/hardware/SensorEvent)
- [Android 方位感測器與磁力計／加速度計](https://developer.android.com/develop/sensors-and-location/sensors/sensors_position)

## 實機發現及測試流程事件

初次實機流程誤用了 `flutter test`。已核對本機 Flutter SDK 的 IntegrationTestDevice.kill()，它會自動 stopApp 並 uninstallApp；因此不能因外層只用 `adb install -r` 就宣稱保留資料。2026-12-10 11:24 的 firstInstallTime 重設證實 App 曾被解除安裝。已立即告知使用者並裝回正常 App；本機登入、偏好及權限需重新建立，測試沒有呼叫帳號刪除或更改伺服器資料。不能回溯宣稱第一次流程保留了資料。

更正後的 runner 經 SDK source 確認 `--keep-app-running` 會略過卸載，再用實機 firstInstallTime 不變及私有測試目錄仍存在驗證。`device-safe/retention.json` 已通過這兩項保留檢查；該輪測試正常入口 APK 亦已重新覆蓋安裝。

`device-safe/result.json` 另發現：手機每筆方向誤差估計固定約 60.0000017 度，8 秒期間持續被判定 interference；所以沒有硬把它當成精確方向。已請使用者依 Google 地圖官方方式做 8 字形校正，再測試真正的可信靜止朝向。這是裝置回報的誤差估計，不是證明實際偏差恰好 60 度；目前不能宣稱該輪指南針實機測試通過。

## 目前安裝狀態

已完成 7 項原生測試、39 項相關 Flutter 回歸測試，以及完整 588 項 Flutter 測試（另 1 項既有略過）；最後程式分析通過。最後正常入口 APK 已保存在 `build/qa/android-compass-20261210/coscircle-compass-app.apk` 並覆蓋安裝到 Pixel 9a；覆蓋安裝前後 firstInstallTime 不變。`installation.json` 記錄正式 API、無測試入口及 APK SHA256。

實機「不可信時隱藏」已被 60 度估計誤差資料驗證；可靠靜止朝向與背景返回的成功實測仍等待使用者校正後重跑，不能用單元測試或已安裝來替代該結論。


## 後續：扇形可見性與路線保留

- 原本朝向扇形固定 22 公尺，在常用縮放下會被 80 像素高的自己頭像遮住。改成約 96 螢幕邏輯像素的扇形，隨緯度與地圖縮放調整，地面半徑限制 6–2000 公尺；不影響任何位置分享。
- 指南針只是朝向顯示，路線為獨立的座標折線。移除資料刷新 loading 期間隱藏已授權路線的條件；不需要新查詢或消耗 Routes 額度。指南針失準時只移除扇形，路線面板明示「路線仍可使用」。
- 保留目的地失效、封鎖／篩選、權限失效、目的地移動超過 10 公尺、15 分鐘路線期限、離開現場及結束按鈕的清除保護。
- 26 項 Flutter 方向、頁面路線與現場定位測試通過，包括在已有路線時注入失準與恢復、保持人員／集合點刷新待完成、驗證折線不消失，以及完成刷新後撤銷目的地仍確實清除。另有 15 項原生投影與來源選擇測試通過。
- 實機 `device-sources-route/result.json`：兩種來源均 HIGH，但均明確回報約 90.0000025 度誤差；沒有合格朝向，因此不硬顯示扇形。此輪未通過可信朝向與背景恢復測試，不能宣稱硬體問題已解決。已請使用者移離磁性物品並校正後再測。
- 此輪正常 App 已恢復，`device-sources-route/retention.json` 確認安裝時間不變及私有資料標記保留。最終含路線保留的安裝結果另記 `route-retention-installation.json`。


## 校正後重測與 Google 融合方向來源

使用者確認已校正且 Google Maps 朝向正常。原 Android 來源在 `device-calibrated/result.json` 回報誤差降至約 30.0000008 度，但兩者仍高於 25 度門檻；所以原版本沒有顯示扇形。這輪不應再以「尚未校正」解釋。

依 Google 官方說明，Google Maps 使用 Fused Orientation Provider，而非只使用廠商 rotation vector；加入 `play-services-location:21.2.0` 明確直接依賴（專案 geolocator 原本已用相同版本）。透過 Google 融合服務取得 headingDegrees、headingErrorDegrees 和原始 elapsedRealtimeNs，作為 `google_fused` 第三種獨立來源。

- 不放寬原有 25 度門檻；誤差仍須有限且在 0–25 度、方位在 0–360 度，資料須新鮮。無效或 180 度未知誤差不會轉成精確方向。
- Google 來源自帶螢幕方向適配及真北／磁北處理，不再次套用原生矩陣投影；對 Flutter 以 `source=fused` 傳遞，避免宣稱一定是磁北。
- 100ms 取樣；前景註冊、背景／取消時解除。每次註冊獨立 listener；忽略過期 listener 回呼，也解除在暫停後才完成的非同步註冊，避免生命週期競態。
- Google 註冊失敗時保留既有原生來源；不更改 GPS、背景分享、現場篩選、路線 API 或權限。
- 新增 3 項生產函式測試，涵蓋融合來源取代壞原生來源、非法誤差／方位拒絕及過期／重設；共 18 項原生測試通過。正式頁路線失準、恢復與刷新待完成的 12 項 Flutter 測試通過。
- 實機 probe 改為地圖上的測試座標與固定測試路線，不取得 GPS、不登入、不呼叫帳號／路線 API；檢查 native map 建立、扇形 polygon 存在、折線保留，以及真正切換背景後恢復。

參考：[Google 官方 FOP 與 Maps 共用方向來源說明](https://android-developers.googleblog.com/2024/03/introducing-fused-orientation-provider-api.html)、[FusedOrientationProviderClient](https://developers.google.com/android/reference/com/google/android/gms/location/FusedOrientationProviderClient)、[DeviceOrientation 方位與誤差定義](https://developers.google.com/android/reference/com/google/android/gms/location/DeviceOrientation)。


### 比較結果與最終分級策略

`device-google-fused/result.json` 實際得到原生兩種來源約 30 度、Google 融合來源約 49.18 度，仍沒有任何來源達到原定 25 度。這證明改用 Google 來源本身並未讓嚴格門檻通過，不能把該輪記為成功。

原先把 25 度當作一律不可顯示的界線，是本專案的產品門檻，並非 Android 規定。現在改為不確定度分級：

- 0–25 度：一般朝向。
- 大於 25、至 45 度：保留實際誤差，顯示「手機大致朝向」，扇形半角依誤差從 28 至 45 度加寬，透明度由 0.35 降為 0.20。
- 大於 45 度、低感測器可信度、無效矩陣、無效／過期資料：隱藏扇形。未知數值精度仍只接受 HIGH 原生來源；未知值不能掩蓋已知壞誤差。

45 度是本 App 對可呈現大致朝向所採用的上限，並非宣稱 Google Maps 採相同門檻。Google API 的誤差是半個誤差錐，故以較寬的扇形表達，不改寫成小誤差。新增原生 30／45 度保留真實誤差測試，原本非法誤差測試改為超過 45 度；原生共 19 項通過。Flutter 共 27 項方向／頁面路線／現場定位測試通過，含 30 度實機數據情境、45／46 度界線、扇形加寬與路線保留；最終方向／路線聚焦重跑 13 項通過。


### 最終實機結果

`device-graded-heading/result.json` 通過（exitCode=0）：58 次可顯示方向更新，原生地圖建立且朝向扇形 polygon 存在，背景切換後恢復，測試折線仍保留。選用 rotation_vector，回報誤差約 30.0000008 度，因此顯示「大致朝向」；Google 融合來源當時約 48.48 度，仍被排除，沒有為通過測試而改寫數值。這是確認可顯示及生命週期恢復，並非獨立校驗手機實際指北誤差。

正式現場頁另外以 Riverpod 測試驗證指南針失準／恢復、位置與集合點刷新中折線保持，以及目的地撤銷後移除。實機使用測試路線，沒有在真實活動上呼叫付費路線 API 或分享位置。

最終正常入口 App 已覆蓋安裝並啟動；`device-graded-heading/retention.json` 確認安裝時間不變及私有資料標記保留。`graded-heading-installation.json` 另核對手機安裝 APK SHA256 等於正常入口備份 APK，避免留在測試入口。這輪沒有部署 GCP 或上傳商店。


### 扇形視覺簡化

依使用者回饋，將階梯狀多邊形改為等半徑的 32 段平滑圓弧，移除前端切角／凸出感與實線外框（透明描邊、寬度 0）。一般扇形透明度降為 0.18，大致朝向為 0.12；保留隨縮放調整的尺寸與誤差對應寬度。僅改視覺，不變更方向可靠度、路線、定位或分享。13 項相關 Flutter 測試通過。


### 朝向資訊集中到左上羅盤

依使用者回饋移除右下朝向 Chip 與路線面板內的朝向文字。左上原有定位按鈕改以羅盤呈現可信朝向，依手機方位減去地圖 bearing 旋轉；無可靠方向時呈現停用羅盤，定位停用仍顯示停用定位圖示。點擊仍將地圖移到自己的位置。狀態文字僅保留在無障礙語意中，不佔用地圖版面。27 項相關定位／路線／方向測試通過。


### 提交前整體驗證

包含路線、方向、地圖樣式與定位輔助相依的完整 Flutter 測試：591 項通過、1 項既有略過。後端測試：376 項通過；最初未允許本機測試服務啟動時兩項出現 listen EPERM，開放測試執行環境後重跑全套通過，並非應用程式邏輯失敗。新增內容經憑證格式與字面值檢查，僅有測試用 synthetic-key，無實際金鑰或帳密。實機產物、受限設定、備份與測試帳密不納入 Git。
