# QuietHaven 靜伴空間 × AbyssGaze（2026 第十一屆通用設計獎決賽 Demo）

> **去標籤・免開口・零監控・三態虛實陪伴系統**
>
> 承襲 `AbyssGaze` 的擬生視覺互動設計（`AbyssEyeRenderer`、`DurationWheelDial`、Warm Paper ↔ `#000000` OLED 雙極光學切換），結合《QuietHaven 靜伴空間》三件式物理伴行套件，透過區域網路即時同步，協助神經多樣性（如 ADHD、感官敏感）與高專注需求者在開放式辦公／學習空間中，以「非口語、不尷尬」的方式完成狀態溝通、情緒定錨與協作緩衝。

---

## 一、核心設計理念

1. **保護性模糊（Protective Ambiguity）**：所有對外狀態文案刻意採用通用專業語彙（例如「系統深度作業中」、「短暫離席充電中」），完全不揭露醫療或心理標籤，讓離席與拒絕不再尷尬。
2. **實體先決・單向觸發（Physical-First）**：在焦慮升溫或專注中斷時，不需要滑手機找設定；翻轉木塊、捏減壓石、遞出無字緩衝卡即可觸發系統狀態。
3. **免碰他人手機的協作（Zero-Touch Colleague Flow）**：同事看到狀態色光或桌邊離線 QR Code，用**自己的手機**掃碼進入訪客頁（`/?guest=1`）留下一句 0 dB 靜默留言，訊息由系統暫存，直到當事人翻回「開放交流」才柔和解鎖。
4. **零雲端・邊緣隱私（Zero-Cloud Edge Privacy）**：全站零外部 CDN 連線（CSP `connect-src 'self'`），區網同步伺服器僅在記憶體暫存非個資狀態，不寫入硬碟、不外傳影像或音訊；進入感官充能時強制 ≤100ms 硬體級鏡頭切斷（Camera Kill-Switch）。

---

## 二、物理伴行三件組 × 系統聯動

| 套件元件 | 物理設計規格 | 電腦控制台互動 | 手機端與協作聯動 |
| :--- | :--- | :--- | :--- |
| **① 實木三態翻轉方塊** | 胡桃木與霧面陶瓷質感，三面微凹刻幾何圖示（☀ 太陽＝開放交流、◎ 雙環＝深度專注、☾ 弦月＝感官充能中）＋ 3 公尺可見柔和底光 | 支援 **3D 拖曳／點擊翻轉**，底部同步切換綠／琥珀／霧藍柔光 | 同步切換手機 3 公尺走廊信標條、AbyssEye 瞳孔神情與 OLED 護眼模式；翻回太陽面時柔和解鎖同事暫存留言 |
| **② 隨身減壓石＋無字緩衝卡** | 霧面低敏矽膠鵝卵石觸覺安定物（靜音揉捏）＋ 名片大小無字圖示緩衝卡 | **短按／長按揉捏**減壓石觸發果凍回彈與 4s/4s 水彩呼吸波紋；**點擊／拖曳**緩衝卡推出桌面 | 手機同步啟動 4 秒吸氣／4 秒吐氣漸進觸覺與 iOS 螢幕邊緣呼吸光暈；推出緩衝卡時自動切換至「感官充能中」並開啟雙面可翻轉 10 分鐘緩衝卡 |
| **③ 視覺化任務流程卡座** | 精簡橡木卡座搭配三段式粉彩流程小卡（現在進行／下一步／待確認），以極簡圖示取代密密麻麻的文字 | 點擊卡座卡片可**實體上滑抽出／推進步驟**（三張卡完成後自動循環重載，不留白） | 手機主畫面即時顯示「單一步驟視覺錨點」，支援模糊口頭交辦一鍵拆解預設，以及三槽滿載時的「任務置換協商（不硬塞）」 |

---

## 三、技術架構圖

### 1. 系統整體與區網即時同步架構

```mermaid
flowchart LR
    subgraph Desktop["💻 電腦端：物理三件組模擬控制台 (http://localhost:8080/)"]
        Cube["① 3D 實木翻轉方塊<br/>☀ 開放 / ◎ 專注 / ☾ 充能"]
        Pebble["② 矽膠減壓石 ＋ 無字緩衝卡<br/>揉捏呼吸波紋 / 推出緩衝卡"]
        Rack["③ 橡木三槽任務卡座<br/>現在 / 下一步 / 待確認"]
    end

    subgraph Hub["🐍 本機零雲端伺服器 (main.py — uv run main.py --host 0.0.0.0)"]
        Static["靜態 PWA 服務<br/>Cache-Control: no-store"]
        SyncHub["LocalDemoSyncHub<br/>記憶體暫存狀態 + held_notes<br/>(零資料庫 / 零 PII / 不寫硬碟)"]
        API_Post["POST /api/demo-sync/event"]
        API_SSE["GET /api/demo-sync/stream (SSE)"]
        API_Health["GET /api/demo-sync/health"]
    end

    subgraph UserPhone["📱 當事人手機端 (http://<LAN_IP>:8080/)"]
        FSM["狀態機與保護性模糊文案 (fsm.js)"]
        Eye["60fps AbyssEye ＋ OLED 切換 (eye.js)"]
        QR["離線 ISO SVG QR 產生器 (qr.js)"]
        Anchor["單步任務錨點 ＋ 雙面緩衝卡"]
        SW["Service Worker (sw.js)<br/>Network-First + 離線備援"]
    end

    subgraph ColleaguePhone["👥 同事手機端 (http://<LAN_IP>:8080/?guest=1)"]
        GuestView["即時公開狀態信標<br/>(保護性模糊，不揭露標籤)"]
        SilentNote["0 dB 靜默留言送出<br/>(免碰當事人手機)"]
    end

    Cube --> API_Post
    Pebble --> API_Post
    Rack --> API_Post
    API_Post --> SyncHub
    SyncHub --> API_SSE

    API_SSE --> FSM
    FSM --> Eye
    FSM --> Anchor
    QR -. "掃碼開啟 ?guest=1" .-> ColleaguePhone

    API_SSE --> GuestView
    SilentNote --> API_Post
```

