# CosCircle 1.0.5（15）發布紀錄

日期：2026-12-03，時區 Asia/Taipei。API 全部使用正式 GCP `https://coscircle.app/api`。

## 更新內容

- 動態小圈圈篩選參數與 API 一致，分開呈現未加入及沒有符合貼文；未加入提供小圈圈入口，返回後重新載入。
- 切換篩選清除上一個篩選的貼文，查詢會員失敗提供重試。
- 現場頁獨立顯示自己的本機即時位置，主動確認分享才上傳。隱藏或背景停止本機定位串流。
- 修正集合點面板關閉期間的文字控制器及非同步更新生命週期。
- 包含 1.0.4 的社群推播、預定分享圖與名片分享改善。

## 驗證

- 完整 Flutter：524 項通過，1 項原有跳過。`flutter analyze` 無問題。
- 上架驗證發現集合點測試在畫面外點擊 GPS 按鈕，雖未觸發卻未造成失敗。補上捲動後畫面更新及定位來源呼叫次數斷言，並於捲動前保留面板 Navigator；加強後定位相關 7 項與完整測試均通過，沒有壓掉警告或刪除斷言。這只修改測試，正式程式碼無額外變更。
- Android 正式 AAB upload 簽章、bundletool、非 debuggable、targetSdk 36、64 位元 ELF 16KB 對齊通過。
- Pixel 9a 從 1.0.4（14）原地更新至 AAB 衍生的 1.0.5（15）release 套件，未解除安裝或清除資料，MainActivity 啟動成功且程序維持存活。程序日誌未發現崩潰、MissingPluginException 或未處理例外標記。為沿用裝置既有簽章，僅實機測試套件使用本機 debug key；正式 AAB 使用既有 upload key。這不是 Play 發送版本的完整互動驗收，也未宣稱完成本輪原生 LINE／APNs 實測。
- iOS 正式 archive／匯出成功，iOS 15.0 起可安裝；Apple Distribution 簽章、production APNs、Apple 登入、associated domains、Firebase 正式專案、無後端私鑰及無背景定位 API 檢查通過。實際 IPA Info.plist 確認為 1.0.5（15）。

## 產物

- `build/releases/android/CosCircle-1.0.5-15.aab`：64,283,443 bytes；SHA256 `43862c49524b716c44ed6a51edccd2e504ee8adafbeb99bf53954c75e20535c6`。
- `build/releases/ios/CosCircle-1.0.5-15.ipa`：35,711,893 bytes；SHA256 `0a5db09aaeb3f6392d8e2116598c48447dacb86dad5924278f85fa62dfd0f232`。
- 測試／建置／上傳紀錄在 Git 忽略的 `build/release-1.0.5-*`；原生簽章與帳密不納入 Git。

## 商店進度

- Google Play：Alpha release 6 上傳建置 15，舊建置 14 不包含在新 release，100% 推出至既有封閉測試群組，已按送審，發布總覽顯示 1.0.5 在「審查中的變更／快速檢查」。沒有發布另一筆舊版 14 待發布變更。
- Google 正式權限仍未開放：後台顯示 6 名測試者，需至少 12 名連續參加 14 天，「申請發布正式版」停用。因此本次是封閉測試送審，不是公開正式上架。
- Apple：16:11:17 上傳成功，App Store Connect 處理完成後確認建置為 1.0.5（15）。已撤回舊 1.0.4 待審項目，沿用同一版本頁更新為 1.0.5、更新說明及核准後自動發布，保留審查帳密與既有商店資料。新建置處理完成後已選入正式版本並提交，確認畫面顯示「已提交 1 個項目」及「1.0.5 正在等待審查」，核准後自動向所有使用者發布。建置 UUID `6b5982be-5d17-4e59-b0a9-681bec675190`；審查提交 ID `7fff6d70-94bc-4834-904c-970eafb73985`。iPhone／iPad 各六張既有截圖確認保留。

GCP API 與 Web 已在先前任務部署這些功能；本輪不更動正式 DB、測試資料、維護排程或重啟服務。
