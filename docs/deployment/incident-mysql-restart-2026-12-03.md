# 2026-12-03 自動更新期間資料庫中斷

時間均為台灣時間（UTC+8）。

## 已確認的事件

- 14:29:38 Ubuntu unattended-upgrades 開始系統更新；套件包含 OpenSSL／libssl 等系統函式庫。
- 14:32:36 systemd 發起 MySQL restart job；mysqld 14:32:39 收到正常關閉訊號，14:32:52 關閉既有應用程式連線。
- MySQL 停留在 deactivating／stop-sigterm，該服務 TimeoutStopUSec=infinity。API 程序與 Nginx 持續 active，但資料庫拒絕連線。
- API log 記錄 ECONNREFUSED；個人資料、媒體簽章、動態、活動參與者、位置、集合與認親查詢受到影響。最近八百筆 Nginx 記錄中有十三筆 HTTP 500。
- VM 約 955MB RAM，當時約 1GB swap 使用量、磁碟 I/O wait 約 48–57%；同時存在自動更新與 needrestart 程序。這支持當時資源壓力偏高，但不足以獨立證明 MySQL 關閉緩慢的唯一原因。
- 14:38:30 MySQL 正常啟動並 ready for connections；14:39:09 自動更新記錄 All upgrades installed。
- 未強制終止 mysqld、重啟 VM、停用安全更新或更改資料庫設定。API 自行重新建立資料庫連線，不需重新部署。

## 與前一次部署的關係

前一次只更新 Web 至 `user-web-bdk1N6oq`；API 仍為 `social-push-ILcZyPiq`，systemd API ActiveEnterTimestamp 為 12/02，NRestarts=0。故障時間有系統更新與 MySQL restart job 的直接紀錄，不將故障歸因於前端定位或集合點修改。

## 恢復驗證

MySQL SELECT 1 成功，Nginx／API／MySQL 均 active。以一次性隔離 QA 帳號完成真實 HTTPS 認證查詢：`/me`、`/events`、`/feed`、`/feed/notifications`、`/circles`、活動 641 的 participants／locations／meetups／recognitions 皆 HTTP 200。驗證後刪除這一個 QA 帳號，保留原審查及測試資料，未發送推播或輸出憑證。

兩個指定管理員角色保留。今日測試圈 20 的十二名成員、活動 641 當日十二筆指定預定、十個示意位置與一個集合點仍完整。

## 事故當時的監控缺口

事故當時的 `GET /api/health` 只回傳 API 程序狀態，未查資料庫。因此 MySQL 停止期間仍可回傳 200，不能單獨作為整體服務恢復的依據。本輪只診斷與驗證恢復，未修改健康檢查或安全更新排程。

後續處理：已依使用者指示補上 DB-aware 健康檢查及台灣離峰自動更新，測試、排程與回復方式見 [部署紀錄](database-health-maintenance-2026-12-03.md)。
