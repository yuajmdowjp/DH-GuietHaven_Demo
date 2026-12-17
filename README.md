# QuietHaven 靜伴空間 × AbyssGaze（2026 第十一屆通用設計獎決賽 Demo）

從 `AbyssGaze_v1_Prototype` 獨立分支延伸打造的 **v0.1 決賽實機 MVP Demo**，完整實作《QuietHaven 靜伴空間》PRD v2.0、SRS v2.0 與簡報規範之「去標籤、免開口、零監控、三態虛實陪伴」系統。

> 本專案已於本機移除任何指向原 Repo 的 `origin` remote，保證原 `AbyssGaze_v1_Prototype` 完全不受改動。

## 快速啟動（零後台靜態啟動）

```bash
# 本機電腦開啟（預設 127.0.0.1:8080）
uv run main.py

# 讓同一個 Wi-Fi 的手機連進來（綁定 0.0.0.0:8080 並自動印出區域網路網址）
uv run main.py --host 0.0.0.0
```

也支援自訂埠號或腳本啟動：

```bash
uv run main.py --host 0.0.0.0 --port 8090
# 或
./start_demo.sh 8080 0.0.0.0
```

開啟瀏覽器前往：
- **決賽雙視角展示台（電腦簡報模式）**：`http://127.0.0.1:8080/`
- **同 Wi-Fi 手機端（啟動後請看終端機印出的區網 IP）**：`http://<你的區網IP>:8080/`
- **純手機 OLED 全螢幕模式**：`http://<你的區網IP>:8080/?oled=1`
- **NFC URI 單向觸發實測網址**：
  - 太陽面（開放交流）：`http://<你的區網IP>:8080/?m=open&v=1`
  - 雙環面（深度專注）：`http://<你的區網IP>:8080/?m=focus&v=1`
  - 弦月面（感官充能）：`http://<你的區網IP>:8080/?m=recharge&v=1`

## 目錄結構

- `quiethaven_pwa/` — **v0.1 離線優先 PWA 主交付**（純本地資產、CSP `connect-src 'none'`、Service Worker Cache-First、60fps OLED 可愛向量小眼球、3D 互動胡桃木方塊、L1 微空間與 3 公尺距離模擬、35 秒簡報引導器、TC-01～TC-10 即時驗收測試）
- `expo/AbyssGazeExpo/` — 原 Expo 原型，並新增 `src/engine/quietHavenEngine.ts` 與測試作為 v1.0 原生 App 銜接基底
- `abyssgaze_v1/` & `ios/AbyssGaze/` — 保留原 `AbyssGaze_v1_Prototype` 專案原始參考模組

## 執行自動化測試

```bash
node --test quiethaven_pwa/tests/fsm.test.mjs
node --test expo/AbyssGazeExpo/src/engine/quietHavenEngine.test.mjs
node --test expo/AbyssGazeExpo/src/engine/gazeEngine.test.mjs
```

## 推送到新的獨立 GitHub Repo

1. 在 GitHub 網頁建立一個**空白**的新 Repo（不要勾選 Add README / `.gitignore`）。
2. 在 `QuietHaven_Demo/` 執行：

```bash
git remote add origin git@github.com:yuajmdowjp/<你的新Repo名稱>.git
git add .
git commit -m "feat: implement QuietHaven x AbyssGaze v0.1 offline PWA & judge demo"
git push -u origin main
```
