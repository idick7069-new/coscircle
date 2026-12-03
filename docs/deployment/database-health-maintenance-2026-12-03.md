# 資料庫健康檢查與離峰系統更新

日期：2026-12-03。正式 GCP `cos-circle`，VM `coscircle-free-vm`，zone `us-west1-b`。此變更接續 [自動更新中斷紀錄](incident-mysql-restart-2026-12-03.md)。

## 健康檢查契約

`GET https://coscircle.app/api/health` 現在以正式 API 的相同 DB 連線設定實際執行 `SELECT 1 AS ready`。

- 成功：HTTP 200，`{"ok":true,"name":"CosCircle API","database":"ok"}`。
- 失敗或逾時：HTTP 503，`{"ok":false,"name":"CosCircle API","database":"unavailable"}`，附 `Retry-After: 5`。
- 兩者均附 `Cache-Control: no-store`，不輸出主機、帳密、SQL 例外或堆疊。
- 獨立短連線，不占用應用程式十條連線的 pool；連線建立最長一秒，整個探測最長兩秒。結束或逾時會 destroy 連線，晚到 callback／socket error 不重複完成。
- 同時到來的要求共用一個 in-flight 探測，結果在程序內快取一秒；使用單調時鐘，不受系統時間校正影響。避免 DB 故障時探測自身形成無界等待或連線堆積。
- 此端點檢查資料庫連線與簡單查詢，不等同每項業務查詢或資料內容皆正確。

## 每日自動更新時間

以 systemd drop-in 指定 `Asia/Taipei`，VM 作業系統時區仍保留 UTC。

| 項目 | 台灣時間 | 系統設定 |
|---|---|---|
| apt-daily：更新清單與下載作業 | 03:30 | `OnCalendar=*-*-* 03:30:00 Asia/Taipei` |
| apt-daily-upgrade：安裝更新與清理 | 04:00 | `OnCalendar=*-*-* 04:00:00 Asia/Taipei` |

兩個 timer 均清除原 OnCalendar，隨機延遲縮短為五分鐘、排程精度一分鐘、Persistent=false，避免漏跑後於白天補執行。保持 timer 啟用；apt-config 修改前後完全相同，未停用安全更新、改動更新來源或開啟自動重新開機。

目前首次下一次實際排程（含隨機延遲）：2026-12-04 03:31:40 檢查、04:04:03 安裝。以 `systemctl list-timers apt-daily.timer apt-daily-upgrade.timer --all` 查閱後續時間。

單 VM 的套件／函式庫更新仍可能需要於維護時段短暫重新啟動 MySQL 或其他服務；此變更降低白天中斷風險，不提供零停機保證，也不限制管理員另行手動維護。

## 驗證

- 完整 Node 後端測試 341 項通過；新增十一項涵蓋真實 SQL 呼叫、連線清理、拒絕、socket error、錯誤結果、逾時、晚到 callback、並行合併、快取到期恢復、HTTP 503 與敏感錯誤不外洩。
- 四項離峰排程測試通過；確認 UTC 轉換、清除舊排程、檢查／安裝間隔、隨機延遲與不停用安全更新。
- 正式機另外通過十四項聚焦 Node 測試，並以 `systemd-analyze calendar` 和 `verify` 驗證 timer。
- 使用只接受 TCP 而不完成 MySQL 握手的隔離本機測試 socket，配合同一個 health handler，確認 HTTP 503；切換回正式 DB 後為 HTTP 200。正式 HTTPS 健康檢查確認 database=ok。沒有停止正式 MySQL、修改其網路設定或更動真實使用者 session。
- 測試紀錄：`build/health-full-backend-tests.log`、`build/health-final-tests.log`、`build/offpeak-schedule-tests.log`；部署紀錄：`build/health-maintenance-deploy.log`。

## 部署與回復

- 新 API：`/opt/coscircle/api/releases/health-maintenance-yNSBkVNR`。
- 上一版 API 保留：`/opt/coscircle/api/releases/social-push-ILcZyPiq`。
- root-only 回復資料：`/var/backups/coscircle/health-maintenance-pXtjDHZJ`，包含前 API 路徑、原 timer、原 drop-in（若有）、apt-config、測試及正式機驗證結果。
- 設定檔：`/etc/systemd/system/apt-daily.timer.d/90-coscircle-offpeak.conf` 與 `apt-daily-upgrade.timer.d/90-coscircle-offpeak.conf`。
- 部署工具：`deploy/gcp/install-health-maintenance-on-vm.sh`。以原 server.js／db.js SHA256 防止覆蓋其他修改，使用部署鎖，保留原版本，任何驗證失敗則回復 API 與 timer。
- 沒有 DB migration、刪除或改寫既有測試資料；Web 保持 `user-web-bdk1N6oq`。不需更新手機 App 即可使用新的 API 健康檢查。