### 2. ADHD 感官過載 × 零接觸協作時序圖

```mermaid
sequenceDiagram
    actor User as 當事人（操作實體三件組）
    participant Console as 電腦控制台 (/)
    participant Hub as 區網伺服器 (main.py)
    participant Phone as 當事人手機 (/)
    actor Colleague as 同事（掃碼免打擾）
    participant Guest as 同事訪客頁 (/?guest=1)

    User->>Console: 1. 揉捏減壓石（觸覺定錨）
    Console->>Hub: POST /api/demo-sync/event (pebble_pulse)
    Hub-->>Phone: SSE 廣播：啟動 4s/4s 呼吸光暈與觸覺節拍

    User->>Console: 2. 推出無字緩衝卡（靜默離席 10 分鐘）
    Console->>Hub: POST /api/demo-sync/event (STATE_RECHARGE + buffer_card_open)
    Hub-->>Phone: SSE 廣播：切暗 OLED、顯示無字弦月緩衝卡、切斷鏡頭
    Hub-->>Guest: SSE 廣播：更新為「短暫離席充電中」

    Colleague->>Phone: 3. 看到 3 公尺霧藍光與離線 QR Code（不拍肩、不碰手機）
    Colleague->>Guest: 4. 用自己手機掃碼開啟 /?guest=1，送出 0 dB 靜默留言
    Guest->>Hub: POST /api/demo-sync/event (colleague_note)
    Note over Hub: 留言暫存於記憶體 held_notes，絕不彈窗打斷當事人

    User->>Console: 5. 10 分鐘後回座，將 3D 方塊翻回「☀ 開放交流」
    Console->>Hub: POST /api/demo-sync/event (STATE_OPEN)
    Hub-->>Phone: SSE 廣播：切換回 Warm Paper 並柔和解鎖暫存留言
```

---

## 四、快速啟動與操作說明

