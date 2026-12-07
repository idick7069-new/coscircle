# 現場定位權限與灰色地圖調查

2026-12-06，使用者回報 Google Play 測試版的現場頁底圖全灰，但可分享位置。回報者估計版本為 1.0.1，系統定位設定看起來既未接受也未拒絕。這些描述尚未由受影響裝置的版本資訊或 Logcat 確認。

## 已重現及修正

- 權限為 `unableToDetermine` 時，分享流程原本僅排除 `denied` 與 `deniedForever`，仍會呼叫定位來源。實際頁面測試在此情況記錄到 `shareLocation`。改成僅接受 `whileInUse` 或 `always`。
- 進入現場頁時拒絕權限，之後分享才授權，原本分享成功但本機地圖定位仍停用。已補上授權後恢復本機追蹤，這本身不會上傳座標。
- 取得座標後及送出分享、更新前再次確認權限與定位服務，避免等待 GPS 或距離確認期間權限改變仍送出。無效座標也會停止流程。

正常拒絕、永久拒絕及無法判定的測試均不應呼叫分享 API。程式層的漏洞不代表已證實 Android 在未授權時回傳真實 GPS；OS 與定位套件本身也會檢查權限。

## 地圖底圖仍待裝置驗證

地圖底圖與「自己的定位」是不同功能。拒絕定位時，頁面仍建立 `GoogleMap`，只停用自己的定位圖層。上述 widget 測試使用假的 Maps platform，因此不能驗證 Google 地圖圖磚是否實際載入。

正式 GCP `cos-circle` 的 Maps Android SDK 與帳務均已啟用。已核對 1.0.1（10）、1.0.5（15）AAB 的地圖金鑰一致，對應正式 GCP 的 Maps Platform key；該 key 目前沒有 Android application restrictions，因此目前沒有缺少 Play 簽章指紋的證據。檢查過程未變更金鑰、限制或正式資料。

整片灰色底圖尚未重現。需要受影響裝置的完整版本號、手機型號、Android 版本及 Maps SDK 載入錯誤，才能繼續區分網路、Google Play services、渲染及裝置端授權失敗。不可將本機定位恢復的修正稱為灰色底圖已修復。

後續回報品牌為 vivo，同一裝置的 Google 地圖與 Uber 可正常使用。此資訊使 CosCircle 自身的 SDK 整合與繪製流程成為優先調查範圍，不再優先假設手機缺少 Google 服務。尚未取得型號與 Android 版本。Google 地圖或 Uber 正常，不能證明 CosCircle 使用的 Flutter native view 合成路徑也正常。

另已核對 1.0.1（10）與目前原始碼皆使用 `google_maps_flutter_android 2.19.8`。專案未覆寫 Android view 合成模式，使用套件預設 Texture Layer Hybrid Composition；Activity 已開啟硬體加速。套件另提供 Hybrid Composition 相容模式，但其效能與 Flutter 視覺效果支援不同。在受影響裝置完成對照或取得渲染錯誤前，不把切換模式當成已驗證修復，也不全域修改正式設定。[套件官方說明](https://pub.dev/packages/google_maps_flutter_android)

## 驗證與發布狀態

- `flutter test test/current_event_local_location_test.dart test/local_map_location_test.dart test/location_distance_confirmation_test.dart test/qa_current_event_regression_test.dart test/current_event_overlay_test.dart --reporter expanded`：35 項通過。
- `flutter analyze lib test`：通過。
- 正式 GCP 僅進行設定讀取；本次只建置並安裝診斷 entry point 至模擬器，尚未建置一般 App 新版或上傳商店。既有 1.0.1 不會因 GCP 更新而取得這些程式修改。

## 後續原生地圖對照

在 Android 15 模擬器、Google Play services 26.43.30 上，使用真正的 Maps Android SDK 及現場頁測試。活動、社交資料與定位來源使用隔離的記憶體 fixture，不登入帳號，也不呼叫正式業務 API。Maps SDK 本身仍連接 Google 服務。裝置的 FINE 與 COARSE runtime permission 均為 false。

補捉到一項初始化問題：活動列表尚未載入時，頁面把「未知活動」暫作沒有活動，先建立 GoogleMap；活動載入後改讀共享位置，又切到 loading 移除原圖，再建立新的圖。第一輪原生測試的有效地圖 ID 為 1，而非第一張圖的 0。另以可控 Future 的 widget 測試確認，活動未解析前就已呼叫地圖建立，修正前測試失敗，實際得到 `Set:[0]`。

修正後，只有最初缺少活動資料時顯示 loading，不建立原生地圖；已有活動資料的刷新則保留地圖。widget 測試確認初次載入與後續活動刷新只建立一張原生地圖。原生測試也記錄 `build=0`、`init=0`、`ready=0`，跨分頁與實際 Activity 背景／返回不重建。

兩種合成模式均通過初次進入、分頁返回及實際背景／返回三個階段，Google SDK snapshot 與 ADB 實際畫面皆有街道圖像。圖像檢查排除中央區域有 98% 以上相同量化顏色的空白畫面。這可捕捉整片灰色，不等同地圖每個像素皆無渲染瑕疵。

| 模式 | SDK 圖像 | 實際畫面 | 地圖建立數 |
|---|---|---|---|
| 預設 Texture Layer Hybrid Composition | 三階段通過 | 三階段通過 | 1 |
| Hybrid Composition | 三階段通過 | 三階段通過 | 1 |

正式預設模式維持不變。這項初始化修正消除已重現的不必要建立／移除流程，但尚未證明是該 vivo 灰圖的根因。

新增可重跑工具：

- `integration_test/onsite_map_render_test.dart`：真正的原生地圖測試、初始化次數與 SDK 圖像檢查。
- `tools/android/verify_onsite_map.py`：僅允許專用模擬器，擷取 SDK 與實際畫面，透過 ADB 真正退到背景並返回。`--hybrid` 只控制此測試，不更動一般 App 設定。需要 Python Pillow。
- `tools/android/collect_map_diagnostics.py`：選定裝置的品牌、型號、Android、App／Google Play services 版本、定位權限紀錄及 Maps 相關程序 log；不主動讀取 GPS 或帳號。遮蔽 API key、Bearer、URL 與小數，排除可能包含位置或帳號的 log 行。權限欄位 null 代表查不到明確紀錄，不能當作已授權。

測試重跑：

```sh
python3 tools/android/verify_onsite_map.py --device emulator-5554 --output build/qa/map-default
python3 tools/android/verify_onsite_map.py --device emulator-5554 --output build/qa/map-hybrid --hybrid
```

測試 entry point 只供診斷，不是可上架的 App。結果與截圖位於 ignored 的 `build/qa/location-20261206/default-fixed/` 及 `hybrid-fixed/`，沒有加入 Git。

最終完整 Flutter 測試：536 項通過、1 項既有測試略過。`flutter analyze lib test integration_test/onsite_map_render_test.dart` 通過。尚未取得 vivo 實機，因此灰圖仍需受影響裝置的 Maps／渲染錯誤及新版實機回測。後續已完成 1.0.6（16）正式建置與 GCP Web 部署；2026-12-07 Google Play 內部測試已發布，Alpha 已送審，App Store 已提交並等待審查。商店狀態與驗證限制見 `docs/deployment/release-1.0.6-2026-12-06.md`。

參考：[Google Maps Android 定位權限](https://developers.google.com/maps/documentation/android-sdk/location)、[底圖載入與 API 授權排查](https://developers.google.com/maps/documentation/android-sdk/start?hl=en)。
