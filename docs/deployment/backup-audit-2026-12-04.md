# 正式 GCP 備份檢查

日期：2026-12-04，Asia/Taipei。唯讀檢查 `cos-circle`／`coscircle-free-vm`（us-west1-b），未建立排程或變更備份政策。

## 結果

- systemd 全部 19 個 timer 沒有 CosCircle MySQL 定時備份。`dpkg-db-backup` 是系統套件資料庫備份，不是應用程式 MySQL。
- `/etc/crontab`、cron.d／hourly／daily／weekly／monthly 及使用者 crontab 檔案未發現應用程式備份排程。
- 正式專案 GCP resource policies 與 snapshots 清單皆空；VM 僅掛載 boot disk `coscircle-free-vm`，未發現磁碟快照備份。
- `/var/backups/coscircle` 存在部署或維護前產生的備份。最近完整資料庫備份為台灣時間 2026-12-02 17:49:07，路徑 `/var/backups/coscircle/social-push-g4DAHjlU/coscircle.sql.gz`，75,496 bytes。`gzip -t` 通過，只證明壓縮檔完整，不等同已驗證可還原。
- 較新的 2026-12-03 09:57:37 備份只有 `event_recognition_requests` 資料表，不能視為完整資料庫備份。
- 目前已確認的資料庫備份位於 VM 同一磁碟，不能抵抗該磁碟遺失。根磁碟使用率約 90%，可用約 3.0GB。

## 建議待辦

每日台灣離峰時間備份 MySQL 與使用者上傳媒體，將副本送至不同儲存服務（例如 GCS），設定保留期限及失敗通知，並定期隔離還原驗證。這是建議，尚未建置或啟用；現有部署前備份不等於每日備份。

相關待修穩定性問題見 `docs/quality/crash-risks-2026-12-04.md`。
