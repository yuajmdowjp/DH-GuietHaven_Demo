from __future__ import annotations

import base64
import io
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image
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


def _get_yolo_model() -> YOLO:
    global _YOLO_MODEL
    if _YOLO_MODEL is None:
        model_ref = str(_WEIGHTS_PATH) if _WEIGHTS_PATH.exists() else "yolov8n-pose.pt"
        _YOLO_MODEL = YOLO(model_ref)
    return _YOLO_MODEL


def _decode_base64_image(image_base64: str) -> np.ndarray:
    payload = image_base64.split(",", 1)[-1].strip()
    raw = base64.b64decode(payload)
    with Image.open(io.BytesIO(raw)) as img:
        rgb = img.convert("RGB")
        # Resize oversized mobile camera snapshots for snappy YOLO inference
        if rgb.width > 480:
            ratio = 480.0 / float(rgb.width)
            rgb = rgb.resize((480, max(1, int(rgb.height * ratio))))
        return np.asarray(rgb)


def analyze_camera_frame(image_base64: str) -> VisionEstimate:
    """使用 Ultralytics YOLOv8n-Pose 偵測人臉 5 個關鍵點（鼻、雙眼、雙耳）並換算頭部 Yaw / Pitch。"""
    image_np = _decode_base64_image(image_base64)
    h, w = image_np.shape[:2]

    model = _get_yolo_model()
    results = model.predict(source=image_np, imgsz=320, conf=0.30, verbose=False)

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
