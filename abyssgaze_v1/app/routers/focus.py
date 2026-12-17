from __future__ import annotations

import asyncio
import re
import sqlite3
from typing import Annotated, Callable, Dict, List, Optional, Tuple, TypeVar
from fastapi import (
    APIRouter,
    Header,
    HTTPException,
    Path,
    Request,
    Response,
    WebSocket,
    WebSocketDisconnect,
)
from starlette.concurrency import run_in_threadpool
from app.models.schemas import (
    CoFocusRoomResponse,
    FrameTelemetryRequest,
    FrameTelemetryResponse,
    GazeState,
    GazeTelemetryRequest,
    GazeTelemetryResponse,
    RoomCheerRequest,
    RoomCheerResponse,
    RoomCreateRequest,
    RoomHeartbeatRequest,
    RoomJoinRequest,
    RoomNudgeRequest,
    RoomNudgeResponse,
    RoomSyncStartRequest,
    SessionStartRequest,
    SessionStartResponse,
    SessionSummaryResponse,
    UnlockChallengeRequest,
    UnlockChallengeResponse,
)
from app.services.gaze_analyzer import analyze_gaze_metrics
from app.services.intervention_engine import build_intervention_command
from app.services.security import (
    BoundedSlidingRateLimiter,
    extract_bearer_token,
    is_allowed_ws_origin,
    resolve_client_host,
)
from app.services.session_store import session_store
from app.services.vision_cv import InferenceBusyError, analyze_camera_frame

router = APIRouter(prefix="/api/v1", tags=["AbyssGaze"])

_T = TypeVar("_T")


def _run_db_sync(fn: Callable[..., _T], *args, **kwargs) -> _T:
    try:
        return fn(*args, **kwargs)
    except sqlite3.OperationalError as exc:
        raise HTTPException(status_code=503, detail="資料庫暫時忙碌中，請稍後再試") from exc


async def _run_db_async(fn: Callable[..., _T], *args, **kwargs) -> _T:
    try:
        return await run_in_threadpool(fn, *args, **kwargs)
    except sqlite3.OperationalError as exc:
        raise HTTPException(status_code=503, detail="資料庫暫時忙碌中，請稍後再試") from exc


