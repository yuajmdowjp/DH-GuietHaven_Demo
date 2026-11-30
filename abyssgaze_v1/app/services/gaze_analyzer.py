from __future__ import annotations

from typing import List, Optional, Tuple
from app.models.schemas import FocusMode, GazeState


def analyze_gaze_metrics(
    yaw_deg: float,
    pitch_deg: float,
    foreground_app: Optional[str],
    blocked_apps: List[str],
    gyro_mag_rad_s: float = 0.0,
    tilt_delta_deg: float = 0.0,
    face_detected: bool = True,
    accel_delta_g: float = 0.0,
    focus_mode: FocusMode = FocusMode.STAND_GAZE,
    allowed_reading_apps: Optional[List[str]] = None,
    eye_count: int = 2,
) -> Tuple[GazeState, int, int, str]:
    """依專注模式分離判斷邏輯：
    - DESK_LOCK：僅依賴陀螺儀／傾角／加速度與 App 切換（不開鏡頭）。
    - STAND_GAZE / HANDHELD：忽略手機自身晃動，僅依 YOLO 眼睛／臉部視線與 App 規範判斷。
    """
    if foreground_app == "APP_SWITCHED_AWAY":
        return GazeState.DISTRACTED, 10, 3, "偵測到切換至其他前景或背景程式，請專心！"

    if focus_mode == FocusMode.HANDHELD and foreground_app:
        allowed = allowed_reading_apps or []
        if allowed and foreground_app not in allowed:
            return GazeState.DISTRACTED, 15, 3, f"手持閱讀模式僅允許白名單閱讀軟體，偵測到開啟：{foreground_app}"

    if foreground_app and foreground_app in blocked_apps:
        return GazeState.DISTRACTED, 15, 3, f"偵測到開啟黑名單分心 App：{foreground_app}"

    # Mode 1: DESK_LOCK -> Motion & Tilt only (no camera)
    if focus_mode == FocusMode.DESK_LOCK:
        if tilt_delta_deg >= 10.0 or gyro_mag_rad_s >= 0.95 or accel_delta_g >= 0.22:
            score = max(12, int(round(100 - tilt_delta_deg * 2.1 - gyro_mag_rad_s * 12.0 - accel_delta_g * 40.0)))
            return (
                GazeState.DISTRACTED,
                score,
                3,
                f"偵測到拿起或移動手機（傾角 {tilt_delta_deg:.1f}° · Gyro {gyro_mag_rad_s:.2f} rad/s）",
            )
        score = max(60, min(100, int(round(100 - tilt_delta_deg * 0.8 - gyro_mag_rad_s * 4.0))))
        return GazeState.FOCUSED, score, 0, "桌面靜置監控中"

    # Mode 2 & 3 (STAND_GAZE / HANDHELD) -> YOLO Eye/Gaze Recognition ONLY (ignore phone motion)
    if not face_detected:
        return GazeState.DISTRACTED, 18, 3, "YOLO 未偵測到使用者臉部（離席或未面向書本／螢幕）"

    abs_yaw = abs(yaw_deg)
    if focus_mode == FocusMode.STAND_GAZE:
        # Reading a book on desk or looking at screen allows downward pitch down to -34 deg
        if abs_yaw > 32.0 or pitch_deg < -44.0 or (eye_count == 0 and abs_yaw > 20.0):
            score = max(12, int(round(100 - abs_yaw * 1.4 - abs(pitch_deg) * 0.9)))
            return (
                GazeState.DISTRACTED,
                score,
                3,
                f"YOLO 偵測視線離開書本與螢幕（Yaw={yaw_deg:.1f}°, Pitch={pitch_deg:.1f}°）",
            )
        if abs_yaw > 22.0 or pitch_deg < -34.0 or pitch_deg > 20.0:
            score = max(45, int(round(100 - abs_yaw * 1.1 - abs(pitch_deg) * 0.8)))
            return (
                GazeState.DRIFTING,
                score,
                1,
                f"YOLO 偵測眼神開始飄移（Yaw={yaw_deg:.1f}°, Pitch={pitch_deg:.1f}°）",
            )
        score = max(55, min(100, int(round(100 - abs_yaw * 0.45 - abs(pitch_deg) * 0.25))))
        return GazeState.FOCUSED, score, 0, f"YOLO 鎖定雙眼（{eye_count} 眼）專注看著書本／螢幕"

    # HANDHELD mode: eyes must stay attentive on handheld screen / reading app
    if abs_yaw > 30.0 or pitch_deg < -32.0 or (eye_count == 0 and abs_yaw > 18.0):
        score = max(12, int(round(100 - abs_yaw * 1.4 - abs(pitch_deg) * 1.1)))
        return (
            GazeState.DISTRACTED,
            score,
            3,
            f"YOLO 偵測眼睛已偏離閱讀螢幕（Yaw={yaw_deg:.1f}°, Pitch={pitch_deg:.1f}°）",
        )
    if abs_yaw > 18.0 or pitch_deg < -22.0 or pitch_deg > 18.0:
        score = max(45, int(round(100 - abs_yaw * 1.1 - abs(pitch_deg) * 0.9)))
        return (
            GazeState.DRIFTING,
            score,
            1,
            f"YOLO 偵測眼球視線轉動偏移（Yaw={yaw_deg:.1f}°, Pitch={pitch_deg:.1f}°）",
        )

    score = max(55, min(100, int(round(100 - abs_yaw * 0.45 - abs(pitch_deg) * 0.35))))
    return GazeState.FOCUSED, score, 0, f"YOLO 鎖定雙眼（{eye_count} 眼）專注閱讀中"
