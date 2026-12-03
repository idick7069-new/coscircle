# 動態、名片與掃描操作驗證

日期：2026-12-02。本輪只修改前端並使用隔離測試資料，未修改正式 API／DB。

## 八項修正

| 問題 | 結果與驗證 |
| --- | --- |
| 沒有預定時無法前往活動 | 關閉編輯頁後透過主頁回呼切換活動分頁，實際確認顯示行事曆，返回動態再操作一次仍成功。路由指定初始分頁亦會同步主頁狀態。 |
| 分享頁沒有預定提示 | 顯示目前沒有可分享預定，並引導到行事曆發布。歷史活動不重新出現在選單。 |
| 按讚後跳到最新動態 | 單筆更新愛心、數量及父層快取，不重抓列表。捲動後按讚驗證列表請求次數及捲動位置不變，原有失敗重試測試亦通過。 |
| 置頂活動重複 | 保留置頂為第一項，下方從第二項開始。兩個活動各出現一次；按活動日區分，不移除同活動其他日。 |
| Facebook 無法點擊 | 自己名片與公開名片都實際點擊，確認外部網址為補齊 HTTPS 的地址。 |
| 名片缺少連結及 QR 分享 | 分享通道收到名片連結與可解碼的 512 × 512 PNG。另確認只分享連結時不包含圖片附件。 |
| 圖片沒有全螢幕預覽 | 使用共用預覽頁，確認黑色全螢幕、縮放元件、多圖切換及關閉返回。套用貼文、活動、名片照片、頭像與選圖縮圖等入口。 |
| 掃描中心被遮住 | 移除會覆蓋中心的實心陰影，改為挖空遮罩。360 × 640、320 × 480、640 × 320 三種尺寸的中心像素皆完整保留底下相機畫面。 |

## 回歸

以下六個測試檔共 64 項通過：

- `test/user_interaction_fixes_test.dart`
- `test/feed_composer_test.dart`
- `test/feed_interaction_regression_test.dart`
- `test/qa_events_regression_test.dart`
- `test/profile_social_refinements_test.dart`
- `test/profile_work_radar_test.dart`

執行方式：`flutter test` 後依序傳入上述檔案。`flutter analyze` 無問題，`git diff --check` 通過。本機紀錄為 `build/user-interaction-final-tests.log` 與 `build/user-interaction-final-analyze.log`。

本輪沒有部署 Web、更新實體手機或替換商店送審版本。分享驗證使用原生通道替身，尚未實測各社群 App 對文字與圖片的接收差異；掃描框驗證使用相機替代畫面，尚未實測手機相機辨識。

後續已部署正式 Web，並修正分享網址的 IP 預設值；手機尚未更新。詳見 [正式部署紀錄](../deployment/web-ui-update-2026-12-02.md)。
