import base64
import io
from PIL import Image
from fastapi.testclient import TestClient
from app.main import app
from app.services.session_store import session_store

client = TestClient(app)


def test_android_interception_and_5s_gaze_unlock():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={"user_id": "u1", "platform": "ANDROID", "target_minutes": 30},
    )
    assert s.status_code == 200
    sid = s.json()["session_id"]

    t = client.post(
        "/api/v1/telemetry/gaze",
        json={
            "session_id": sid,
            "platform": "ANDROID",
            "yaw_deg": 5.0,
            "pitch_deg": -30.0,
            "foreground_app": "com.instagram.android",
        },
    )
    assert t.status_code == 200
    data = t.json()
    assert data["gaze_state"] == "DISTRACTED"
    assert data["intervention"]["action"] == "ANDROID_SYSTEM_ALERT_WINDOW"
    assert data["intervention"]["required_gaze_return_sec"] == 5.0

    u1 = client.post(
        "/api/v1/intervention/unlock",
        json={"session_id": sid, "sustained_gaze_seconds": 3.2, "arkit_or_mediapipe_verified": True},
    )
    assert u1.json()["unlocked"] is False

    u2 = client.post(
        "/api/v1/intervention/unlock",
        json={"session_id": sid, "sustained_gaze_seconds": 5.0, "arkit_or_mediapipe_verified": True},
    )
    assert u2.json()["unlocked"] is True


def test_ios_screen_time_shield_dispatch():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={"user_id": "u2", "platform": "IOS", "target_minutes": 45},
    )
    sid = s.json()["session_id"]
    t = client.post(
        "/api/v1/telemetry/gaze",
        json={"session_id": sid, "platform": "IOS", "yaw_deg": 40.0, "pitch_deg": -25.0},
    )
    assert t.status_code == 200
    assert t.json()["intervention"]["action"] == "IOS_SCREEN_TIME_SHIELD"
    assert t.json()["intervention"]["dynamic_island_status"] == "SHIELD_LOCKED"


def test_gyroscope_pickup_and_tilt_triggers_distraction_in_desk_lock():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={"user_id": "u3", "platform": "IOS", "focus_mode": "DESK_LOCK", "target_minutes": 45},
    )
    sid = s.json()["session_id"]

    t2 = client.post(
        "/api/v1/telemetry/gaze",
        json={
            "session_id": sid,
            "platform": "IOS",
            "yaw_deg": 0.0,
            "pitch_deg": 0.0,
            "gyro_mag_rad_s": 0.5,
            "tilt_delta_deg": 32.0,
        },
    )
    assert t2.status_code == 200
    assert t2.json()["gaze_state"] == "DISTRACTED"
    assert t2.json()["intervention"]["action"] == "IOS_SCREEN_TIME_SHIELD"


def test_stand_gaze_and_handheld_ignore_phone_movement_and_use_yolo_eyes():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={"user_id": "u3b", "platform": "IOS", "focus_mode": "HANDHELD", "target_minutes": 45},
    )
    sid = s.json()["session_id"]

    # Phone moving violently in hand while eyes stay centered -> still FOCUSED!
    t = client.post(
        "/api/v1/telemetry/gaze",
        json={
            "session_id": sid,
            "platform": "IOS",
            "yaw_deg": 3.0,
            "pitch_deg": -5.0,
            "gyro_mag_rad_s": 4.5,
            "tilt_delta_deg": 40.0,
            "accel_delta_g": 0.9,
        },
    )
    assert t.status_code == 200
    assert t.json()["gaze_state"] == "FOCUSED"


def test_yolo_camera_frame_endpoint_handles_blank_frame_as_distracted():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={"user_id": "u4", "platform": "IOS", "target_minutes": 45},
    )
    sid = s.json()["session_id"]

    buf = io.BytesIO()
    Image.new("RGB", (160, 160), color=(0, 0, 0)).save(buf, format="JPEG")
    b64 = base64.b64encode(buf.getvalue()).decode("ascii")

    res = client.post(
        "/api/v1/telemetry/frame",
        json={
            "session_id": sid,
            "platform": "IOS",
            "image_base64": b64,
            "gyro_mag_rad_s": 0.1,
            "tilt_delta_deg": 2.0,
        },
    )
    assert res.status_code == 200
    body = res.json()
    assert body["face_detected"] is False
    assert "YOLO" in body["vision_detail"]
    assert body["gaze_state"] == "DISTRACTED"
    assert body["intervention"]["action"] == "IOS_SCREEN_TIME_SHIELD"


def test_desk_lock_catches_gentle_pickup_and_app_switch():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={"user_id": "u5", "platform": "IOS", "focus_mode": "DESK_LOCK", "target_minutes": 30},
    )
    assert s.status_code == 200
    sid = s.json()["session_id"]

    res = client.post(
        "/api/v1/telemetry/gaze",
        json={
            "session_id": sid,
            "platform": "IOS",
            "yaw_deg": 0.0,
            "pitch_deg": 0.0,
            "gyro_mag_rad_s": 0.3,
            "tilt_delta_deg": 13.0,
            "accel_delta_g": 0.1,
        },
    )
    assert res.status_code == 200
    assert res.json()["gaze_state"] == "DISTRACTED"

    sw = client.post(
        "/api/v1/telemetry/gaze",
        json={
            "session_id": sid,
            "platform": "IOS",
            "yaw_deg": 0.0,
            "pitch_deg": 0.0,
            "foreground_app": "APP_SWITCHED_AWAY",
        },
    )
    assert sw.status_code == 200
    assert sw.json()["gaze_state"] == "DISTRACTED"


def test_handheld_reading_whitelist_allows_books_blocks_social():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={
            "user_id": "u6",
            "platform": "IOS",
            "focus_mode": "HANDHELD",
            "allowed_reading_apps": ["com.apple.iBooks", "com.amazon.Lassen"],
        },
    )
    sid = s.json()["session_id"]

    ok = client.post(
        "/api/v1/telemetry/gaze",
        json={
            "session_id": sid,
            "platform": "IOS",
            "yaw_deg": 2.0,
            "pitch_deg": -2.0,
            "foreground_app": "com.apple.iBooks",
        },
    )
    assert ok.status_code == 200
    assert ok.json()["gaze_state"] == "FOCUSED"

    bad = client.post(
        "/api/v1/telemetry/gaze",
        json={
            "session_id": sid,
            "platform": "IOS",
            "yaw_deg": 2.0,
            "pitch_deg": -2.0,
            "foreground_app": "com.burbn.instagram",
        },
    )
    assert bad.status_code == 200
    assert bad.json()["gaze_state"] == "DISTRACTED"
