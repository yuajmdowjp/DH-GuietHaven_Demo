# AbyssGaze（深淵凝視）v1.0 — Web Prototype & FastAPI Backend Scaffold

基於「圓形監獄心理學（Panopticon）」與「LOOI Robot 擬人化巨大深淵之眼」概念打造的專注力強制介入系統 MVP 骨架。

## 核心模組架構
1. **CV 姿態與視線量化引擎 (`app/services/gaze_analyzer.py`)**
   - 接收前端 WebCam + MediaPipe FaceMesh / YOLO 計算之 `yaw_deg`、`pitch_deg` 與前景 App，量化即時專注分數（0–100）並判定 `FOCUSED` / `DRIFTING` / `DISTRACTED`。
2. **Panopticon 壓迫升級與跨平台介入引擎 (`app/services/intervention_engine.py`)**
   - **Android（主動攔截）**：搭配 `AccessibilityService` 與 `SYSTEM_ALERT_WINDOW` 派發全螢幕巨大深淵之眼覆蓋層指令，要求持續注視螢幕滿 **5.0 秒** 才解除封鎖。
   - **iOS（被動誘捕）**：產生 `Screen Time API`（`FamilyControls` / `ManagedSettings` / `ShieldConfiguration`）護盾策略與 Dynamic Island Live Activity 狀態，支援 ARKit Eye Tracking 回歸驗證。
   - **Desktop / Web**：回傳深淵之眼高對比配色（`#38BDF8` / `#FF6B35` / `#EF4444`）與壓迫等級（LV.0–LV.3）。
3. **場次管理與專注統計 (`app/services/session_store.py`)**
   - 管理專注場次生命週期、分心攔截次數與事件紀錄流。

## 快速啟動

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```

啟動後可開啟：
- 可互動網頁原型：`http://127.0.0.1:8000/`
- Swagger API 文件：`http://127.0.0.1:8000/docs`

## 執行自動化測試

```bash
pytest -v
```
