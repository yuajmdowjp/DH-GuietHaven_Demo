from __future__ import annotations

from datetime import datetime, timezone
from enum import Enum
from typing import List, Optional
from pydantic import BaseModel, Field, field_validator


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


def _validate_app_bundle_list(values: List[str]) -> List[str]:
    if len(values) > 64:
        raise ValueError("App 清單數量不可超過 64 個")
    cleaned: List[str] = []
    for item in values:
        text = str(item).strip()
        if not text or len(text) > 128:
            raise ValueError("單一 App Bundle ID 長度需介於 1 至 128 字元")
        cleaned.append(text)
    return cleaned


class SessionStartRequest(BaseModel):
    user_id: str = Field(..., min_length=1, max_length=64, description="使用者識別碼")
    platform: PlatformType = PlatformType.DESKTOP
    focus_mode: FocusMode = FocusMode.STAND_GAZE
    target_minutes: int = Field(default=45, ge=5, le=240)
    blocked_apps: List[str] = Field(
        default_factory=lambda: ["com.instagram.android", "com.zhiliaoapp.musically", "com.google.android.youtube"],
        max_length=64,
    )
    allowed_reading_apps: List[str] = Field(
        default_factory=lambda: ["com.apple.iBooks", "com.amazon.Lassen", "io.readwise.reader", "notion.id"],
        max_length=64,
    )
    unlock_gaze_seconds: float = Field(default=5.0, ge=1.0, le=30.0)

    @field_validator("blocked_apps", "allowed_reading_apps")
    @classmethod
    def check_app_items(cls, value: List[str]) -> List[str]:
        return _validate_app_bundle_list(value)


class SessionStartResponse(BaseModel):
    session_id: str
    session_token: str
    status: str = "ACTIVE"
    platform: PlatformType
    focus_mode: FocusMode = FocusMode.DESK_LOCK
    unlock_gaze_seconds: float
    created_at: str = Field(default_factory=lambda: datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"))


class GazeTelemetryRequest(BaseModel):
    session_id: str = Field(..., min_length=4, max_length=64)
    platform: PlatformType = PlatformType.DESKTOP
    yaw_deg: float = Field(..., ge=-90.0, le=90.0, description="頭部左右偏轉角")
    pitch_deg: float = Field(..., ge=-90.0, le=90.0, description="頭部上下俯仰角（負值代表低頭）")
    foreground_app: Optional[str] = Field(default=None, max_length=128, description="Android AccessibilityService 回報之前景 App")
    gyro_mag_rad_s: float = Field(default=0.0, ge=0.0, le=50.0, description="陀螺儀角速度峰值 (rad/s)")
    tilt_delta_deg: float = Field(default=0.0, ge=0.0, le=180.0, description="相對基準姿態之 3D 傾角變化 (°)")
    accel_delta_g: float = Field(default=0.0, ge=0.0, le=20.0, description="垂直拿起加速度變化量 (G)")


class FrameTelemetryRequest(BaseModel):
    session_id: str = Field(..., min_length=4, max_length=64)
    platform: PlatformType = PlatformType.IOS
    image_base64: str = Field(..., min_length=8, max_length=1_500_000, description="前置相機 JPEG Base64 影格")
    gyro_mag_rad_s: float = Field(default=0.0, ge=0.0, le=50.0)
    tilt_delta_deg: float = Field(default=0.0, ge=0.0, le=180.0)
    accel_delta_g: float = Field(default=0.0, ge=0.0, le=20.0)
    foreground_app: Optional[str] = Field(default=None, max_length=128)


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
    session_id: str = Field(..., min_length=4, max_length=64)
    sustained_gaze_seconds: float = Field(..., ge=0.0, le=3600.0)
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


class PeerMemberState(BaseModel):
    member_id: str
    display_name: str
    equipped_iris_id: str = "classic_amber"
    focus_mode: FocusMode = FocusMode.DESK_LOCK
    mood: str = "IDLE"
    focus_score: int = 100
    anger_level: int = 1
    is_petting: bool = False
    distracted_sec: int = 0
    is_online: bool = True
    camera_enabled: bool = False
    camera_frame_base64: Optional[str] = None
    pending_nudge_from: Optional[str] = None
    cheers_count: int = 0
    pending_cheer_from: Optional[str] = None
    updated_at: str


class RoomCreateRequest(BaseModel):
    host_name: str = Field(default="我", min_length=1, max_length=24)
    room_title: str = Field(default="深夜衝刺自習室", min_length=1, max_length=40)
    task_title: str = Field(default="", max_length=60)
    target_minutes: int = Field(default=60, ge=5, le=240)
    equipped_iris_id: str = Field(default="classic_amber", min_length=1, max_length=40)
    host_focus_mode: FocusMode = FocusMode.DESK_LOCK


class RoomJoinRequest(BaseModel):
    display_name: str = Field(default="小宇", min_length=1, max_length=24)
    equipped_iris_id: str = Field(default="classic_amber", min_length=1, max_length=40)
    focus_mode: FocusMode = FocusMode.DESK_LOCK


class RoomHeartbeatRequest(BaseModel):
    member_id: Optional[str] = Field(default=None, min_length=2, max_length=32)
    mood: str = Field(default="IDLE", min_length=1, max_length=24)
    focus_score: int = Field(default=100, ge=0, le=100)
    anger_level: int = Field(default=1, ge=1, le=4)
    is_petting: bool = False
    distracted_sec: int = Field(default=0, ge=0, le=86400)
    equipped_iris_id: Optional[str] = Field(default=None, max_length=40)
    focus_mode: Optional[FocusMode] = None
    camera_enabled: Optional[bool] = None
    camera_frame_base64: Optional[str] = Field(default=None, max_length=200_000)


class RoomSyncStartRequest(BaseModel):
    host_member_id: Optional[str] = Field(default=None, min_length=2, max_length=32)


class RoomNudgeRequest(BaseModel):
    from_member_id: Optional[str] = Field(default=None, min_length=2, max_length=32)
    target_member_id: str = Field(..., min_length=2, max_length=32)


class CoFocusRoomResponse(BaseModel):
    room_code: str
    room_title: str
    task_title: str = ""
    target_minutes: int
    alliance_streak_days: int
    host_member_id: str
    joined_member_id: Optional[str] = None
    member_token: Optional[str] = None
    session_status: str = "WAITING"
    started_at: Optional[str] = None
    members: List[PeerMemberState]
    created_at: str


class RoomNudgeResponse(BaseModel):
    delivered: bool
    message: str


class RoomCheerRequest(BaseModel):
    from_member_id: Optional[str] = Field(default=None, min_length=2, max_length=32)
    target_member_id: str = Field(..., min_length=2, max_length=32)
    reaction_emoji: str = Field(default="❤️", max_length=16)


class RoomCheerResponse(BaseModel):
    delivered: bool
    message: str
    target_cheers_count: int
