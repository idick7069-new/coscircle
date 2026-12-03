# 預定圖編輯與匯出驗證

驗證日期：2026-12-02。使用本機測試資料，未連線或修改正式資料庫。

## 已確認行為

- 角色名及備註背景可選「無」，畫布保留文字並移除該圖層背景。
- 備註可選取、拖曳、縮放及旋轉，點選預覽空白處取消選取。
- 已有預定的日期可補選或更換照片，加入後沿用照片拖曳操作。未預定日期不提供補圖。
- 自選照片只保存在此次分享圖編輯狀態，不修改原預定。取消選圖或讀取失敗時保留原圖。
- 選圖期間停用分享。已修正照片尚未完成解碼就開始匯出的時序問題，照片準備完成後才開放分享。

## 測試結果

- `flutter test test/qa_events_regression_test.dart test/feed_composer_test.dart test/feed_interaction_regression_test.dart`：23 項通過，包含活動篩選與預定分享互動。
- 匯出測試使用實際 ImagePicker 替身選取本機 PNG，設定角色名及備註無背景、拖曳備註，再透過分享通道取得實際輸出。
- 輸出尺寸 3600 × 2400。乾淨預覽與匯出 PNG 經相同解碼後逐像素一致；選取控制圖示不包含於輸出，完成後恢復編輯狀態。
- 匯出案例另載入 App 的 FusionPixel 中文字型及 MaterialIcons，再次測試通過並檢視圖片。
- 本機輸出證據：`build/qa/share-editor-export.png`。測試紀錄：`build/share-editor-final-tests.log`、`build/share-editor-export-test.log`。

## 發布範圍

本次僅修改及驗證程式，未部署 Web、安裝手機或替換商店已送審的 1.0.3（13）。尚未實測各手機系統的相簿權限及原生分享選單。

後續已部署正式 Web，詳見 [正式部署紀錄](../deployment/web-ui-update-2026-12-02.md)。原生手機與商店版本尚未更新。
