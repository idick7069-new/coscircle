# 社群推播與通知分類（2026-12-02）

## 使用者行為

設定頁新增兩個裝置獨立開關：

- 社群互動：戳友邀請、同意邀請、貼文按讚、留言與回覆。點擊戳友通知開啟戳友分頁；貼文互動開啟對應貼文。
- 現場認親／集合：保留原認親請求、回覆、小圈圈集合及本機集合異動通知。

新增社群開關預設關閉，既有裝置不自動收到新增類別；使用者更新原生 App 後自行開啟並允許系統通知。Web 顯示分類但目前不支援瀏覽器推播。

## 儲存與相容性

`device_push_tokens` 新增 `social_enabled`（預設 false）、`event_enabled`（預設 true）。既有 token 保留原現場通知設定。`POST /api/me/push-tokens` 接受兩個布林值 `socialEnabled`、`eventEnabled`，缺少任一值時回傳 400；舊版完全不提供兩欄時保留原裝置偏好，新 token 僅開啟現場類別。token 換帳號時重設為傳入設定或舊版預設，不沿用前帳號偏好。

前端分別保存 `social_notifications_enabled`、`recognition_notifications_enabled`。只關閉現場類別且社群仍開啟時不移除 token。註冊寫入依序執行，設定修改期間避免背景重註冊覆蓋新設定；通知仍受 session、系統權限與裝置 token 有效性限制。

## 可見性與送出時機

交易提交後才排程社群推播；Firebase 失敗不回滾已儲存的邀請或互動，也不阻塞正式 API 回應。只在新增邀請／成功同意、新增按讚、成功留言或回覆時通知。重複待確認邀請、忽略邀請、重複同意、重複按讚、取消按讚、自我互動均不推播。

送出前重新確認收件者可讀取貼文；回覆僅通知仍有貼文權限的原留言者。雙向封鎖、停權、失效登入、測試資料隔離與裝置社群關閉皆阻擋推播。推播內容只使用通用文字，不含貼文內容、邀請自介、位置或照片。失效 token 會清除。已送達系統通知的內容無法在之後封鎖／關閉時撤回；實際內容仍由 API 權限控制。

## 驗證

- 後端全套 330 項通過，含真實 SQLite 查詢的收件條件、交易後通知及貼文權限測試。
- Flutter 聚焦通知生命週期、獨立開關、前景顯示／點擊、戳友與動態互動測試 39 項通過。
- `flutter analyze` 無問題。
- 正式部署前完整資料庫備份；健康檢查或正式驗證失敗會回復前一 API release，新增兩個向後相容欄位保留。
- 正式 API 驗證使用暫時隔離測試帳號與假 token，驗證四種偏好、舊版相容、無效輸入與刪除；結束後清理，不發送真實推播。

## 發布範圍

本輪部署正式 GCP API 及 Web。Android／iOS 的分類開關與通知導頁需更新原生安裝包才生效；本輪未更新手機、Google Play 或 App Store。未宣稱已在 Android／iOS 背景或關閉狀態完成實機送達驗收。

## 正式發布結果

- API：`/opt/coscircle/api/releases/social-push-ILcZyPiq`。
- 前一 API 保留：`/opt/coscircle/api/releases/meetup-validation-qno8NCCA`。
- 完整 DB 備份：`/var/backups/coscircle/social-push-g4DAHjlU/coscircle.sql.gz`，僅 root 可讀。
- Web：`/var/www/coscircle/releases/user-web-aegayKZf`。
- Web 主程式 SHA256：`4ec03fbc28ac0d7b85cb9c296db094a14269076115586fcdec10530f93de4d7f`。
- 正式 API 偏好驗證 18 項通過；暫時測試帳號剩餘 0 筆；未向真實裝置發送測試推播。
- 正式 DB 欄位確認：`social_enabled` 預設 0，`event_enabled` 預設 1。
