from __future__ import annotations

from datetime import datetime, timezone
from enum import Enum
from typing import List, Optional
from pydantic import BaseModel, Field


class PlatformType(str, Enum):
    DESKTOP = "DESKTOP"
    ANDROID = "ANDROID"
    IOS = "IOS"


class FocusMode(str, Enum):
    DESK_LOCK = "DESK_LOCK"
    STAND_GAZE = "STAND_GAZE"
    HANDHELD = "HANDHELD"


class GazeState(str, Enum):
    FOCUSED = "FOCUSED"
    DRIFTING = "DRIFTING"
    DISTRACTED = "DISTRACTED"


class SessionStartRequest(BaseModel):
    user_id: str = Field(..., description="使用者識別碼")
    platform: PlatformType = PlatformType.DESKTOP
    focus_mode: FocusMode = FocusMode.STAND_GAZE
    target_minutes: int = Field(default=45, ge=5, le=240)
    blocked_apps: List[str] = Field(
        default_factory=lambda: ["com.instagram.android", "com.zhiliaoapp.musically", "com.google.android.youtube"]
    )
    allowed_reading_apps: List[str] = Field(
        default_factory=lambda: ["com.apple.iBooks", "com.amazon.Lassen", "io.readwise.reader", "notion.id"]
    )
    unlock_gaze_seconds: float = Field(default=5.0, ge=1.0, le=30.0)


class SessionStartResponse(BaseModel):
    session_id: str
    status: str = "ACTIVE"
    platform: PlatformType
    focus_mode: FocusMode = FocusMode.DESK_LOCK
    unlock_gaze_seconds: float
    created_at: str = Field(default_factory=lambda: datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"))


class GazeTelemetryRequest(BaseModel):
    session_id: str
    platform: PlatformType = PlatformType.DESKTOP
    yaw_deg: float = Field(..., ge=-90.0, le=90.0, description="頭部左右偏轉角")
    pitch_deg: float = Field(..., ge=-90.0, le=90.0, description="頭部上下俯仰角（負值代表低頭）")
    foreground_app: Optional[str] = Field(default=None, description="Android AccessibilityService 回報之前景 App")
    gyro_mag_rad_s: float = Field(default=0.0, ge=0.0, le=50.0, description="陀螺儀角速度峰值 (rad/s)")
    tilt_delta_deg: float = Field(default=0.0, ge=0.0, le=180.0, description="相對基準姿態之 3D 傾角變化 (°)")
    accel_delta_g: float = Field(default=0.0, ge=0.0, le=20.0, description="垂直拿起加速度變化量 (G)")


class FrameTelemetryRequest(BaseModel):
    session_id: str
    platform: PlatformType = PlatformType.IOS
    image_base64: str = Field(..., description="前置相機 JPEG Base64 影格")
    gyro_mag_rad_s: float = Field(default=0.0, ge=0.0, le=50.0)
    tilt_delta_deg: float = Field(default=0.0, ge=0.0, le=180.0)
    accel_delta_g: float = Field(default=0.0, ge=0.0, le=20.0)
    foreground_app: Optional[str] = None


class InterventionCommand(BaseModel):
    action: str = Field(..., description="NONE / VISUAL_WARNING / ANDROID_SYSTEM_ALERT_WINDOW / IOS_SCREEN_TIME_SHIELD")
    accent_hex: str = Field(..., description="#38BDF8 / #FF6B35 / #EF4444")
    required_gaze_return_sec: float = 0.0
    dynamic_island_status: Optional[str] = None
    reason: str


class GazeTelemetryResponse(BaseModel):
    session_id: str
    gaze_state: GazeState
    focus_score: int = Field(..., ge=0, le=100)
    oppression_level: int = Field(..., ge=0, le=3)
    intervention: InterventionCommand


class FrameTelemetryResponse(GazeTelemetryResponse):
    face_detected: bool
    eye_count: int
    estimated_yaw_deg: float
    estimated_pitch_deg: float
    vision_detail: str


class UnlockChallengeRequest(BaseModel):
    session_id: str
    sustained_gaze_seconds: float = Field(..., ge=0.0)
    arkit_or_mediapipe_verified: bool = True


class UnlockChallengeResponse(BaseModel):
    unlocked: bool
    remaining_seconds: float
    message: str


class SessionSummaryResponse(BaseModel):
    session_id: str
    user_id: str
    platform: PlatformType
    status: str
    total_telemetry_frames: int
    distraction_count: int
    locked: bool
    average_focus_score: float
