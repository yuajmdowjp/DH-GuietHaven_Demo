from __future__ import annotations

import base64
import binascii
import io
import threading
import zlib
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, UnidentifiedImageError
from ultralytics import YOLO


@dataclass
class VisionEstimate:
    face_detected: bool
    eye_count: int
    yaw_deg: float
    pitch_deg: float
    detail: str


_WEIGHTS_PATH = Path(__file__).resolve().parents[2] / "weights" / "yolov8n-pose.pt"
_YOLO_MODEL: YOLO | None = None
_YOLO_INIT_LOCK = threading.Lock()
_YOLO_INFERENCE_SEMAPHORE = threading.Semaphore(2)

MAX_TELEMETRY_IMAGE_BYTES = 1_000_000
MAX_TELEMETRY_IMAGE_PIXELS = 4_194_304
MAX_TELEMETRY_IMAGE_DIM = 2560
MAX_COFOCUS_FRAME_BYTES = 140_000
MAX_COFOCUS_FRAME_DIM = 512
_ALLOWED_IMAGE_FORMATS = {"JPEG", "PNG", "WEBP"}
_ALLOWED_COFOCUS_FORMATS = {"JPEG", "PNG"}

# Harden global Pillow decompression-bomb guard
Image.MAX_IMAGE_PIXELS = MAX_TELEMETRY_IMAGE_PIXELS


class InferenceBusyError(RuntimeError):
    """Raised when bounded YOLO inference slots are saturated."""


def _get_yolo_model() -> YOLO:
    global _YOLO_MODEL
    if _YOLO_MODEL is None:
        with _YOLO_INIT_LOCK:
            if _YOLO_MODEL is None:
                model_ref = str(_WEIGHTS_PATH) if _WEIGHTS_PATH.exists() else "yolov8n-pose.pt"
                _YOLO_MODEL = YOLO(model_ref)
    return _YOLO_MODEL


