# 現場定位授權與即時位置分享

初始記錄：2026-12-08，Asia/Taipei；當時尚未部署或送交商店。2026-12-09 已發布 Web 並安裝 Android 實體機測試包，見文末後續狀態；商店正式版仍為 1.0.6（16）。API 使用正式 GCP `https://coscircle.app/api`，驗證測試以隔離定位與 API 替身運作，沒有上傳測試位置至正式 DB。

## 使用流程

進入現場頁先取得前景定位。尚未授權、系統定位關閉、永久拒絕時顯示授權或開啟設定的引導，不建立地圖；授權成功後才使用該頁。活動、動態、同好等其他分頁不以定位為門檻。授權只顯示自己的位置，不會自動開始分享。

「即時分享位置」預設關閉。使用者主動開啟後，確認可見範圍、15／30／60 分鐘期限與是否離開 App 後繼續更新。超過展場 1 公里的首次分享仍沿用距離確認。每次重新開啟需重新確認，不因重啟 App 或伺服器仍有最後位置而自動恢復追蹤。

依使用者決定，拒絕背景授權仍可使用現場頁；分享降為前景模式，切換到別的 App／鎖定時停止，切換 CosCircle 內的分頁則繼續。背景模式在前景主動啟用，取得背景定位與 Android 通知權限後才使用持續定位服務。永久拒絕可由分享設定的「背景定位設定」開啟系統設定。背景權限及通知狀態會在更新前再次檢查，撤銷即停止。

## 平台

- Android 宣告 `ACCESS_BACKGROUND_LOCATION`、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_LOCATION`、`WAKE_LOCK`，保留現有精確／概略定位與通知權限。使用 geolocator 的 location foreground service，顯示「CosCircle 即時位置分享中」持續通知。先取得前景定位，再透過 permission_handler 個別請求通知與背景定位。
- iOS 宣告背景 `location` mode、When In Use 與 Always 用途字串。permission_handler 僅啟用 Location 類別；geolocator 的既有前景請求保留。持續分享啟用背景更新與定位提示。
- 不申請鄰近裝置、體能活動、藍牙掃描或無條件電池最佳化豁免。
- Web 不申請背景權限，只在瀏覽器允許位置串流時更新，不保證背景分頁、鎖屏或終止後運作。
- 所有平台都不保證作業系統強制關閉、程序終止或裝置省電限制後仍持續更新。沒有開機自動啟動與重啟後默默恢復分享。

## 更新與生命週期

`live_location_sharing.dart` 管理一個與頁面分離的分享工作階段。原生定位套件會快取單一位置串流，因此開啟分享前必須等待本機地圖的串流取消，再以選定的前景／背景設定建立串流；分享中的本機地圖改為跟隨此串流。停止後等待服務釋放，再恢復僅供自己觀看的定位。

位置每 10 秒最多送出一次；移動小於 10 公尺則最多等 30 秒再傳送新的定位事件。時間超過 45 秒、未來超過 5 秒或座標無效的定位不送出。只保留最新一個待送座標，網路恢復後不回放移動軌跡。切勿把靜止時「沒有新事件」當作有新 GPS fix；伺服器最後更新時間仍是最後成功上傳時間。

後續僅呼叫既有 `/location/coordinates`，不改可見範圍、場次日期或到期時間。前景可見的現場頁每 15 秒讀取位置，集合／認親維持每 30 秒；背景不輪詢其他人的資料。這不是逐秒推送，正常網路下仍可能有上傳節流與讀取輪詢的延遲。

精確到期 timer、定位串流錯誤、撤銷權限、伺服器 401／403／409、登出或帳號切換均停止定位。工作階段綁定 ApiSession，舊請求不能改用新帳號的憑證。停止操作會先禁止新上傳，等待既有上傳後刪除分享，避免延遲上傳復活分享；初次上傳期間取消亦有涵蓋。

關閉或到期時嘗試刪除伺服器最後位置；離線、登出／工作階段失效時仍可能保留最後位置直到原到期時間，不會繼續上傳。不得把本機停止誤稱為離線時能立即刪除遠端資料。

## 驗證紀錄

- 最後完整 Flutter 回歸通過 551 項，1 項既有略過。
- 定位控制器、現場頁與本機定位聚焦共 30 項通過；再補上分享期間重新置中的驗證，控制器與現場頁共 21 項通過。
- 位置 SQL 可見權限與 App／官網法律文件測試 17 項通過，維持原有小圈圈、封鎖、同場次及到期限制。
- Flutter 程式碼分析通過，正式 API 的 Web release 建置成功，未部署。
- Android debug APK 已原生編譯成功；成品 manifest 確認具有必要權限，沒有鄰近裝置或體能活動權限。未安裝至使用者的實體手機，也未讀取其真實位置。
- iOS CocoaPods 依賴安裝、Info.plist 與 Podfile 語法檢查通過。通用模擬器建置遇到既有 `debug_unpack_ios` 雙架構檢查錯誤，改依 `docs/deployment/ios-device-build.md` 使用指定 iPhone 18 Pro、`ARCHS=arm64 ONLY_ACTIVE_ARCH=YES` 後 Xcode 原生建置成功。成品已確認 bundle ID、location background mode 與兩種定位用途字串。

本輪沒有 Android／iOS 實機的鎖屏移動、省電模式、系統強制終止或「只允許這次」失效的全新端到端驗收。單元測試與原生編譯不能取代這些測試，不宣稱已保證所有手機的背景送達時效。

## 發布前

App 內及官網隱私說明已同步更新原始碼，基本法律接受版本未全域變更；背景分享仍需在使用功能時個別明確開啟並完成系統授權。

原生新增權限需要重建下一版 AAB／IPA、補齊 Google Play 背景定位與前景服務用途申報／示範、核對 Apple 定位隱私申報與審查說明，並在發布 App 前同步部署公開隱私政策。不能把這次原始碼修改視為已上架版 1.0.6 已取得新能力。

技術參考：

- [Android 位置權限](https://developer.android.com/develop/sensors-and-location/location/permissions)
- [Android 前景服務類型](https://developer.android.com/about/versions/14/changes/fgs-types-required)
- [Apple 定位授權](https://developer.apple.com/documentation/CoreLocation/requesting-authorization-to-use-location-services)
- [permission_handler](https://pub.dev/packages/permission_handler)

## 2026-12-09 後續狀態

位置增量同步與到場提示完成後，Web App 已重新發布，包含前景分享、網頁地圖 SDK 與失敗重試；部署當時未更新手機；其後已依使用者要求保留資料安裝至 Pixel 9a，尚未上架商店。原生背景定位仍需使用者授權及商店權限用途申報。詳見 [位置同步與到場提示](location-sync-and-arrival-prompt-2026-12-09.md)。