def _require_session_record(
    session_id: str,
    authorization: Optional[str],
    *,
    require_active: bool = True,
) -> Dict:
    token = extract_bearer_token(authorization)
    status, rec = _run_db_sync(
        session_store.verify_session,
        session_id,
        token,
        require_active=require_active,
    )
    if status == "expired":
        raise HTTPException(status_code=403, detail="專注工作階段已過期，請重新建立場次")
    if status == "ended":
        raise HTTPException(status_code=409, detail="此專注工作階段已結束")
    if status != "ok" or rec is None:
        raise HTTPException(
            status_code=401,
            detail="缺少或無效的專注場次憑證",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return rec


@router.post("/sessions/start", response_model=SessionStartResponse)
def start_session(req: SessionStartRequest, response: Response) -> SessionStartResponse:
    response.headers["Cache-Control"] = "no-store"
    rec = _run_db_sync(session_store.create, req)
    return SessionStartResponse(
        session_id=rec["session_id"],
        session_token=rec["session_token"],
        platform=rec["platform"],
        focus_mode=rec["focus_mode"],
        unlock_gaze_seconds=rec["unlock_gaze_seconds"],
    )


@router.post("/telemetry/gaze", response_model=GazeTelemetryResponse)
def ingest_gaze_telemetry(
    req: GazeTelemetryRequest,
    authorization: Optional[str] = Header(default=None),
) -> GazeTelemetryResponse:
    rec = _require_session_record(req.session_id, authorization, require_active=True)

    gaze_state, focus_score, oppression_lv, reason = analyze_gaze_metrics(
        yaw_deg=req.yaw_deg,
        pitch_deg=req.pitch_deg,
        foreground_app=req.foreground_app,
        blocked_apps=rec["blocked_apps"],
        gyro_mag_rad_s=req.gyro_mag_rad_s,
        tilt_delta_deg=req.tilt_delta_deg,
        accel_delta_g=req.accel_delta_g,
        focus_mode=rec["focus_mode"],
        allowed_reading_apps=rec["allowed_reading_apps"],
    )

    rec["frames"] += 1
    rec["score_sum"] += focus_score
    if gaze_state == GazeState.DISTRACTED:
        rec["distraction_count"] += 1
        rec["locked"] = True
    _run_db_sync(session_store.save_metrics, rec)

    cmd = build_intervention_command(
        platform=req.platform,
        gaze_state=gaze_state,
        unlock_seconds=rec["unlock_gaze_seconds"],
        reason=reason,
    )

    return GazeTelemetryResponse(
        session_id=req.session_id,
        gaze_state=gaze_state,
        focus_score=focus_score,
        oppression_level=oppression_lv,
        intervention=cmd,
    )


@router.post("/telemetry/frame", response_model=FrameTelemetryResponse)
def ingest_camera_frame(
    req: FrameTelemetryRequest,
    authorization: Optional[str] = Header(default=None),
) -> FrameTelemetryResponse:
    rec = _require_session_record(req.session_id, authorization, require_active=True)

    try:
        vision = analyze_camera_frame(req.image_base64)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except InferenceBusyError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc

    gaze_state, focus_score, oppression_lv, reason = analyze_gaze_metrics(
        yaw_deg=vision.yaw_deg,
        pitch_deg=vision.pitch_deg,
        foreground_app=req.foreground_app,
        blocked_apps=rec["blocked_apps"],
        gyro_mag_rad_s=req.gyro_mag_rad_s,
        tilt_delta_deg=req.tilt_delta_deg,
        face_detected=vision.face_detected,
        accel_delta_g=req.accel_delta_g,
        focus_mode=rec["focus_mode"],
        allowed_reading_apps=rec["allowed_reading_apps"],
        eye_count=vision.eye_count,
    )

    rec["frames"] += 1
    rec["score_sum"] += focus_score
    if gaze_state == GazeState.DISTRACTED:
        rec["distraction_count"] += 1
        rec["locked"] = True
    _run_db_sync(session_store.save_metrics, rec)

    cmd = build_intervention_command(
        platform=req.platform,
        gaze_state=gaze_state,
        unlock_seconds=rec["unlock_gaze_seconds"],
        reason=reason,
    )

    return FrameTelemetryResponse(
        session_id=req.session_id,
        gaze_state=gaze_state,
        focus_score=focus_score,
        oppression_level=oppression_lv,
        intervention=cmd,
        face_detected=vision.face_detected,
        eye_count=vision.eye_count,
        estimated_yaw_deg=vision.yaw_deg,
        estimated_pitch_deg=vision.pitch_deg,
        vision_detail=vision.detail,
    )


@router.post("/intervention/unlock", response_model=UnlockChallengeResponse)
def verify_gaze_unlock(
    req: UnlockChallengeRequest,
    authorization: Optional[str] = Header(default=None),
) -> UnlockChallengeResponse:
    rec = _require_session_record(req.session_id, authorization, require_active=True)

    required = rec["unlock_gaze_seconds"]
    if not req.arkit_or_mediapipe_verified:
        return UnlockChallengeResponse(
            unlocked=False,
            remaining_seconds=required,
            message="未通過端側視線活體檢核，封鎖維持中。",
        )

    if req.sustained_gaze_seconds >= required:
        rec["locked"] = False
        _run_db_sync(session_store.save_metrics, rec)
        return UnlockChallengeResponse(
            unlocked=True,
            remaining_seconds=0.0,
            message=f"已連續注視螢幕滿 {required:.1f} 秒，解除封鎖。",
        )

    rem = round(required - req.sustained_gaze_seconds, 2)
    return UnlockChallengeResponse(
        unlocked=False,
        remaining_seconds=rem,
        message=f"注視時間不足，尚需持續注視 {rem:.1f} 秒。",
    )


@router.get("/sessions/{session_id}/summary", response_model=SessionSummaryResponse)
def get_session_summary(
    session_id: str,
    response: Response,
    authorization: Optional[str] = Header(default=None),
) -> SessionSummaryResponse:
    response.headers["Cache-Control"] = "no-store"
    rec = _require_session_record(session_id, authorization, require_active=False)

    avg = round(rec["score_sum"] / rec["frames"], 1) if rec["frames"] > 0 else 100.0
    return SessionSummaryResponse(
        session_id=rec["session_id"],
        user_id=rec["user_id"],
        platform=rec["platform"],
        status=rec["status"],
        total_telemetry_frames=rec["frames"],
        distraction_count=rec["distraction_count"],
        locked=rec["locked"],
        average_focus_score=avg,
    )


@router.post("/sessions/{session_id}/end", response_model=SessionSummaryResponse)
def end_session_endpoint(
    session_id: str,
    response: Response,
    authorization: Optional[str] = Header(default=None),
) -> SessionSummaryResponse:
    response.headers["Cache-Control"] = "no-store"
    rec = _require_session_record(session_id, authorization, require_active=False)
    ended = _run_db_sync(session_store.end_session, rec["session_id"]) or rec
    avg = round(ended["score_sum"] / ended["frames"], 1) if ended["frames"] > 0 else 100.0
    return SessionSummaryResponse(
        session_id=ended["session_id"],
        user_id=ended["user_id"],
        platform=ended["platform"],
        status=ended["status"],
        total_telemetry_frames=ended["frames"],
        distraction_count=ended["distraction_count"],
        locked=ended["locked"],
        average_focus_score=avg,
    )


# MARK: - P2 Peer Gaze Co-Focus Rooms (REST + WebSocket Broadcast)

MAX_WS_PER_ROOM = 16
MAX_WS_GLOBAL = 256
_WS_SEND_TIMEOUT_SEC = 2.0

_room_sockets: Dict[str, List[Tuple[WebSocket, str]]] = {}
_join_fail_limiter = BoundedSlidingRateLimiter(max_keys=4096, window_seconds=60.0, max_events=20)
_room_create_limiter = BoundedSlidingRateLimiter(max_keys=4096, window_seconds=60.0, max_events=20)
_room_auth_fail_limiter = BoundedSlidingRateLimiter(max_keys=4096, window_seconds=60.0, max_events=30)

_ROOM_CODE_PATTERN = re.compile(r"^[0-9]{4}$")
ValidatedRoomCode = Annotated[
    str,
    Path(
        pattern=r"^[0-9]{4}$",
        min_length=4,
        max_length=4,
        description="Strict 4-digit numeric room code",
    ),
]


async def _require_room_member(
    room_code: str,
    authorization: Optional[str],
    client_host: str,
) -> str:
    if _room_auth_fail_limiter.is_limited(client_host):
        raise HTTPException(status_code=429, detail="驗證失敗次數過多，請稍後再試")
    token = extract_bearer_token(authorization)
    member_id = await _run_db_async(session_store.authenticate_room_member, room_code, token)
    if not member_id:
        _room_auth_fail_limiter.record(client_host)
        raise HTTPException(
            status_code=401,
            detail="缺少或無效的自習室成員憑證",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return member_id


def _remove_room_socket(room_code: str, websocket: WebSocket) -> bool:
    entries = _room_sockets.get(room_code)
    if not entries:
        return False
    remaining = [(ws, mid) for ws, mid in entries if ws is not websocket]
    if remaining:
        _room_sockets[room_code] = remaining
    else:
        _room_sockets.pop(room_code, None)
    return len(remaining) < len(entries)


def _member_has_active_ws(room_code: str, member_id: str) -> bool:
    return any(mid == member_id for _, mid in _room_sockets.get(room_code, []))


async def _broadcast_room(room_code: str, snapshot: CoFocusRoomResponse) -> None:
    entries = list(_room_sockets.get(room_code, []))
    if not entries:
        return
    # Never broadcast an individual member_token to peers
    safe_snapshot = snapshot.model_copy(update={"member_token": None, "joined_member_id": None})
    payload = safe_snapshot.model_dump()

    async def _send_one(ws: WebSocket) -> Optional[WebSocket]:
        try:
            await asyncio.wait_for(ws.send_json(payload), timeout=_WS_SEND_TIMEOUT_SEC)
            return None
        except Exception:
            return ws

    results = await asyncio.gather(*(_send_one(ws) for ws, _ in entries), return_exceptions=False)
    for dead_ws in results:
        if dead_ws is not None:
            _remove_room_socket(room_code, dead_ws)


@router.post("/rooms/create", response_model=CoFocusRoomResponse)
async def create_cofocus_room(
    req: RoomCreateRequest,
    request: Request,
    response: Response,
) -> CoFocusRoomResponse:
    response.headers["Cache-Control"] = "no-store"
    client_host = resolve_client_host(request)
    if _room_create_limiter.is_limited(client_host):
        raise HTTPException(status_code=429, detail="建立自習室過於頻繁，請稍後再試")
    _room_create_limiter.record(client_host)
    try:
        return await _run_db_async(
            session_store.create_room,
            host_name=req.host_name,
            room_title=req.room_title,
            target_minutes=req.target_minutes,
            equipped_iris_id=req.equipped_iris_id,
            task_title=req.task_title,
            host_focus_mode=req.host_focus_mode,
        )
    except RuntimeError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc


@router.post("/rooms/{room_code}/join", response_model=CoFocusRoomResponse)
async def join_cofocus_room(
    room_code: ValidatedRoomCode,
    req: RoomJoinRequest,
    request: Request,
    response: Response,
) -> CoFocusRoomResponse:
    response.headers["Cache-Control"] = "no-store"
    client_host = resolve_client_host(request)
    # Isolate unknown ASGI client tuples per targeted room so missing metadata cannot globally collapse all joins
    rate_key = f"unknown:{room_code}" if client_host == "unknown" else client_host
    if _join_fail_limiter.is_limited(rate_key):
        raise HTTPException(status_code=429, detail="嘗試加入錯誤房號過於頻繁，請稍後再試")

    try:
        room = await _run_db_async(
            session_store.join_room,
            room_code=room_code,
            display_name=req.display_name,
            equipped_iris_id=req.equipped_iris_id,
            focus_mode=req.focus_mode,
        )
    except ValueError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    if not room:
        _join_fail_limiter.record(rate_key)
        raise HTTPException(status_code=404, detail="找不到此自習室房號")
    await _broadcast_room(room_code, room)
    return room


@router.post("/rooms/{room_code}/start", response_model=CoFocusRoomResponse)
async def start_cofocus_room_sync(
    room_code: ValidatedRoomCode,
    req: RoomSyncStartRequest,
    request: Request,
    response: Response,
    authorization: Optional[str] = Header(default=None),
) -> CoFocusRoomResponse:
    response.headers["Cache-Control"] = "no-store"
    caller_member_id = await _require_room_member(room_code, authorization, resolve_client_host(request))
    if req.host_member_id and req.host_member_id != caller_member_id:
        raise HTTPException(status_code=403, detail="請求成員識別碼與驗證憑證不符")
    try:
        room = await _run_db_async(
            session_store.start_room_sync,
            room_code=room_code,
            host_member_id=caller_member_id,
        )
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    if not room:
        raise HTTPException(status_code=404, detail="找不到此自習室房號")
    await _broadcast_room(room_code, room)
    return room


@router.post("/rooms/{room_code}/heartbeat", response_model=CoFocusRoomResponse)
async def heartbeat_cofocus_room(
    room_code: ValidatedRoomCode,
    req: RoomHeartbeatRequest,
    request: Request,
    response: Response,
    authorization: Optional[str] = Header(default=None),
) -> CoFocusRoomResponse:
    response.headers["Cache-Control"] = "no-store"
    caller_member_id = await _require_room_member(room_code, authorization, resolve_client_host(request))
    if req.member_id and req.member_id != caller_member_id:
        raise HTTPException(status_code=403, detail="請求成員識別碼與驗證憑證不符")

    try:
        room = await _run_db_async(
            session_store.update_member_heartbeat,
            room_code=room_code,
            member_id=caller_member_id,
            mood=req.mood,
            focus_score=req.focus_score,
            anger_level=req.anger_level,
            is_petting=req.is_petting,
            distracted_sec=req.distracted_sec,
            equipped_iris_id=req.equipped_iris_id,
            focus_mode=req.focus_mode,
            camera_enabled=req.camera_enabled,
            camera_frame_base64=req.camera_frame_base64,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    if not room:
        raise HTTPException(status_code=404, detail="房間或成員不存在")
    await _broadcast_room(room_code, room)
    return room


@router.post("/rooms/{room_code}/leave")
async def leave_cofocus_room(
    room_code: ValidatedRoomCode,
    request: Request,
    authorization: Optional[str] = Header(default=None),
) -> dict:
    caller_member_id = await _require_room_member(room_code, authorization, resolve_client_host(request))
    left, updated_room = await _run_db_async(session_store.leave_room, room_code, caller_member_id)
    if not left:
        raise HTTPException(status_code=404, detail="找不到房間或成員")
    if updated_room:
        await _broadcast_room(room_code, updated_room)
    return {"left": True, "room_code": room_code}


@router.post("/rooms/{room_code}/nudge", response_model=RoomNudgeResponse)
async def nudge_cofocus_member(
    room_code: ValidatedRoomCode,
    req: RoomNudgeRequest,
    request: Request,
    authorization: Optional[str] = Header(default=None),
) -> RoomNudgeResponse:
    caller_member_id = await _require_room_member(room_code, authorization, resolve_client_host(request))
    if req.from_member_id and req.from_member_id != caller_member_id:
        raise HTTPException(status_code=403, detail="請求發送者識別碼與驗證憑證不符")

    sender_name = await _run_db_async(
        session_store.nudge_member,
        room_code=room_code,
        from_member_id=caller_member_id,
        target_member_id=req.target_member_id,
    )
    if not sender_name:
        raise HTTPException(status_code=404, detail="找不到房間或隊友")
    snapshot = await _run_db_async(session_store.get_room, room_code)
    if snapshot:
        await _broadcast_room(room_code, snapshot)
    return RoomNudgeResponse(delivered=True, message=f"已代替「{sender_name}」送出震動催促！")


@router.post("/rooms/{room_code}/cheer", response_model=RoomCheerResponse)
async def cheer_cofocus_member(
    room_code: ValidatedRoomCode,
    req: RoomCheerRequest,
    request: Request,
    authorization: Optional[str] = Header(default=None),
) -> RoomCheerResponse:
    caller_member_id = await _require_room_member(room_code, authorization, resolve_client_host(request))
    if req.from_member_id and req.from_member_id != caller_member_id:
        raise HTTPException(status_code=403, detail="請求發送者識別碼與驗證憑證不符")

    res = await _run_db_async(
        session_store.cheer_member,
        room_code=room_code,
        from_member_id=caller_member_id,
        target_member_id=req.target_member_id,
    )
    if not res:
        raise HTTPException(status_code=404, detail="找不到房間或隊友")
    sender_name, next_count = res
    snapshot = await _run_db_async(session_store.get_room, room_code)
    if snapshot:
        await _broadcast_room(room_code, snapshot)
    return RoomCheerResponse(
        delivered=True,
        message=f"已悄悄替「{sender_name}」送出喝水比讚鼓勵 {req.reaction_emoji}",
        target_cheers_count=next_count,
    )


@router.get("/rooms/{room_code}", response_model=CoFocusRoomResponse)
async def get_cofocus_room(
    room_code: ValidatedRoomCode,
    request: Request,
    response: Response,
    authorization: Optional[str] = Header(default=None),
) -> CoFocusRoomResponse:
    response.headers["Cache-Control"] = "no-store"
    await _require_room_member(room_code, authorization, resolve_client_host(request))
    room = await _run_db_async(session_store.get_room, room_code)
    if not room:
        raise HTTPException(status_code=404, detail="找不到此自習室房號")
    return room


@router.websocket("/ws/rooms/{room_code}")
async def cofocus_room_websocket(websocket: WebSocket, room_code: str) -> None:
    if not _ROOM_CODE_PATTERN.fullmatch(room_code):
        await websocket.close(code=1008)
        return

    origin = websocket.headers.get("origin")
    if not is_allowed_ws_origin(origin):
        await websocket.close(code=1008)
        return

    client_host = websocket.client.host if websocket.client and websocket.client.host else "unknown"
    if _room_auth_fail_limiter.is_limited(client_host):
        await websocket.close(code=1008)
        return

    token = extract_bearer_token(websocket.headers.get("authorization"))
    member_id = await _run_db_async(session_store.authenticate_room_member, room_code, token)
    if not member_id:
        _room_auth_fail_limiter.record(client_host)
        await websocket.close(code=1008)
        return

    total_sockets = sum(len(v) for v in _room_sockets.values())
    room_entries = _room_sockets.get(room_code, [])
    if len(room_entries) >= MAX_WS_PER_ROOM or total_sockets >= MAX_WS_GLOBAL:
        await websocket.close(code=1013)
        return

    await websocket.accept()
    _room_sockets.setdefault(room_code, []).append((websocket, member_id))
    try:
        snapshot = await _run_db_async(session_store.get_room, room_code)
        if not snapshot:
            await websocket.close(code=1008)
            return
        safe_snapshot = snapshot.model_copy(update={"member_token": None, "joined_member_id": None})
        await asyncio.wait_for(websocket.send_json(safe_snapshot.model_dump()), timeout=_WS_SEND_TIMEOUT_SEC)
        while True:
            await websocket.receive()
    except (WebSocketDisconnect, Exception):
        pass
    finally:
        _remove_room_socket(room_code, websocket)
        if not _member_has_active_ws(room_code, member_id):
            updated = await _run_db_async(session_store.clear_member_camera, room_code, member_id)
            if updated:
                await _broadcast_room(room_code, updated)
