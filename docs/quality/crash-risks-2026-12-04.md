# 1.0.5（15）待處理的穩定性問題

記錄日期：2026-12-04（Asia/Taipei）。使用者要求先記錄，尚未授權本輪修正或重新送審。三項均為待修；本次沒有變更產品程式碼。

## 1. 地圖相機錯誤未被接住

- 位置：`lib/features/current_event/presentation/current_event_page.dart` 的 `_onLocalLocationChanged`（約第 187 行）。
- GPS 更新後以 `unawaited` 呼叫 `animateCamera`，沒有處理原生地圖失效的失敗結果。
- 隔離測試以真實 CurrentEventPage、可控 GPS 與失效地圖控制器重現未處理的 `PlatformException(map_disposed, native map is no longer available)`。
- 待修方向：處理非同步相機失敗，檢查控制器與頁面生命週期；失敗後應可重試，避免直接丟到未處理例外。

## 2. 集合通知外掛失敗會漏出例外

- 位置：同頁 `_detectMeetupNotifications`（約第 606 行）；`lib/core/services/local_notification_service.dart` 的 `showMeetupChanged`。
- 通知以 `unawaited` 發送，外掛失敗沒有由呼叫端接住。
- 隔離測試透過 Android 通知外掛註冊、mock MethodChannel 及真實現場頁的集合刷新，重現 `PlatformException(notification_test_fail, native notification display failed)`。測試環境未註冊外掛造成的 LateInitializationError 已排除，不將該假陽性當成產品問題。
- 待修方向：隔離通知失敗，不影響現場頁；同時檢查社群前景推播使用本機通知的相同呼叫模式。

## 3. 地圖頭像繪製資源缺少主動釋放

- 位置：同頁 `_avatarMarkerBytes`（約第 839 行）、`_decodeImage`（約第 864 行）。
- Picture、轉 PNG 用的 ui.Image、解碼 Codec 與頭像 Image 未在完成使用後明確 dispose。
- 實際繪製路徑的 `ui.Image.onCreate` 追蹤顯示頁面卸載後，一個 108×132 圖釘圖片 handle 仍未 dispose。
- 此證據確認缺少主動釋放，不代表已證明永久記憶體洩漏、系統 OOM 或實機閃退。大量頭像或長時間使用的影響仍需壓力測試。
- 待修方向：以 try/finally 管理資源所有權、縮小解碼尺寸，驗證正常與失敗路徑都釋放；再測長時間地圖瀏覽。

## 驗證範圍與限制

- 登入還原、通知生命週期、現場定位及動態的既有聚焦回歸共 71 項通過；flutter analyze 無問題。
- 三個額外失敗情境／資源生命週期測試確認上述缺口，尚未修復，因此不是全數通過的穩定性報告。
- 尚未重現整個 App 直接退出；不得將 Flutter 未處理例外等同所有裝置必然閃退。
- 重現測試與紀錄暫存於 Git 忽略的 `build/qa/crash-risk-20261204/`：`map_controller_failure_test.dart`、`marker_resources_test.dart`、`notification_failure_test.dart`、`results.log`、`notification.log`、`baseline.log`、`analyze.log`。建置快取清理後可能不存在，正式修復時應轉為可維護的回歸測試。
