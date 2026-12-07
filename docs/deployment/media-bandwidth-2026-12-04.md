# 公開檔案壓縮與私有圖片流量

正式環境為 GCP `cos-circle` 的 `coscircle-free-vm`，zone `us-west1-b`。此變更沒有資料庫 migration，也不修改原始上傳圖片。

## 公開檔案

`precompress-public.py` 為公開 JS、CSS、SVG、TTF、OTF 建立 `.gz`，逐檔解壓比對原文並保留原檔。壓縮檔時間與原檔相同。重新部署會重新產生壓縮檔，避免沿用上一版內容。

Nginx 僅在公開靜態檔案的 location 啟用 `gzip_static on` 與 `gzip_vary on`。支援 gzip 的請求取得壓縮檔，其餘取得原檔。API、私有圖片、LINE callback、邀請路由與 TLS 設定維持原有規則。主程式仍為 `no-store`，字型為 `public, no-cache`，讓瀏覽器保留內容並向伺服器重新確認版本。

一般完整部署、官網部署與使用者 Web 部署已加入壓縮步驟。VM 共用工具位於 `/usr/local/lib/coscircle/precompress-public.py`。其他日後新增的靜態檔案部署工具也必須在切換 release 前重建壓縮檔。

## 私有圖片

原有簽名網址不變。`w` 可選 `128`、`384`、`768`、`1280`，縮圖以 WebP 儲存於 uploads 內的 `.variants-v1/<原檔名>/`。此目錄無直接下載路由。省略 `w` 仍傳回原圖。

每次下載原圖、縮圖或回傳 HTTP 304 前，後端仍檢查簽名、到期時間、登入 session、帳號狀態、測試資料隔離、封鎖及小圈圈權限。HTTP 回應保留 `private, no-store`，沒有公開 CDN 快取。`w` 只選擇同一份已授權圖片的顯示尺寸，不擴大可見範圍。

縮圖保持長寬比、EXIF 方向與透明度，不放大。原圖不被覆寫。動畫、無法轉換、超過像素限制或忙碌時回傳原圖。Sharp 使用一條工作執行緒、16 MiB 內部快取，每個 API 程序最多同時處理一張及等待七張不同縮圖。同一張縮圖的並行要求共用工作。刪除帳號時，既有持久化清理佇列會刪除原圖與其縮圖目錄。

Flutter 按顯示尺寸及裝置像素比選擇縮圖，無明確尺寸時用 768。全螢幕預覽與預定圖匯出明確使用原圖。非 CosCircle uploads 的外部圖片維持既有流程。

## App 快取

最多保留 16 MiB 圖片位元組於記憶體，不寫入裝置磁碟。索引包含 API client、session 版本、圖片路徑與縮圖尺寸。登入切換或取消 session 作業會清空快取，舊 session 的延遲回應不能重新填入快取。

簽名網址更新後，Flutter 的圖片 key 仍然不同，因此會重新請求伺服器。若已有相同內容，帶入 `If-None-Match`。伺服器通過當前權限檢查後才能回傳 304，App 才能重用位元組。拒絕或失敗會丟棄該快取，不會把舊圖當作失敗時的替代內容。這不改變已顯示圖片在既有 Flutter image cache 中的生命週期。

## 驗證

- `flutter analyze lib test` 通過。
- 完整 Flutter 測試 528 項通過，1 項既有測試略過。
- 縮圖、權限與帳號刪除相關 Node 測試 52 項通過，包含實際 HTTP 200、304、404。
- 兩項公開壓縮工具測試通過，涵蓋重複部署、解壓一致及私有路由保留。
- 正式 API URL 的 Web release build 成功。

既有 Android 與 iOS 安裝版可繼續使用原圖端點。縮圖選擇及 App 位元組快取需更新原生 App；GCP Web 更新後即可使用。實際每月總流量仍取決於瀏覽次數及原圖預覽次數。

## 部署與回復

`install-media-optimization-on-vm.sh` 驗證封包 SHA256、既有來源雜湊與磁碟空間，保留完整 DB dump、Nginx 設定及前版 release 路徑。候選 API 僅監聽 loopback 18080，停用背景排程與活動爬蟲。候選通過健康檢查與圖片驗證後切換 API、Web 並 reload Nginx。

正式驗證涵蓋原圖雜湊不變、縮圖下載、條件式 304、無效請求拒絕，以及 gzip 與 identity 回應解碼後一致。任一步驟失敗會回復 API、Web symlink 及 Nginx 設定。備份不含於 Git。

## 正式部署結果

2026-12-04 完成正式部署，外部 HTTPS 健康檢查回傳 HTTP 200，API 與 DB 均正常。

- API：`/opt/coscircle/api/releases/media-6sSWvYWe`。
- Web：`/var/www/coscircle/releases/media-KkqGVSJQ`。
- root 限定備份：`/var/backups/coscircle/media-DDVUko8M`，包含完整 DB dump 及前版路徑。
- 56 個公開檔案由 65,153,944 bytes 壓縮至 16,040,170 bytes，解壓一致。
- 正式 Web 主程式由 5,472,855 bytes 降至 1,525,241 bytes；中文字型由 7,310,360 bytes 降至 1,723,183 bytes。外部網址均回傳 `Content-Encoding: gzip` 與 `Vary: Accept-Encoding`。
- 正式圖片樣本由 178,627 bytes 降至 29,066 bytes，重新驗證回傳 304 且沒有圖片內容；無效請求為 404，原圖雜湊一致。此樣本不代表每張圖片或整月流量的固定縮減比例。

候選套件安裝後須明確給予服務帳號讀取權限，避免部署程序的 `umask 077` 使套件無法載入。Nginx reload 後以有界重試等待新 worker 回傳 gzip，避免在設定交接期間將舊 worker 的未壓縮回應視為部署失敗。最終版本已通過這兩項檢查。

技術參考：[Nginx 預先壓縮模組](https://nginx.org/en/docs/http/ngx_http_gzip_static_module.html)、[Sharp 縮圖](https://sharp.pixelplumbing.com/api-resize/)。
