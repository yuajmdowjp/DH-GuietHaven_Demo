import base64
import io
import sqlite3
import time
from datetime import timedelta
from PIL import Image
from fastapi.testclient import TestClient
from app.main import app
from app.routers import focus as focus_router
from app.services.session_store import session_store, _utc_now, _utc_now_iso

client = TestClient(app)


def _tiny_jpeg_b64(width: int = 32, height: int = 32) -> str:
    buf = io.BytesIO()
    Image.new("RGB", (width, height), color=(24, 24, 24)).save(buf, format="JPEG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def _tiny_png_b64(width: int = 32, height: int = 32) -> str:
    buf = io.BytesIO()
    Image.new("RGB", (width, height), color=(12, 34, 56)).save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def _auth_headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_android_interception_and_5s_gaze_unlock():
    session_store.clear()
    s = client.post(
        "/api/v1/sessions/start",
        json={"user_id": "u1", "platform": "ANDROID", "target_minutes": 30},
    )
    assert s.status_code == 200
    assert s.headers.get("cache-control") == "no-store"
    sid = s.json()["session_id"]
    token = s.json()["session_token"]
    assert len(token) >= 24

    t = client.post(
        "/api/v1/telemetry/gaze",
        headers=_auth_headers(token),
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
        headers=_auth_headers(token),
        json={"session_id": sid, "sustained_gaze_seconds": 3.2, "arkit_or_mediapipe_verified": True},
    )
    assert u1.json()["unlocked"] is False

    u2 = client.post(
        "/api/v1/intervention/unlock",
        headers=_auth_headers(token),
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
    token = s.json()["session_token"]
    t = client.post(
        "/api/v1/telemetry/gaze",
        headers=_auth_headers(token),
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
    token = s.json()["session_token"]

    t2 = client.post(
        "/api/v1/telemetry/gaze",
        headers=_auth_headers(token),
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
    token = s.json()["session_token"]

    # Phone moving violently in hand while eyes stay centered -> still FOCUSED!
    t = client.post(
        "/api/v1/telemetry/gaze",
        headers=_auth_headers(token),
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
    token = s.json()["session_token"]

    res = client.post(
        "/api/v1/telemetry/frame",
        headers=_auth_headers(token),
        json={
            "session_id": sid,
            "platform": "IOS",
            "image_base64": _tiny_jpeg_b64(160, 160),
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
    token = s.json()["session_token"]

    res = client.post(
        "/api/v1/telemetry/gaze",
        headers=_auth_headers(token),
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
        headers=_auth_headers(token),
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
    token = s.json()["session_token"]

    ok = client.post(
        "/api/v1/telemetry/gaze",
        headers=_auth_headers(token),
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
        headers=_auth_headers(token),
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


def test_sqlite_persistence_survives_store_reload(tmp_path):
    from app.models.schemas import SessionStartRequest
    from app.services.session_store import SessionStore

    db_file = str(tmp_path / "test_persist.db")
    store1 = SessionStore(db_path=db_file)
    created = store1.create(SessionStartRequest(user_id="persist_user"))
    sid = created["session_id"]
    created["frames"] = 12
    created["score_sum"] = 1140
    created["distraction_count"] = 1
    created["locked"] = True
    store1.save_metrics(created)

    store2 = SessionStore(db_path=db_file)
    reloaded = store2.get(sid)
    assert reloaded is not None
    assert reloaded["user_id"] == "persist_user"
    assert reloaded["frames"] == 12
    assert reloaded["score_sum"] == 1140
    assert reloaded["distraction_count"] == 1
    assert reloaded["locked"] is True


def test_p2_cofocus_room_create_join_heartbeat_and_nudge():
    session_store.clear()
    focus_router._join_fail_limiter.clear()
    focus_router._room_create_limiter.clear()
    focus_router._room_auth_fail_limiter.clear()
    c = client.post(
        "/api/v1/rooms/create",
        json={
            "host_name": "我",
            "room_title": "深夜衝刺自習室",
            "target_minutes": 60,
            "equipped_iris_id": "cosmic_nebula",
        },
    )
    assert c.status_code == 200
    room = c.json()
    code = room["room_code"]
    host_id = room["host_member_id"]
    host_token = room["member_token"]
    assert host_token
    assert len(code) == 4
    assert len(room["members"]) == 1

    j = client.post(
        f"/api/v1/rooms/{code}/join",
        json={"display_name": "小宇", "equipped_iris_id": "classic_amber"},
    )
    assert j.status_code == 200
    peer_id = j.json()["joined_member_id"]
    peer_token = j.json()["member_token"]
    assert peer_id is not None
    assert peer_token is not None and peer_token != host_token
    assert len(j.json()["members"]) == 2

    hb = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(peer_token),
        json={
            "member_id": peer_id,
            "mood": "ANGRY",
            "focus_score": 45,
            "anger_level": 3,
            "is_petting": True,
            "distracted_sec": 9,
        },
    )
    assert hb.status_code == 200
    assert hb.json()["member_token"] is None
    peer = [m for m in hb.json()["members"] if m["member_id"] == peer_id][0]
    assert peer["mood"] == "ANGRY"
    assert peer["is_petting"] is True
    assert peer["distracted_sec"] == 9

    nd = client.post(
        f"/api/v1/rooms/{code}/nudge",
        headers=_auth_headers(host_token),
        json={"from_member_id": host_id, "target_member_id": peer_id},
    )
    assert nd.status_code == 200
    assert nd.json()["delivered"] is True

    # Teammate picks up nudge and enables ephemeral pupil camera feed (validated JPEG)
    valid_cam_b64 = _tiny_jpeg_b64(32, 32)
    hb2 = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(peer_token),
        json={
            "member_id": peer_id,
            "mood": "IDLE",
            "focus_score": 100,
            "camera_enabled": True,
            "camera_frame_base64": valid_cam_b64,
        },
    )
    assert hb2.status_code == 200
    peer2 = [m for m in hb2.json()["members"] if m["member_id"] == peer_id][0]
    assert peer2["pending_nudge_from"] == "我"
    assert peer2["camera_enabled"] is True
    assert peer2["camera_frame_base64"] == valid_cam_b64

    # Disabling camera immediately purges ephemeral frame from memory
    hb3 = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(peer_token),
        json={"member_id": peer_id, "camera_enabled": False},
    )
    assert hb3.status_code == 200
    peer3 = [m for m in hb3.json()["members"] if m["member_id"] == peer_id][0]
    assert peer3["camera_enabled"] is False
    assert peer3["camera_frame_base64"] is None

    # Leaving room removes member and purges camera frame
    lv = client.post(f"/api/v1/rooms/{code}/leave", headers=_auth_headers(peer_token))
    assert lv.status_code == 200
    assert lv.json()["left"] is True


def test_eight_member_room_capacity_and_positive_cheer():
    session_store.clear()
    focus_router._join_fail_limiter.clear()
    focus_router._room_create_limiter.clear()
    focus_router._room_auth_fail_limiter.clear()
    res = client.post(
        "/api/v1/rooms/create",
        json={"host_name": "房主小嵐", "room_title": "八人衝刺房", "target_minutes": 45},
    )
    assert res.status_code == 200
    code = res.json()["room_code"]
    host_id = res.json()["host_member_id"]
    host_token = res.json()["member_token"]

    joined = []
    for idx in range(7):
        jn = client.post(
            f"/api/v1/rooms/{code}/join",
            json={"display_name": f"戰友{idx + 1}", "equipped_iris_id": "classic_amber"},
        )
        assert jn.status_code == 200
        assert len(jn.json()["members"]) == idx + 2
        joined.append((jn.json()["joined_member_id"], jn.json()["member_token"]))

    # 9th member exceeds MAX_ROOM_MEMBERS = 8 and gets HTTP 409
    overflow = client.post(
        f"/api/v1/rooms/{code}/join",
        json={"display_name": "第九人", "equipped_iris_id": "classic_amber"},
    )
    assert overflow.status_code == 409

    # Positive silent cheer increments target cheers_count and queues pending_cheer_from
    target_id, target_token = joined[0]
    cheer = client.post(
        f"/api/v1/rooms/{code}/cheer",
        headers=_auth_headers(host_token),
        json={"from_member_id": host_id, "target_member_id": target_id, "reaction_emoji": "❤️"},
    )
    assert cheer.status_code == 200
    cheer_data = cheer.json()
    assert cheer_data["delivered"] is True
    assert cheer_data["target_cheers_count"] == 1

    hb1 = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(target_token),
        json={"member_id": target_id, "mood": "IDLE", "focus_score": 98},
    )
    assert hb1.status_code == 200
    target_member = [m for m in hb1.json()["members"] if m["member_id"] == target_id][0]
    assert target_member["cheers_count"] == 1
    assert target_member["pending_cheer_from"] == "房主小嵐"

    # Next heartbeat confirms pending_cheer_from was consumed once
    hb2 = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(target_token),
        json={"member_id": target_id, "mood": "IDLE", "focus_score": 99},
    )
    target_after = [m for m in hb2.json()["members"] if m["member_id"] == target_id][0]
    assert target_after["cheers_count"] == 1
    assert target_after["pending_cheer_from"] is None


def test_room_code_strictly_requires_four_digits_and_rejects_symbols():
    session_store.clear()
    focus_router._join_fail_limiter.clear()
    focus_router._room_create_limiter.clear()
    focus_router._room_auth_fail_limiter.clear()
    for bad_code in ["123", "12345", "ABCD", "84@2", "849!"]:
        bad_join = client.post(
            f"/api/v1/rooms/{bad_code}/join",
            json={"display_name": "tester", "equipped_iris_id": "classic_amber"},
        )
        assert bad_join.status_code == 422
        bad_get = client.get(f"/api/v1/rooms/{bad_code}")
        assert bad_get.status_code == 422

    created = client.post("/api/v1/rooms/create", json={"host_name": "房主"})
    assert created.status_code == 200
    assert created.json()["room_code"].isdigit()
    assert len(created.json()["room_code"]) == 4


def test_cofocus_synced_start_and_member_focus_mode_propagation():
    session_store.clear()
    focus_router._join_fail_limiter.clear()
    focus_router._room_create_limiter.clear()
    focus_router._room_auth_fail_limiter.clear()
    cr = client.post(
        "/api/v1/rooms/create",
        json={
            "host_name": "小嵐",
            "room_title": "同步衝刺房",
            "task_title": "線代第四章",
            "target_minutes": 45,
            "host_focus_mode": "STAND_GAZE",
        },
    )
    assert cr.status_code == 200
    room = cr.json()
    code = room["room_code"]
    host_id = room["host_member_id"]
    host_token = room["member_token"]
    assert room["session_status"] == "WAITING"
    assert room["started_at"] is None
    assert room["task_title"] == "線代第四章"
    assert room["members"][0]["focus_mode"] == "STAND_GAZE"

    jn = client.post(
        f"/api/v1/rooms/{code}/join",
        json={"display_name": "阿霖", "focus_mode": "HANDHELD"},
    )
    assert jn.status_code == 200
    peer_id = jn.json()["joined_member_id"]
    peer_token = jn.json()["member_token"]
    assert jn.json()["target_minutes"] == 45
    peer_obj = [m for m in jn.json()["members"] if m["member_id"] == peer_id][0]
    assert peer_obj["focus_mode"] == "HANDHELD"

    # Non-host cannot trigger synced room start even by replaying host_member_id from snapshot
    forbidden_own = client.post(
        f"/api/v1/rooms/{code}/start",
        headers=_auth_headers(peer_token),
        json={"host_member_id": peer_id},
    )
    assert forbidden_own.status_code == 403
    forbidden_spoof = client.post(
        f"/api/v1/rooms/{code}/start",
        headers=_auth_headers(peer_token),
        json={"host_member_id": host_id},
    )
    assert forbidden_spoof.status_code == 403

    # Host triggers synchronized start -> marks room ACTIVE with UTC started_at
    started = client.post(
        f"/api/v1/rooms/{code}/start",
        headers=_auth_headers(host_token),
        json={"host_member_id": host_id},
    )
    assert started.status_code == 200
    assert started.json()["session_status"] == "ACTIVE"
    assert started.json()["started_at"] is not None
    assert started.json()["member_token"] is None

    # Desk Lock automatically keeps camera off on heartbeat
    hb = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(peer_token),
        json={
            "member_id": peer_id,
            "focus_mode": "DESK_LOCK",
            "camera_enabled": True,
        },
    )
    assert hb.status_code == 200
    updated_peer = [m for m in hb.json()["members"] if m["member_id"] == peer_id][0]
    assert updated_peer["focus_mode"] == "DESK_LOCK"
    assert updated_peer["camera_enabled"] is False


# MARK: - Security Audit Regression Tests (CF Findings #1-#13)


def test_security_cors_rejects_arbitrary_origin_and_disables_credentials():
    resp = client.options(
        "/api/v1/rooms/create",
        headers={
            "Origin": "https://attacker.example",
            "Access-Control-Request-Method": "POST",
        },
    )
    assert resp.headers.get("access-control-allow-origin") != "https://attacker.example"
    assert resp.headers.get("access-control-allow-origin") != "*"
    assert resp.headers.get("access-control-allow-credentials") is None

    ok = client.options(
        "/api/v1/rooms/create",
        headers={
            "Origin": "http://localhost:8081",
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "Authorization,Content-Type",
        },
    )
    assert ok.headers.get("access-control-allow-origin") == "http://localhost:8081"
    assert ok.headers.get("access-control-allow-credentials") is None


def test_security_session_bearer_idor_and_expiry_and_end_lifecycle():
    session_store.clear()
    s1 = client.post("/api/v1/sessions/start", json={"user_id": "victim"})
    assert s1.status_code == 200
    sid = s1.json()["session_id"]
    token1 = s1.json()["session_token"]

    s2 = client.post("/api/v1/sessions/start", json={"user_id": "other"})
    token2 = s2.json()["session_token"]

    # Missing or cross-user bearer token returns uniform 401
    assert client.get(f"/api/v1/sessions/{sid}/summary").status_code == 401
    assert client.get(f"/api/v1/sessions/{sid}/summary", headers=_auth_headers(token2)).status_code == 401
    assert (
        client.post(
            "/api/v1/telemetry/gaze",
            headers=_auth_headers(token2),
            json={"session_id": sid, "yaw_deg": 40.0, "pitch_deg": -20.0},
        ).status_code
        == 401
    )
    assert (
        client.post(
            "/api/v1/intervention/unlock",
            headers=_auth_headers(token2),
            json={"session_id": sid, "sustained_gaze_seconds": 10.0},
        ).status_code
        == 401
    )

    # Valid owner can read summary and end session; ended sessions reject further telemetry
    assert client.get(f"/api/v1/sessions/{sid}/summary", headers=_auth_headers(token1)).status_code == 200
    ended = client.post(f"/api/v1/sessions/{sid}/end", headers=_auth_headers(token1))
    assert ended.status_code == 200
    assert ended.json()["status"] == "ENDED"
    assert (
        client.post(
            "/api/v1/telemetry/gaze",
            headers=_auth_headers(token1),
            json={"session_id": sid, "yaw_deg": 0.0, "pitch_deg": 0.0},
        ).status_code
        == 409
    )

    # Expired session rejects calls cleanly
    past_iso = _utc_now_iso(_utc_now() - timedelta(minutes=5))
    with session_store._lock, session_store._connect() as conn:
        conn.execute("UPDATE sessions SET expires_at = ? WHERE session_id = ?", (past_iso, sid))
        conn.commit()
    assert client.get(f"/api/v1/sessions/{sid}/summary", headers=_auth_headers(token1)).status_code == 403


def test_security_cofocus_auth_isolation_spoofing_and_ws_origin():
    session_store.clear()
    focus_router._join_fail_limiter.clear()
    focus_router._room_create_limiter.clear()
    focus_router._room_auth_fail_limiter.clear()

    cr = client.post("/api/v1/rooms/create", json={"host_name": "HostA"})
    code = cr.json()["room_code"]
    host_id = cr.json()["host_member_id"]
    host_token = cr.json()["member_token"]

    jn = client.post(f"/api/v1/rooms/{code}/join", json={"display_name": "PeerB"})
    peer_id = jn.json()["joined_member_id"]
    peer_token = jn.json()["member_token"]

    # Unauthenticated GET /rooms/{code} returns 401 even for nonexistent vs active rooms (no existence oracle)
    assert client.get(f"/api/v1/rooms/{code}").status_code == 401
    assert client.get("/api/v1/rooms/0000").status_code == 401
    assert client.get(f"/api/v1/rooms/{code}", headers=_auth_headers(peer_token)).status_code == 200

    # Peer cannot spoof Host on /heartbeat, /nudge, or /cheer
    assert (
        client.post(
            f"/api/v1/rooms/{code}/heartbeat",
            headers=_auth_headers(peer_token),
            json={"member_id": host_id, "mood": "ANGRY"},
        ).status_code
        == 403
    )
    assert (
        client.post(
            f"/api/v1/rooms/{code}/nudge",
            headers=_auth_headers(peer_token),
            json={"from_member_id": host_id, "target_member_id": peer_id},
        ).status_code
        == 403
    )
    assert (
        client.post(
            f"/api/v1/rooms/{code}/cheer",
            headers=_auth_headers(peer_token),
            json={"from_member_id": host_id, "target_member_id": peer_id},
        ).status_code
        == 403
    )

    # WebSocket rejects missing auth, untrusted Origin, and nonexistent room before accept()
    for path, hdrs in [
        (f"/api/v1/ws/rooms/{code}", {}),
        ("/api/v1/ws/rooms/0000", _auth_headers(host_token)),
        (f"/api/v1/ws/rooms/{code}", {**_auth_headers(host_token), "Origin": "https://evil.example"}),
    ]:
        closed = False
        try:
            with client.websocket_connect(path, headers=hdrs):
                pass
        except Exception:
            closed = True
        assert closed is True

    # Authorized WS receives initial snapshot without member_token
    with client.websocket_connect(f"/api/v1/ws/rooms/{code}", headers=_auth_headers(host_token)) as ws:
        snap = ws.receive_json()
        assert snap["room_code"] == code
        assert snap["member_token"] is None


def test_security_camera_frame_validation_ttl_and_vision_cv_guards():
    session_store.clear()
    focus_router._join_fail_limiter.clear()
    focus_router._room_create_limiter.clear()
    focus_router._room_auth_fail_limiter.clear()

    # Non-image strings in camera_frame_base64 are rejected with HTTP 400 and never cached
    cr = client.post("/api/v1/rooms/create", json={"host_name": "HostCam", "host_focus_mode": "STAND_GAZE"})
    code = cr.json()["room_code"]
    host_token = cr.json()["member_token"]
    bad_cam = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(host_token),
        json={"camera_enabled": True, "camera_frame_base64": "ZmFrZV9wdXBpbF9qcGVn"},
    )
    assert bad_cam.status_code == 400
    assert len(session_store._live_camera_frames) == 0

    # Valid JPEG is cached, then expired cleanly after TTL
    ok_cam = client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(host_token),
        json={"camera_enabled": True, "camera_frame_base64": _tiny_jpeg_b64()},
    )
    assert ok_cam.status_code == 200
    assert len(session_store._live_camera_frames) == 1

    # Simulate stale frame > FRAME_TTL_SECONDS
    for key in list(session_store._live_camera_frames.keys()):
        b64, _, sz = session_store._live_camera_frames[key]
        session_store._live_camera_frames[key] = (b64, time.monotonic() - 20.0, sz)
    snap = client.get(f"/api/v1/rooms/{code}", headers=_auth_headers(host_token))
    assert snap.status_code == 200
    assert snap.json()["members"][0]["camera_frame_base64"] is None
    assert len(session_store._live_camera_frames) == 0

    # /telemetry/frame rejects invalid base64 / non-image / tall oversized images with 400 (not 500!)
    s = client.post("/api/v1/sessions/start", json={"user_id": "cv_tester"})
    sid = s.json()["session_id"]
    stoken = s.json()["session_token"]

    non_img = client.post(
        "/api/v1/telemetry/frame",
        headers=_auth_headers(stoken),
        json={"session_id": sid, "image_base64": base64.b64encode(b"not-an-image-bytes").decode("ascii")},
    )
    assert non_img.status_code == 400

    # Tall 480x2600 exceeds MAX_TELEMETRY_IMAGE_DIM and is cleanly rejected with 400 before YOLO
    tall_img = client.post(
        "/api/v1/telemetry/frame",
        headers=_auth_headers(stoken),
        json={"session_id": sid, "image_base64": _tiny_png_b64(480, 2600)},
    )
    assert tall_img.status_code == 400

    # Tall 480x1600 inside safe limit is resized on BOTH width & height cleanly into 480-bounded square
    from app.services.vision_cv import _decode_base64_image

    decoded_arr = _decode_base64_image(_tiny_png_b64(480, 1600))
    assert decoded_arr.shape[0] <= 480 and decoded_arr.shape[1] <= 480


def test_security_room_code_exhaustion_is_bounded(tmp_path):
    from app.services.session_store import SessionStore

    db_file = str(tmp_path / "full_rooms.db")
    store = SessionStore(db_path=db_file)
    future_exp = _utc_now_iso(_utc_now() + timedelta(hours=6))
    now_iso = _utc_now_iso()
    with store._lock, store._connect() as conn:
        conn.executemany(
            """
            INSERT INTO cofocus_rooms (
                room_code, room_title, task_title, target_minutes,
                alliance_streak_days, host_member_id, session_status, started_at, created_at, expires_at
            ) VALUES (?, 'r', '', 25, 1, 'M-1', 'WAITING', NULL, ?, ?)
            """,
            [(f"{n:04d}", now_iso, future_exp) for n in range(1000, 10000)],
        )
        conn.commit()

    raised = False
    try:
        store.create_room("H", "Title", 25, "classic_amber")
    except RuntimeError:
        raised = True
    assert raised is True


def test_security_body_size_limit_and_sqlite_operational_error_503(monkeypatch):
    oversized = "A" * (2 * 1024 * 1024 + 50)
    resp = client.post(
        "/api/v1/sessions/start",
        content=oversized,
        headers={"Content-Type": "application/json"},
    )
    assert resp.status_code == 413

    def _boom(*args, **kwargs):
        raise sqlite3.OperationalError("database is locked")

    monkeypatch.setattr(session_store, "create", _boom)
    busy = client.post("/api/v1/sessions/start", json={"user_id": "u_lock"})
    assert busy.status_code == 503


def test_security_rate_limiter_pruning_proxy_isolation_and_ws_disconnect_purge(monkeypatch):
    from starlette.requests import Request
    from app.services.security import BoundedSlidingRateLimiter, resolve_client_host

    session_store.clear()
    limiter = BoundedSlidingRateLimiter(max_keys=3, window_seconds=0.05, max_events=2)
    assert limiter.is_limited("10.0.0.1") is False
    # Clean checks must NOT insert empty keys into buckets
    assert len(limiter._buckets) == 0

    limiter.record("10.0.0.1")
    limiter.record("10.0.0.2")
    limiter.record("10.0.0.3")
    limiter.record("10.0.0.4")
    # Capacity bound evicts oldest key cleanly
    assert len(limiter._buckets) == 3
    assert "10.0.0.1" not in limiter._buckets

    time.sleep(0.06)
    assert limiter.is_limited("10.0.0.4") is False
    assert "10.0.0.4" not in limiter._buckets

    # X-Forwarded-For spoofed from untrusted proxy is ignored
    scope = {
        "type": "http",
        "method": "POST",
        "path": "/api/v1/rooms/1234/join",
        "headers": [(b"x-forwarded-for", b"198.51.100.99")],
        "client": ("203.0.113.10", 12345),
    }
    monkeypatch.delenv("ABYSSGAZE_TRUSTED_PROXY_IPS", raising=False)
    assert resolve_client_host(Request(scope)) == "203.0.113.10"

    # Trusted reverse proxy extracts rightmost untrusted client hop
    monkeypatch.setenv("ABYSSGAZE_TRUSTED_PROXY_IPS", "10.0.0.0/8")
    trusted_scope = dict(scope, client=("10.1.2.3", 12345))
    assert resolve_client_host(Request(trusted_scope)) == "198.51.100.99"

    # Abrupt WebSocket binary frame / disconnect triggers finally cleanup and purges member camera frame
    cr = client.post("/api/v1/rooms/create", json={"host_name": "HostWS", "host_focus_mode": "STAND_GAZE"})
    code = cr.json()["room_code"]
    host_token = cr.json()["member_token"]
    client.post(
        f"/api/v1/rooms/{code}/heartbeat",
        headers=_auth_headers(host_token),
        json={"camera_enabled": True, "camera_frame_base64": _tiny_jpeg_b64()},
    )
    assert len(session_store._live_camera_frames) == 1
    with client.websocket_connect(f"/api/v1/ws/rooms/{code}", headers=_auth_headers(host_token)) as ws:
        _ = ws.receive_json()
        ws.send_bytes(b"\x01\x02\x03")
    assert code not in focus_router._room_sockets
    assert len(session_store._live_camera_frames) == 0
