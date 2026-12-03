# 動態小圈圈篩選與空白提示

日期：2026-12-03。目標：正式 GCP `cos-circle`／`coscircle-free-vm`，公開 Web App `https://coscircle.app/app/`。

## 修改

- 前端小圈圈篩選改送 `scope=circle`，與既有後端契約一致。
- 小圈圈篩選沒有貼文時，再以 `/api/circles` 確認會員身分；只取使用者本來有權查看的小圈圈，不調整貼文可見權限。
- 未加入：顯示「你還沒有加入小圈圈」、建立或加入的簡短提示，以及「前往小圈圈」按鈕。
- 已加入但無符合貼文：顯示「小圈圈還沒有符合篩選的動態」，提醒可切換貼文類型。沒有可見貼文不等於所有成員從未發文，因此不對隱藏或已刪貼文做存在性宣告。
- 新增受登入與使用規則保護的 `/circles` 路由，直接開啟同好頁第一個「小圈圈」分頁；返回動態後重查貼文與圈圈身分。
- 切換同好篩選時清除上一個篩選的貼文與分頁游標，避免失敗時殘留其他篩選的內容。圈圈查詢失敗提供重試，不冒充未加入。
- 非小圈圈篩選的既有空白提示維持不變。

## 驗證

- 動態相關 Flutter 測試 18 項通過，包含 320px 寬的未加入／已加入空白狀態、正確篩選值、按鈕導頁、加入返回後更新、查詢失敗重試與既有發文／留言／按讚流程。
- `flutter analyze` 無問題。
- 正式 HTTPS Web release 建置與部署紀錄另於下方補記。
- 測試以 repository 替身操作真實 Flutter 頁面，未新增或更動正式資料庫測試資料。

## 發布範圍

本次部署 Web App。原生 Android／iOS 要更新安裝版本才能取得新的篩選值及提示；本次不替換商店版本。後端與資料庫不需修改。

## 正式部署結果

- 新 Web：`/var/www/coscircle/releases/user-web-3YDTP2uD`。
- 前版保留：`/var/www/coscircle/releases/user-web-bdk1N6oq`。
- API 保持 `/opt/coscircle/api/releases/health-maintenance-yNSBkVNR`，未重啟 API／MySQL，未更動自動更新排程。
- `main.dart.js` SHA256：`e2dc6f240509ddc238c14c56f23a259c46ba9fad91f3801ac10ec79158a4d55b`。
- 官網 `/`、Web `/app/` 與 `/api/health` 皆 HTTP 200，資料庫健康為 `ok`。
- 部署紀錄：`build/circle-feed-deploy.log`；建置 metadata：`build/circle-feed-release.json`。
