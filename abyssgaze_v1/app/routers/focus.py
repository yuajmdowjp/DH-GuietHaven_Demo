from __future__ import annotations

from fastapi import APIRouter, HTTPException
from app.models.schemas import (
    FrameTelemetryRequest,
    FrameTelemetryResponse,
    GazeState,
    GazeTelemetryRequest,
    GazeTelemetryResponse,
    SessionStartRequest,
    SessionStartResponse,
    SessionSummaryResponse,
    UnlockChallengeRequest,
    UnlockChallengeResponse,
)
from app.services.gaze_analyzer import analyze_gaze_metrics
from app.services.intervention_engine import build_intervention_command
from app.services.session_store import session_store
from app.services.vision_cv import analyze_camera_frame

router = APIRouter(prefix="/api/v1", tags=["AbyssGaze"])


@router.post("/sessions/start", response_model=SessionStartResponse)
def start_session(req: SessionStartRequest) -> SessionStartResponse:
    rec = session_store.create(req)
    return SessionStartResponse(
        session_id=rec["session_id"],
        platform=rec["platform"],
        focus_mode=rec["focus_mode"],
        unlock_gaze_seconds=rec["unlock_gaze_seconds"],
    )


@router.post("/telemetry/gaze", response_model=GazeTelemetryResponse)
def ingest_gaze_telemetry(req: GazeTelemetryRequest) -> GazeTelemetryResponse:
    rec = session_store.get(req.session_id)
    if not rec:
        raise HTTPException(status_code=404, detail="找不到指定的專注場次")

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
def ingest_camera_frame(req: FrameTelemetryRequest) -> FrameTelemetryResponse:
    rec = session_store.get(req.session_id)
    if not rec:
        raise HTTPException(status_code=404, detail="找不到指定的專注場次")

    try:
        vision = analyze_camera_frame(req.image_base64)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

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
def verify_gaze_unlock(req: UnlockChallengeRequest) -> UnlockChallengeResponse:
    rec = session_store.get(req.session_id)
    if not rec:
        raise HTTPException(status_code=404, detail="找不到指定的專注場次")

    required = rec["unlock_gaze_seconds"]
    if not req.arkit_or_mediapipe_verified:
        return UnlockChallengeResponse(
            unlocked=False,
            remaining_seconds=required,
            message="未通過端側視線活體檢核，封鎖維持中。",
        )

    if req.sustained_gaze_seconds >= required:
        rec["locked"] = False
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
def get_session_summary(session_id: str) -> SessionSummaryResponse:
    rec = session_store.get(session_id)
    if not rec:
        raise HTTPException(status_code=404, detail="找不到指定的專注場次")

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
