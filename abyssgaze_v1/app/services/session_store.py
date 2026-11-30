from __future__ import annotations

import uuid
from typing import Dict, Optional
from app.models.schemas import SessionStartRequest


class SessionStore:
    def __init__(self) -> None:
        self._sessions: Dict[str, Dict] = {}

    def create(self, req: SessionStartRequest) -> Dict:
        sid = f"AG-{uuid.uuid4().hex[:8].upper()}"
        rec = {
            "session_id": sid,
            "user_id": req.user_id,
            "platform": req.platform,
            "focus_mode": req.focus_mode,
            "status": "ACTIVE",
            "blocked_apps": list(req.blocked_apps),
            "allowed_reading_apps": list(req.allowed_reading_apps),
            "unlock_gaze_seconds": req.unlock_gaze_seconds,
            "locked": False,
            "frames": 0,
            "score_sum": 0,
            "distraction_count": 0,
        }
        self._sessions[sid] = rec
        return rec

    def get(self, session_id: str) -> Optional[Dict]:
        return self._sessions.get(session_id)

    def clear(self) -> None:
        self._sessions.clear()


session_store = SessionStore()