### 1. 環境需求
- Python 3.10+ 與 [`uv`](https://docs.astral.sh/uv/)（本專案無額外外部套件依賴，完全使用 Python 標準函式庫）
- 電腦與手機連線至**同一個 Wi-Fi 區域網路**（或手機開啟個人熱點給電腦連）

### 2. 啟動區網同步伺服器

```bash
# 讓同一個 Wi-Fi 的手機連進來（預設 Port 8080，終端機會自動印出區網 IP）
uv run main.py --host 0.0.0.0

# 若只在本機電腦單獨測試
uv run main.py

# 自訂埠號範例
uv run main.py --host 0.0.0.0 --port 8090
```

啟動後終端機會顯示類似以下網址（以實際印出的 `<LAN_IP>` 為準）：
- **電腦物理控制台**：`http://127.0.0.1:8080/`
- **當事人手機端**：`http://<LAN_IP>:8080/`（若在電腦上預覽手機介面可開 `http://127.0.0.1:8080/?phone=1`）
- **同事零接觸訪客頁**：`http://<LAN_IP>:8080/?guest=1`
- **純手機 OLED 全螢幕模式**：`http://<LAN_IP>:8080/?oled=1`
- **NFC URI 單向觸發網址**：
  - ☀ 開放交流：`http://<LAN_IP>:8080/?m=open&v=1`
  - ◎ 深度專注：`http://<LAN_IP>:8080/?m=focus&v=1`
  - ☾ 感官充能：`http://<LAN_IP>:8080/?m=recharge&v=1`

### 3. 三端操作方式

#### 💻 電腦端（物理三件組模擬控制台）
- **① 實木方塊**：直接點擊或拖曳 3D 方塊翻轉至 `☀ 開放交流`、`◎ 深度專注`、`☾ 感官充能`，底光會即時變色並同步到手機。
- **② 減壓石與無字緩衝卡**：
  - 點擊減壓石：觸發果凍回彈與單次安撫波紋。
  - 按住減壓石揉捏：觸發大拇指壓痕追隨與 8 秒（4s 吸 / 4s 吐）持續呼吸波紋。
  - 點擊無字緩衝卡：將緩衝卡滑出桌面，手機立即進入 10 分鐘靜默離席模式。
- **③ 任務卡座**：點擊三張粉彩任務卡即可實體抽出並推進目前步驟；完成三步後自動循環重載。

#### 📱 當事人手機端（實際面向使用者的 PWA）
- **頂部走廊信標條**：高對比 3 公尺可視狀態提示，點擊可展開「同事 0 dB 留言與離線 QR Code」卡片。
- **雙面緩衝卡**：正面為 100% 無字弦月圖示與 10:00 倒數光環（給自己看，降認知負荷）；點擊翻轉背面可顯示禮貌的對外說明文案（給旁人看）。
- **單步視覺錨點與任務拆解**：點擊主畫面任務卡可開啟模糊口頭交辦拆解器；若三個卡槽已滿，新增任務時會觸發「容量置換協商」避免過載。
- **隱私與安全**：提供「團隊約定海報（含緊急破窗規則 Break-Glass）」與「一鍵清除本機紀錄」。

#### 👥 同事手機端（零接觸訪客頁 `/?guest=1`）
- 掃描當事人手機上的離線 QR Code 即可直接開啟。
- 畫面僅顯示當事人目前的**去標籤公開狀態**，同事可點選預設短句或輸入簡短留言送出；訊息不會在當事人專注／充能時跳出打擾，而是在翻回「☀ 開放交流」時才柔和顯示。

---

## 五、Demo 展示劇本（推薦 2 分鐘現場演練流程）

1. **開場設定（雙機並列）**：電腦投影開 `http://127.0.0.1:8080/`（物理控制台），手機拿在手上開 `http://<LAN_IP>:8080/`（當事人介面）；另準備一支手機或評審手機待會掃碼。
2. **情境一：深度專注防突襲（20 秒）**
   - 在電腦翻轉 ① 實木方塊至「◎ 雙環面（深度專注）」。
   - 展示手機立即切換琥珀色信標條與專注瞳孔，說明 3 公尺外即可辨識，取代尷尬口頭拒絕。
3. **情境二：ADHD 感官過載與靜默離席（35 秒）**
   - 在電腦按住揉捏 ② 減壓石，展示手機同步浮現 4s/4s 螢幕邊緣柔和呼吸光暈。
   - 接著點擊 ② 無字緩衝卡滑出，手機自動切暗進入 `#000000` OLED 感官充能模式並彈出 10 分鐘無字緩衝卡（點擊可翻面看禮貌對外說明）。
4. **情境三：同事免碰手機零接觸留言（30 秒）**
   - 打開手機上的離線 QR Code，請評審或另一支手機掃碼進入 `/?guest=1`。
   - 評審在自己手機送出一則 0 dB 留言，強調**當事人手機當下完全不震動、不彈窗**。
5. **情境四：回座解鎖與單步任務啟動（25 秒）**
   - 在電腦將 ① 實木方塊翻回「☀ 太陽面（開放交流）」，手機立刻溫和解鎖剛剛的暫存留言。
   - 點擊 ③ 橡木卡座的粉彩任務卡，展示卡片實體上滑抽出、手機主畫面同步推進單一步驟錨點，降低執行功能負荷。

---

## 六、目錄結構

```text
QuietHaven_Demo/
├── main.py                      # 零雲端區網伺服器（靜態 PWA + SSE/POST 記憶體同步中心）
├── pyproject.toml / uv.lock     # uv 專案設定（純標準函式庫、免外部依賴）
├── start_demo.sh                # 一鍵啟動腳本
├── quiethaven_pwa/              # 核心離線優先 PWA 應用程式
│   ├── index.html               # 電腦控制台 / 當事人手機 / 同事訪客頁 三合一視圖
│   ├── app.js                   # 互動控制器、SSE 同步、3D 方塊、減壓石與任務卡邏輯
│   ├── fsm.js                   # 三態狀態機與保護性模糊文案表
│   ├── eye.js                   # 60fps AbyssEyeRenderer 擬生視覺模組
│   ├── qr.js                    # 純本地 ISO/IEC 18004 SVG QR Code 產生器（零外部 API）
│   ├── storage.js               # 本機儲存與一鍵清除工具
│   ├── styles.css               # 雙極光學主題（Warm Paper ↔ #000000 OLED）與動畫
│   ├── sw.js                    # Service Worker（Network-First + 離線快取備援）
│   ├── prototype-sketch-*.jpg   # 手繪風格物理三件組舞台與 3D 方塊貼圖資產
│   └── tests/fsm.test.mjs       # 狀態機單元測試
├── expo/AbyssGazeExpo/          # v1.0 原生 App 銜接基底與引擎測試
└── abyssgaze_v1/ & ios/         # 原 AbyssGaze_v1_Prototype 參考模組
```

---

## 七、自動化測試驗證

```bash
node --test quiethaven_pwa/tests/fsm.test.mjs
node --test expo/AbyssGazeExpo/src/engine/quietHavenEngine.test.mjs
node --test expo/AbyssGazeExpo/src/engine/gazeEngine.test.mjs
```