def _decode_and_validate_raw_base64(image_base64: str, max_bytes: int) -> bytes:
    payload = image_base64.split(",", 1)[-1].strip()
    if not payload:
        raise ValueError("影像內容不可為空")
    estimated_bytes = (len(payload) * 3) // 4
    if estimated_bytes > max_bytes + 64:
        raise ValueError(f"影像資料大小超過上限 ({max_bytes} bytes)")
    try:
        raw = base64.b64decode(payload, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise ValueError("無效的 Base64 影像編碼") from exc
    if not raw or len(raw) > max_bytes:
        raise ValueError(f"解碼後影像大小超過上限 ({max_bytes} bytes)")
    return raw


def validate_cofocus_camera_frame(frame_base64: str) -> str:
    """Validates a peer Co-Focus camera snapshot as bounded JPEG/PNG before caching/relaying."""
    payload = frame_base64.split(",", 1)[-1].strip()
    raw = _decode_and_validate_raw_base64(payload, MAX_COFOCUS_FRAME_BYTES)
    try:
        with Image.open(io.BytesIO(raw)) as img:
            if img.format not in _ALLOWED_COFOCUS_FORMATS:
                raise ValueError("共學鏡頭快照僅接受 JPEG 或 PNG 影像格式")
            w, h = img.size
            if w <= 0 or h <= 0 or w > MAX_COFOCUS_FRAME_DIM or h > MAX_COFOCUS_FRAME_DIM:
                raise ValueError(f"共學鏡頭快照尺寸不可超過 {MAX_COFOCUS_FRAME_DIM}x{MAX_COFOCUS_FRAME_DIM}")
            img.verify()
    except ValueError:
        raise
    except (
        UnidentifiedImageError,
        Image.DecompressionBombError,
        OSError,
        EOFError,
        zlib.error,
    ) as exc:
        raise ValueError("無效或毀損的共學鏡頭影像") from exc
    return payload


def _decode_base64_image(image_base64: str) -> np.ndarray:
    raw = _decode_and_validate_raw_base64(image_base64, MAX_TELEMETRY_IMAGE_BYTES)
    try:
        with Image.open(io.BytesIO(raw)) as img:
            if img.format not in _ALLOWED_IMAGE_FORMATS:
                raise ValueError("不支援的影像格式（僅限 JPEG / PNG / WEBP）")
            w, h = img.size
            if (
                w <= 0
                or h <= 0
                or w > MAX_TELEMETRY_IMAGE_DIM
                or h > MAX_TELEMETRY_IMAGE_DIM
                or (w * h) > MAX_TELEMETRY_IMAGE_PIXELS
            ):
                raise ValueError("影像像素或長寬超過安全上限")
            rgb = img.convert("RGB")
            # Cap both width and height before passing arrays to YOLO
            if rgb.width > 480 or rgb.height > 480:
                rgb.thumbnail((480, 480))
            return np.asarray(rgb)
    except ValueError:
        raise
    except (
        UnidentifiedImageError,
        Image.DecompressionBombError,
        OSError,
        EOFError,
        zlib.error,
    ) as exc:
        raise ValueError("無法解析上傳的影像檔案") from exc


def analyze_camera_frame(image_base64: str) -> VisionEstimate:
    """使用 Ultralytics YOLOv8n-Pose 偵測人臉 5 個關鍵點（鼻、雙眼、雙耳）並換算頭部 Yaw / Pitch。"""
    image_np = _decode_base64_image(image_base64)
    h, w = image_np.shape[:2]

    acquired = _YOLO_INFERENCE_SEMAPHORE.acquire(timeout=2.0)
    if not acquired:
        raise InferenceBusyError("視覺推論工作忙線中，請稍後再試")
    try:
        model = _get_yolo_model()
        results = model.predict(source=image_np, imgsz=320, conf=0.30, verbose=False)
    finally:
        _YOLO_INFERENCE_SEMAPHORE.release()

    if not results or results[0].keypoints is None or len(results[0].boxes) == 0:
        return VisionEstimate(
            face_detected=False,
            eye_count=0,
            yaw_deg=45.0,
            pitch_deg=-28.0,
            detail="YOLO 未偵測到使用者臉部（離席或大幅偏離鏡頭）",
        )

    res = results[0]
    boxes = res.boxes.xyxy.cpu().numpy()
    kpts_xy = res.keypoints.xy.cpu().numpy()
    kpts_conf = (
        res.keypoints.conf.cpu().numpy()
        if res.keypoints.conf is not None
        else np.ones((len(boxes), 17), dtype=np.float32)
    )

    # Pick largest detected person
    areas = (boxes[:, 2] - boxes[:, 0]) * (boxes[:, 3] - boxes[:, 1])
    best_idx = int(np.argmax(areas))

    xy = kpts_xy[best_idx]
    conf = kpts_conf[best_idx]

    # COCO keypoints: 0=nose, 1=left_eye, 2=right_eye, 3=left_ear, 4=right_ear
    nose_ok = conf[0] > 0.30
    leye_ok = conf[1] > 0.30
    reye_ok = conf[2] > 0.30
    lear_ok = conf[3] > 0.25
    rear_ok = conf[4] > 0.25
    eye_count = int(leye_ok) + int(reye_ok)

    if not nose_ok and eye_count == 0:
        return VisionEstimate(
            face_detected=False,
            eye_count=0,
            yaw_deg=42.0,
            pitch_deg=-26.0,
            detail="YOLO 僅見輪廓但未偵測到眼睛與鼻樑關鍵點",
        )

    # Estimate yaw_deg from facial keypoint symmetry + frame displacement
    if nose_ok and leye_ok and reye_ok:
        eye_span = max(8.0, abs(float(xy[1][0] - xy[2][0])))
        eye_mid_x = float(xy[1][0] + xy[2][0]) * 0.5
        eye_mid_y = float(xy[1][1] + xy[2][1]) * 0.5

        nose_offset_x = (float(xy[0][0]) - eye_mid_x) / eye_span
        nose_offset_y = (float(xy[0][1]) - eye_mid_y) / eye_span

        yaw_from_pose = nose_offset_x * 58.0
        yaw_from_frame = ((eye_mid_x - w * 0.5) / (w * 0.5)) * 22.0
        yaw_deg = float(np.clip(yaw_from_pose + yaw_from_frame * 0.5, -75.0, 75.0))

        # Neutral nose sits ~0.48*eye_span below eye midpoint; looking down increases this or drops eye_mid_y
        pitch_from_pose = (0.48 - nose_offset_y) * 55.0
        pitch_from_frame = -((eye_mid_y - h * 0.42) / (h * 0.5)) * 20.0
        pitch_deg = float(np.clip(pitch_from_pose + pitch_from_frame * 0.5, -75.0, 75.0))

        return VisionEstimate(
            face_detected=True,
            eye_count=eye_count,
            yaw_deg=round(yaw_deg, 1),
            pitch_deg=round(pitch_deg, 1),
            detail=f"YOLO 關鍵點鎖定（雙眼 {eye_count} 顆 · Yaw {yaw_deg:.1f}° · Pitch {pitch_deg:.1f}°）",
        )

    # Single eye / side profile detected -> head turned sideways
    yaw_sign = 1.0 if (lear_ok and not rear_ok) or (leye_ok and not reye_ok) else -1.0
    return VisionEstimate(
        face_detected=True,
        eye_count=eye_count,
        yaw_deg=38.0 * yaw_sign,
        pitch_deg=-8.0,
        detail="YOLO 偵測到側臉轉頭（僅單側關鍵點可見）",
    )
