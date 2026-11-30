from __future__ import annotations

from app.models.schemas import GazeState, InterventionCommand, PlatformType


def build_intervention_command(
    platform: PlatformType,
    gaze_state: GazeState,
    unlock_seconds: float,
    reason: str,
) -> InterventionCommand:
    """依平台架構差異產生介入指令（Android 主動攔截 vs. iOS 被動護盾 vs. Desktop）。"""
    if gaze_state == GazeState.FOCUSED:
        return InterventionCommand(
            action="NONE",
            accent_hex="#38BDF8",
            required_gaze_return_sec=0.0,
            dynamic_island_status="FOCUSING" if platform == PlatformType.IOS else None,
            reason=reason,
        )

    if gaze_state == GazeState.DRIFTING:
        return InterventionCommand(
            action="VISUAL_WARNING",
            accent_hex="#FF6B35",
            required_gaze_return_sec=0.0,
            dynamic_island_status="GAZE_DRIFT_WARN" if platform == PlatformType.IOS else None,
            reason=reason,
        )

    # DISTRACTED -> LV.3 Platform-Specific Enforcement
    if platform == PlatformType.ANDROID:
        return InterventionCommand(
            action="ANDROID_SYSTEM_ALERT_WINDOW",
            accent_hex="#EF4444",
            required_gaze_return_sec=unlock_seconds,
            reason=f"{reason}；已下發 SYSTEM_ALERT_WINDOW 全螢幕覆蓋層指令。",
        )

    if platform == PlatformType.IOS:
        return InterventionCommand(
            action="IOS_SCREEN_TIME_SHIELD",
            accent_hex="#EF4444",
            required_gaze_return_sec=unlock_seconds,
            dynamic_island_status="SHIELD_LOCKED",
            reason=f"{reason}；已觸發 Screen Time ManagedSettings 護盾並啟動 ARKit 回歸檢核。",
        )

    return InterventionCommand(
        action="DESKTOP_FULLSCREEN_EYE_ALERT",
        accent_hex="#EF4444",
        required_gaze_return_sec=unlock_seconds,
        reason=f"{reason}；已觸發桌面端深淵之眼血紅壓迫警示。",
    )
