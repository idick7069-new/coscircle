# 預定圖與操作修正正式 Web 部署

日期：2026-12-02。正式專案 `cos-circle`，VM `coscircle-free-vm`，zone `us-west1-b`，IP `34.187.168.222`。

## 範圍

- 預定圖的透明文字背景、可移動備註、手動補選照片及照片準備完成後才開放匯出。
- 分享預定的過期活動篩選、空狀態與行事曆跳轉。
- 按讚保留捲動位置、活動置頂去重、Facebook 連結、名片連結與 QR 圖片分享、全螢幕圖片預覽及掃描框修正。
- 個人名片分享網址預設為 `https://coscircle.app/app`，不再從 API IP 或瀏覽器來源推導。明確指定的 `PUBLIC_APP_URL` 仍可覆寫。

## 驗證與部署

- 相關回歸 64 項通過，另有 1 項未提供建置設定時的正式分享網域測試通過。靜態分析與 `git diff --check` 通過。
- Web 使用 HTTPS 正式 API 與分享網域建置，保留 LINE、Apple 登入、帳號安全及回饋設定。
- 工具：`deploy/gcp/install-user-web-on-vm.sh`，保留前版並提供失敗回復。
- 新版：`/var/www/coscircle/releases/user-web-LzFBXJ4D`。
- 前版：`/var/www/coscircle/releases/official-dp4A3RyE`。
- Web 主程式 SHA-256：`f500e660348aa04739a301c9d01c158607562a9afd6e40683e68023f4d3c73aa`。
- 公開 `/`、`/app/`、`/app/main.dart.js`、`/api/health` 全部回應 HTTP 200；線上主程式 hash 與建置相符。
- API 保持 `/opt/coscircle/api/releases/meetup-validation-qno8NCCA`，無資料庫 migration，沒有更新正式使用者資料。

## Android 分享網址

只讀取連接 Pixel 9a 的套件資訊，確認安裝的是 `com.hikakineame.coscircle` 1.0.3（13），帶 `DEBUGGABLE`。

舊 `publicAppLink` 在缺少 `PUBLIC_APP_URL` 時，會使用 `API_BASE_URL` 的 origin；連 API 也未提供時則預設正式 VM 的 HTTP IP。因此手機本機建置設定可產生 IP 名片網址，與 GCP 是否已部署無關。正式 Android／iOS 打包工具原本已明確傳入正式網域。

此次補上正式分享網域預設值。GCP 發布不會改變已安裝原生 App 的編譯設定；手機須重新建置並更新才會套用。本次沒有重新安裝 Android、上傳商店或替換已送審版本。
