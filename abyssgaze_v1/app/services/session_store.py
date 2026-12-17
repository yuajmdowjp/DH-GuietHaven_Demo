from __future__ import annotations

import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import threading
import time
from collections import OrderedDict
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Dict, List, Optional, Tuple

from app.models.schemas import (
    CoFocusRoomResponse,
    FocusMode,
    PeerMemberState,
    PlatformType,
    SessionStartRequest,
)
from app.services.vision_cv import validate_cofocus_camera_frame


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


def _utc_now_iso(dt: Optional[datetime] = None) -> str:
    target = dt or _utc_now()
    return target.isoformat().replace("+00:00", "Z")


def _parse_utc_iso(iso_text: Optional[str]) -> Optional[datetime]:
    if not iso_text:
        return None
    try:
        normalized = iso_text.replace("Z", "+00:00")
        dt = datetime.fromisoformat(normalized)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt
    except ValueError:
        return None


def _hash_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


class SessionStore:
    """SQLite-backed session and Co-Focus room store with capability token auth & bounded frame cache."""

    MAX_ROOM_MEMBERS = 8
    ROOM_TTL_SECONDS = 12 * 3600
    SESSION_EXPIRY_GRACE_MINUTES = 60
    MEMBER_ONLINE_TTL_SECONDS = 12.0
    FRAME_TTL_SECONDS = 8.0
    MAX_CACHED_FRAMES = 512
    MAX_TOTAL_FRAME_BYTES = 16 * 1024 * 1024

    def __init__(self, db_path: Optional[str] = None) -> None:
        default_path = Path(__file__).resolve().parent.parent.parent / "abyssgaze_sessions.db"
        self.db_path = db_path or os.getenv("ABYSSGAZE_DB_PATH") or str(default_path)
        self._lock = threading.Lock()
        # LRU cache mapping (room_code, member_id) -> (base64_str, monotonic_stored_at, byte_len)
        self._live_camera_frames: OrderedDict[Tuple[str, str], Tuple[str, float, int]] = OrderedDict()
        self._cached_frame_bytes: int = 0
        self._init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.db_path, check_same_thread=False, timeout=10.0)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA busy_timeout = 5000")
        return conn

    def _init_schema(self) -> None:
        with self._lock, self._connect() as conn:
            conn.execute("PRAGMA journal_mode = WAL")
            conn.execute("PRAGMA synchronous = NORMAL")
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS sessions (
                    session_id TEXT PRIMARY KEY,
                    token_hash TEXT NOT NULL DEFAULT '',
                    user_id TEXT NOT NULL,
                    platform TEXT NOT NULL,
                    focus_mode TEXT NOT NULL,
                    status TEXT NOT NULL,
                    target_minutes INTEGER NOT NULL DEFAULT 45,
                    blocked_apps TEXT NOT NULL,
                    allowed_reading_apps TEXT NOT NULL,
                    unlock_gaze_seconds REAL NOT NULL,
                    locked INTEGER NOT NULL,
                    frames INTEGER NOT NULL,
                    score_sum INTEGER NOT NULL,
                    distraction_count INTEGER NOT NULL,
                    created_at TEXT NOT NULL,
                    expires_at TEXT NOT NULL DEFAULT ''
                )
                """
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS cofocus_rooms (
                    room_code TEXT PRIMARY KEY,
                    room_title TEXT NOT NULL,
                    task_title TEXT NOT NULL DEFAULT '',
                    target_minutes INTEGER NOT NULL,
                    alliance_streak_days INTEGER NOT NULL,
                    host_member_id TEXT NOT NULL,
                    session_status TEXT NOT NULL DEFAULT 'WAITING',
                    started_at TEXT,
                    created_at TEXT NOT NULL,
                    expires_at TEXT NOT NULL DEFAULT ''
                )
                """
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS cofocus_members (
                    member_id TEXT PRIMARY KEY,
                    token_hash TEXT NOT NULL DEFAULT '',
                    room_code TEXT NOT NULL,
                    display_name TEXT NOT NULL,
                    equipped_iris_id TEXT NOT NULL,
                    focus_mode TEXT NOT NULL DEFAULT 'DESK_LOCK',
                    mood TEXT NOT NULL,
                    focus_score INTEGER NOT NULL,
                    anger_level INTEGER NOT NULL,
                    is_petting INTEGER NOT NULL,
                    distracted_sec INTEGER NOT NULL,
                    camera_enabled INTEGER NOT NULL DEFAULT 0,
                    pending_nudge_from TEXT,
                    cheers_count INTEGER NOT NULL DEFAULT 0,
                    pending_cheer_from TEXT,
                    updated_at TEXT NOT NULL
                )
                """
            )
            sess_cols = {r["name"] for r in conn.execute("PRAGMA table_info(sessions)").fetchall()}
            if "token_hash" not in sess_cols:
                conn.execute("ALTER TABLE sessions ADD COLUMN token_hash TEXT NOT NULL DEFAULT ''")
            if "target_minutes" not in sess_cols:
                conn.execute("ALTER TABLE sessions ADD COLUMN target_minutes INTEGER NOT NULL DEFAULT 45")
            if "expires_at" not in sess_cols:
                conn.execute("ALTER TABLE sessions ADD COLUMN expires_at TEXT NOT NULL DEFAULT ''")

            room_cols = {
                r["name"]
                for r in conn.execute("PRAGMA table_info(cofocus_rooms)").fetchall()
            }
            if "task_title" not in room_cols:
                conn.execute(
                    "ALTER TABLE cofocus_rooms ADD COLUMN task_title TEXT NOT NULL DEFAULT ''"
                )
            if "session_status" not in room_cols:
                conn.execute(
                    "ALTER TABLE cofocus_rooms ADD COLUMN session_status TEXT NOT NULL DEFAULT 'WAITING'"
                )
            if "started_at" not in room_cols:
                conn.execute(
                    "ALTER TABLE cofocus_rooms ADD COLUMN started_at TEXT"
                )
            if "expires_at" not in room_cols:
                conn.execute(
                    "ALTER TABLE cofocus_rooms ADD COLUMN expires_at TEXT NOT NULL DEFAULT ''"
                )
            cols = {
                r["name"]
                for r in conn.execute("PRAGMA table_info(cofocus_members)").fetchall()
            }
            if "token_hash" not in cols:
                conn.execute(
                    "ALTER TABLE cofocus_members ADD COLUMN token_hash TEXT NOT NULL DEFAULT ''"
                )
            if "focus_mode" not in cols:
                conn.execute(
                    "ALTER TABLE cofocus_members ADD COLUMN focus_mode TEXT NOT NULL DEFAULT 'DESK_LOCK'"
                )
            if "camera_enabled" not in cols:
                conn.execute(
                    "ALTER TABLE cofocus_members ADD COLUMN camera_enabled INTEGER NOT NULL DEFAULT 0"
                )
            if "cheers_count" not in cols:
                conn.execute(
                    "ALTER TABLE cofocus_members ADD COLUMN cheers_count INTEGER NOT NULL DEFAULT 0"
                )
            if "pending_cheer_from" not in cols:
                conn.execute(
                    "ALTER TABLE cofocus_members ADD COLUMN pending_cheer_from TEXT"
                )
            conn.commit()

    def _row_to_session(self, row: sqlite3.Row) -> Dict:
        return {
            "session_id": row["session_id"],
            "token_hash": row["token_hash"] if "token_hash" in row.keys() else "",
            "user_id": row["user_id"],
            "platform": PlatformType(row["platform"]),
            "focus_mode": FocusMode(row["focus_mode"]),
            "status": row["status"],
            "target_minutes": int(row["target_minutes"]) if "target_minutes" in row.keys() else 45,
            "blocked_apps": json.loads(row["blocked_apps"]),
            "allowed_reading_apps": json.loads(row["allowed_reading_apps"]),
            "unlock_gaze_seconds": float(row["unlock_gaze_seconds"]),
            "locked": bool(row["locked"]),
            "frames": int(row["frames"]),
            "score_sum": int(row["score_sum"]),
            "distraction_count": int(row["distraction_count"]),
            "created_at": row["created_at"],
            "expires_at": row["expires_at"] if "expires_at" in row.keys() else "",
        }

    def create(self, req: SessionStartRequest) -> Dict:
        sid = f"AG-{secrets.token_hex(12).upper()}"
        session_token = secrets.token_urlsafe(32)
        token_hash = _hash_token(session_token)
        now_dt = _utc_now()
        created = _utc_now_iso(now_dt)
        expires = _utc_now_iso(
            now_dt + timedelta(minutes=int(req.target_minutes) + self.SESSION_EXPIRY_GRACE_MINUTES)
        )
        rec = {
            "session_id": sid,
            "session_token": session_token,
            "token_hash": token_hash,
            "user_id": req.user_id,
            "platform": req.platform,
            "focus_mode": req.focus_mode,
            "status": "ACTIVE",
            "target_minutes": int(req.target_minutes),
            "blocked_apps": list(req.blocked_apps),
            "allowed_reading_apps": list(req.allowed_reading_apps),
            "unlock_gaze_seconds": float(req.unlock_gaze_seconds),
            "locked": False,
            "frames": 0,
            "score_sum": 0,
            "distraction_count": 0,
            "created_at": created,
            "expires_at": expires,
        }
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO sessions (
                    session_id, token_hash, user_id, platform, focus_mode, status,
                    target_minutes, blocked_apps, allowed_reading_apps, unlock_gaze_seconds,
                    locked, frames, score_sum, distraction_count, created_at, expires_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    sid,
                    token_hash,
                    req.user_id,
                    req.platform.value,
                    req.focus_mode.value,
                    "ACTIVE",
                    int(req.target_minutes),
                    json.dumps(rec["blocked_apps"]),
                    json.dumps(rec["allowed_reading_apps"]),
                    rec["unlock_gaze_seconds"],
                    0,
                    0,
                    0,
                    0,
                    created,
                    expires,
                ),
            )
            conn.commit()
        return rec

    def get(self, session_id: str) -> Optional[Dict]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM sessions WHERE session_id = ?",
                (session_id,),
            ).fetchone()
        if not row:
            return None
        return self._row_to_session(row)

    def verify_session(
        self,
        session_id: str,
        bearer_token: Optional[str],
        *,
        require_active: bool = True,
    ) -> Tuple[str, Optional[Dict]]:
        """Authenticates bearer token against session_id without leaking existence to unauthorized callers."""
        if not bearer_token:
            return ("unauthorized", None)
        provided_hash = _hash_token(bearer_token)
        rec = self.get(session_id)
        if not rec:
            return ("unauthorized", None)
        stored_hash = rec.get("token_hash") or ""
        if not stored_hash or not hmac.compare_digest(stored_hash, provided_hash):
            return ("unauthorized", None)
        exp_dt = _parse_utc_iso(rec.get("expires_at"))
        if exp_dt is not None and _utc_now() > exp_dt:
            return ("expired", None)
        if require_active and rec["status"] != "ACTIVE":
            return ("ended", None)
        return ("ok", rec)

    def end_session(self, session_id: str) -> Optional[Dict]:
        with self._lock, self._connect() as conn:
            cur = conn.execute(
                "UPDATE sessions SET status = 'ENDED', locked = 0 WHERE session_id = ?",
                (session_id,),
            )
            if cur.rowcount == 0:
                return None
            row = conn.execute("SELECT * FROM sessions WHERE session_id = ?", (session_id,)).fetchone()
            conn.commit()
        return self._row_to_session(row) if row else None

    def save_metrics(self, rec: Dict) -> None:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                UPDATE sessions
                SET locked = ?, frames = ?, score_sum = ?, distraction_count = ?, status = ?
                WHERE session_id = ?
                """,
                (
                    1 if rec["locked"] else 0,
                    int(rec["frames"]),
                    int(rec["score_sum"]),
                    int(rec["distraction_count"]),
                    str(rec["status"]),
                    rec["session_id"],
                ),
            )
            conn.commit()

    def clear(self) -> None:
        with self._lock, self._connect() as conn:
            conn.execute("DELETE FROM sessions")
            conn.execute("DELETE FROM cofocus_members")
            conn.execute("DELETE FROM cofocus_rooms")
            conn.commit()
            self._live_camera_frames.clear()
            self._cached_frame_bytes = 0

    def _pop_frame_locked(self, key: Tuple[str, str]) -> None:
        removed = self._live_camera_frames.pop(key, None)
        if removed is not None:
            self._cached_frame_bytes = max(0, self._cached_frame_bytes - removed[2])

    def _store_frame_locked(self, key: Tuple[str, str], validated_b64: str, now_mono: float) -> None:
        self._pop_frame_locked(key)
        byte_len = len(validated_b64.encode("ascii"))
        self._live_camera_frames[key] = (validated_b64, now_mono, byte_len)
        self._cached_frame_bytes += byte_len
        while (
            len(self._live_camera_frames) > self.MAX_CACHED_FRAMES
            or self._cached_frame_bytes > self.MAX_TOTAL_FRAME_BYTES
        ):
            _, (_, _, evicted_len) = self._live_camera_frames.popitem(last=False)
            self._cached_frame_bytes = max(0, self._cached_frame_bytes - evicted_len)

    def _prune_stale_frames_locked(self, now_mono: float) -> None:
        expired_keys = [
            k for k, (_, stored_at, _) in self._live_camera_frames.items()
            if (now_mono - stored_at) > self.FRAME_TTL_SECONDS
        ]
        for k in expired_keys:
            self._pop_frame_locked(k)

    def _prune_expired_rooms_locked(self, conn: sqlite3.Connection, now_iso: str) -> None:
        expired_rows = conn.execute(
            "SELECT room_code FROM cofocus_rooms WHERE expires_at != '' AND expires_at < ?",
            (now_iso,),
        ).fetchall()
        for row in expired_rows:
            rc = row["room_code"]
            conn.execute("DELETE FROM cofocus_members WHERE room_code = ?", (rc,))
            conn.execute("DELETE FROM cofocus_rooms WHERE room_code = ?", (rc,))
            for k in [key for key in self._live_camera_frames if key[0] == rc]:
                self._pop_frame_locked(k)

    def _build_room_response_locked(
        self,
        conn: sqlite3.Connection,
        room: sqlite3.Row,
        now_dt: datetime,
        now_mono: float,
        *,
        joined_member_id: Optional[str] = None,
        member_token: Optional[str] = None,
    ) -> CoFocusRoomResponse:
        room_code = room["room_code"]
        self._prune_stale_frames_locked(now_mono)
        rows = conn.execute(
            "SELECT * FROM cofocus_members WHERE room_code = ? ORDER BY rowid ASC",
            (room_code,),
        ).fetchall()

        members: List[PeerMemberState] = []
        for r in rows:
            member_id = r["member_id"]
            updated_dt = _parse_utc_iso(r["updated_at"])
            is_online = (
                updated_dt is not None
                and (now_dt - updated_dt).total_seconds() <= self.MEMBER_ONLINE_TTL_SECONDS
            )
            frame_key = (room_code, member_id)
            cam_on = bool(r["camera_enabled"]) and is_online
            frame_b64: Optional[str] = None
            if cam_on:
                cached = self._live_camera_frames.get(frame_key)
                if cached and (now_mono - cached[1]) <= self.FRAME_TTL_SECONDS:
                    frame_b64 = cached[0]
                elif cached:
                    self._pop_frame_locked(frame_key)
            else:
                self._pop_frame_locked(frame_key)

            members.append(
                PeerMemberState(
                    member_id=member_id,
                    display_name=r["display_name"],
                    equipped_iris_id=r["equipped_iris_id"],
                    focus_mode=FocusMode(r["focus_mode"]) if "focus_mode" in r.keys() else FocusMode.DESK_LOCK,
                    mood=r["mood"],
                    focus_score=int(r["focus_score"]),
                    anger_level=int(r["anger_level"]),
                    is_petting=bool(r["is_petting"]),
                    distracted_sec=int(r["distracted_sec"]),
                    is_online=is_online,
                    camera_enabled=cam_on,
                    camera_frame_base64=frame_b64,
                    pending_nudge_from=r["pending_nudge_from"],
                    cheers_count=int(r["cheers_count"]),
                    pending_cheer_from=r["pending_cheer_from"],
                    updated_at=r["updated_at"],
                )
            )
        return CoFocusRoomResponse(
            room_code=room_code,
            room_title=room["room_title"],
            task_title=room["task_title"] if "task_title" in room.keys() else "",
            target_minutes=int(room["target_minutes"]),
            alliance_streak_days=int(room["alliance_streak_days"]),
            host_member_id=room["host_member_id"],
            joined_member_id=joined_member_id,
            member_token=member_token,
            session_status=room["session_status"] if "session_status" in room.keys() else "WAITING",
            started_at=room["started_at"] if "started_at" in room.keys() else None,
            members=members,
            created_at=room["created_at"],
        )

    # MARK: - Peer Gaze Co-Focus Room Persistence
    def create_room(
        self,
        host_name: str,
        room_title: str,
        target_minutes: int,
        equipped_iris_id: str,
        task_title: str = "",
        host_focus_mode: FocusMode = FocusMode.DESK_LOCK,
    ) -> CoFocusRoomResponse:
        now_dt = _utc_now()
        now = _utc_now_iso(now_dt)
        expires = _utc_now_iso(now_dt + timedelta(seconds=self.ROOM_TTL_SECONDS))
        now_mono = time.monotonic()
        host_id = f"M-{secrets.token_hex(4).upper()}"
        host_token = secrets.token_urlsafe(32)
        host_token_hash = _hash_token(host_token)

        with self._lock, self._connect() as conn:
            self._prune_expired_rooms_locked(conn, now)

            code: Optional[str] = None
            for _ in range(64):
                candidate = f"{1000 + secrets.randbelow(9000)}"
                if not conn.execute("SELECT 1 FROM cofocus_rooms WHERE room_code = ?", (candidate,)).fetchone():
                    code = candidate
                    break

            if code is None:
                used = {
                    r["room_code"]
                    for r in conn.execute("SELECT room_code FROM cofocus_rooms").fetchall()
                }
                available = [f"{n:04d}" for n in range(1000, 10000) if f"{n:04d}" not in used]
                if not available:
                    raise RuntimeError("目前自習室房號已達系統上限，請稍後再試")
                code = available[secrets.randbelow(len(available))]

            conn.execute(
                """
                INSERT INTO cofocus_rooms (
                    room_code, room_title, task_title, target_minutes,
                    alliance_streak_days, host_member_id, session_status, started_at, created_at, expires_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (code, room_title, task_title, target_minutes, 6, host_id, "WAITING", None, now, expires),
            )
            conn.execute(
                """
                INSERT INTO cofocus_members (
                    member_id, token_hash, room_code, display_name, equipped_iris_id, focus_mode,
                    mood, focus_score, anger_level, is_petting, distracted_sec,
                    pending_nudge_from, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    host_id,
                    host_token_hash,
                    code,
                    host_name,
                    equipped_iris_id,
                    host_focus_mode.value,
                    "IDLE",
                    100,
                    1,
                    0,
                    0,
                    None,
                    now,
                ),
            )
            room_row = conn.execute("SELECT * FROM cofocus_rooms WHERE room_code = ?", (code,)).fetchone()
            conn.commit()
            return self._build_room_response_locked(
                conn,
                room_row,
                now_dt,
                now_mono,
                joined_member_id=host_id,
                member_token=host_token,
            )

    def join_room(
        self,
        room_code: str,
        display_name: str,
        equipped_iris_id: str,
        focus_mode: FocusMode = FocusMode.DESK_LOCK,
    ) -> Optional[CoFocusRoomResponse]:
        if not re.fullmatch(r"[0-9]{4}", room_code):
            return None
        now_dt = _utc_now()
        now = _utc_now_iso(now_dt)
        expires = _utc_now_iso(now_dt + timedelta(seconds=self.ROOM_TTL_SECONDS))
        now_mono = time.monotonic()
        member_id = f"M-{secrets.token_hex(4).upper()}"
        member_token = secrets.token_urlsafe(32)
        member_token_hash = _hash_token(member_token)

        with self._lock, self._connect() as conn:
            self._prune_expired_rooms_locked(conn, now)
            exists = conn.execute(
                "SELECT 1 FROM cofocus_rooms WHERE room_code = ?",
                (room_code,),
            ).fetchone()
            if not exists:
                return None
            count_row = conn.execute(
                "SELECT COUNT(*) AS cnt FROM cofocus_members WHERE room_code = ?",
                (room_code,),
            ).fetchone()
            if count_row and int(count_row["cnt"]) >= self.MAX_ROOM_MEMBERS:
                raise ValueError("自習室已達 8 人上限")
            conn.execute(
                """
                INSERT INTO cofocus_members (
                    member_id, token_hash, room_code, display_name, equipped_iris_id, focus_mode,
                    mood, focus_score, anger_level, is_petting, distracted_sec,
                    pending_nudge_from, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    member_id,
                    member_token_hash,
                    room_code,
                    display_name,
                    equipped_iris_id,
                    focus_mode.value,
                    "IDLE",
                    100,
                    1,
                    0,
                    0,
                    None,
                    now,
                ),
            )
            conn.execute("UPDATE cofocus_rooms SET expires_at = ? WHERE room_code = ?", (expires, room_code))
            room_row = conn.execute("SELECT * FROM cofocus_rooms WHERE room_code = ?", (room_code,)).fetchone()
            conn.commit()
            return self._build_room_response_locked(
                conn,
                room_row,
                now_dt,
                now_mono,
                joined_member_id=member_id,
                member_token=member_token,
            )

    def authenticate_room_member(self, room_code: str, bearer_token: Optional[str]) -> Optional[str]:
        """Verifies bearer token against cofocus_members in room_code; returns member_id or None."""
        if not bearer_token or not re.fullmatch(r"[0-9]{4}", room_code):
            return None
        provided_hash = _hash_token(bearer_token)
        now_iso = _utc_now_iso()
        with self._lock, self._connect() as conn:
            self._prune_expired_rooms_locked(conn, now_iso)
            rows = conn.execute(
                "SELECT member_id, token_hash FROM cofocus_members WHERE room_code = ?",
                (room_code,),
            ).fetchall()
            conn.commit()
        matched: Optional[str] = None
        for r in rows:
            stored = r["token_hash"] or ""
            if stored and hmac.compare_digest(stored, provided_hash):
                matched = r["member_id"]
        return matched

    def start_room_sync(
        self,
        room_code: str,
        host_member_id: str,
    ) -> Optional[CoFocusRoomResponse]:
        if not re.fullmatch(r"[0-9]{4}", room_code):
            return None
        now_dt = _utc_now()
        now = _utc_now_iso(now_dt)
        expires = _utc_now_iso(now_dt + timedelta(seconds=self.ROOM_TTL_SECONDS))
        now_mono = time.monotonic()
        with self._lock, self._connect() as conn:
            room = conn.execute(
                "SELECT * FROM cofocus_rooms WHERE room_code = ?",
                (room_code,),
            ).fetchone()
            if not room:
                return None
            if room["host_member_id"] != host_member_id:
                raise PermissionError("僅房主可發起同步專注計時")
            if room["session_status"] != "ACTIVE" or not room["started_at"]:
                conn.execute(
                    "UPDATE cofocus_rooms SET session_status = 'ACTIVE', started_at = ?, expires_at = ? WHERE room_code = ?",
                    (now, expires, room_code),
                )
                room = conn.execute("SELECT * FROM cofocus_rooms WHERE room_code = ?", (room_code,)).fetchone()
                conn.commit()
            return self._build_room_response_locked(conn, room, now_dt, now_mono)

    def update_member_heartbeat(
        self,
        room_code: str,
        member_id: str,
        mood: str,
        focus_score: int,
        anger_level: int,
        is_petting: bool,
        distracted_sec: int,
        equipped_iris_id: Optional[str] = None,
        focus_mode: Optional[FocusMode] = None,
        camera_enabled: Optional[bool] = None,
        camera_frame_base64: Optional[str] = None,
    ) -> Optional[CoFocusRoomResponse]:
        validated_frame: Optional[str] = None
        if camera_frame_base64 is not None and camera_frame_base64.strip() != "":
            # Validate image format/bounds prior to acquiring global lock
            validated_frame = validate_cofocus_camera_frame(camera_frame_base64)

        now_dt = _utc_now()
        now = _utc_now_iso(now_dt)
        now_mono = time.monotonic()
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT equipped_iris_id, focus_mode, camera_enabled FROM cofocus_members WHERE room_code = ? AND member_id = ?",
                (room_code, member_id),
            ).fetchone()
            if not row:
                return None
            iris = equipped_iris_id or row["equipped_iris_id"]
            mode_val = focus_mode.value if focus_mode is not None else row["focus_mode"]
            cam_flag = bool(row["camera_enabled"]) if camera_enabled is None else bool(camera_enabled)
            if focus_mode == FocusMode.DESK_LOCK:
                cam_flag = False
            elif focus_mode is None and camera_enabled is True and mode_val == FocusMode.DESK_LOCK.value:
                mode_val = FocusMode.STAND_GAZE.value
            elif mode_val == FocusMode.DESK_LOCK.value:
                cam_flag = False

            key = (room_code, member_id)
            if not cam_flag:
                # Privacy safeguard: purge ephemeral frame immediately when camera is turned off
                self._pop_frame_locked(key)
            elif validated_frame is not None:
                self._store_frame_locked(key, validated_frame, now_mono)

            conn.execute(
                """
                UPDATE cofocus_members
                SET mood = ?, focus_score = ?, anger_level = ?, is_petting = ?,
                    distracted_sec = ?, equipped_iris_id = ?, focus_mode = ?, camera_enabled = ?, updated_at = ?
                WHERE room_code = ? AND member_id = ?
                """,
                (
                    mood,
                    focus_score,
                    anger_level,
                    1 if is_petting else 0,
                    distracted_sec,
                    iris,
                    mode_val,
                    1 if cam_flag else 0,
                    now,
                    room_code,
                    member_id,
                ),
            )
            room_row = conn.execute("SELECT * FROM cofocus_rooms WHERE room_code = ?", (room_code,)).fetchone()
            if not room_row:
                conn.commit()
                return None
            snapshot = self._build_room_response_locked(conn, room_row, now_dt, now_mono)
            # Clear caller's consumed pending nudge/cheer atomically inside the same lock
            conn.execute(
                "UPDATE cofocus_members SET pending_nudge_from = NULL, pending_cheer_from = NULL WHERE room_code = ? AND member_id = ?",
                (room_code, member_id),
            )
            conn.commit()
            return snapshot

    def clear_member_camera(self, room_code: str, member_id: str) -> Optional[CoFocusRoomResponse]:
        now_dt = _utc_now()
        now_mono = time.monotonic()
        with self._lock, self._connect() as conn:
            self._pop_frame_locked((room_code, member_id))
            cur = conn.execute(
                "UPDATE cofocus_members SET camera_enabled = 0 WHERE room_code = ? AND member_id = ?",
                (room_code, member_id),
            )
            if cur.rowcount == 0:
                return None
            room_row = conn.execute("SELECT * FROM cofocus_rooms WHERE room_code = ?", (room_code,)).fetchone()
            conn.commit()
            if not room_row:
                return None
            return self._build_room_response_locked(conn, room_row, now_dt, now_mono)

    def leave_room(self, room_code: str, member_id: str) -> Tuple[bool, Optional[CoFocusRoomResponse]]:
        now_dt = _utc_now()
        now_mono = time.monotonic()
        with self._lock, self._connect() as conn:
            self._pop_frame_locked((room_code, member_id))
            cur = conn.execute(
                "DELETE FROM cofocus_members WHERE room_code = ? AND member_id = ?",
                (room_code, member_id),
            )
            if cur.rowcount == 0:
                return (False, None)
            remaining = conn.execute(
                "SELECT member_id FROM cofocus_members WHERE room_code = ? ORDER BY rowid ASC",
                (room_code,),
            ).fetchall()
            if not remaining:
                conn.execute("DELETE FROM cofocus_rooms WHERE room_code = ?", (room_code,))
                conn.commit()
                return (True, None)
            room_row = conn.execute("SELECT * FROM cofocus_rooms WHERE room_code = ?", (room_code,)).fetchone()
            if room_row and room_row["host_member_id"] == member_id:
                new_host = remaining[0]["member_id"]
                conn.execute(
                    "UPDATE cofocus_rooms SET host_member_id = ? WHERE room_code = ?",
                    (new_host, room_code),
                )
                room_row = conn.execute("SELECT * FROM cofocus_rooms WHERE room_code = ?", (room_code,)).fetchone()
            conn.commit()
            if not room_row:
                return (True, None)
            return (True, self._build_room_response_locked(conn, room_row, now_dt, now_mono))

    def cheer_member(
        self,
        room_code: str,
        from_member_id: str,
        target_member_id: str,
    ) -> Optional[tuple[str, int]]:
        with self._lock, self._connect() as conn:
            sender = conn.execute(
                "SELECT display_name FROM cofocus_members WHERE room_code = ? AND member_id = ?",
                (room_code, from_member_id),
            ).fetchone()
            target = conn.execute(
                "SELECT cheers_count FROM cofocus_members WHERE room_code = ? AND member_id = ?",
                (room_code, target_member_id),
            ).fetchone()
            if not sender or not target:
                return None
            sender_name = sender["display_name"]
            next_count = int(target["cheers_count"]) + 1
            conn.execute(
                "UPDATE cofocus_members SET cheers_count = ?, pending_cheer_from = ? WHERE room_code = ? AND member_id = ?",
                (next_count, sender_name, room_code, target_member_id),
            )
            conn.commit()
            return (sender_name, next_count)

    def nudge_member(
        self,
        room_code: str,
        from_member_id: str,
        target_member_id: str,
    ) -> Optional[str]:
        with self._lock, self._connect() as conn:
            sender = conn.execute(
                "SELECT display_name FROM cofocus_members WHERE room_code = ? AND member_id = ?",
                (room_code, from_member_id),
            ).fetchone()
            target = conn.execute(
                "SELECT member_id FROM cofocus_members WHERE room_code = ? AND member_id = ?",
                (room_code, target_member_id),
            ).fetchone()
            if not sender or not target:
                return None
            sender_name = sender["display_name"]
            conn.execute(
                "UPDATE cofocus_members SET pending_nudge_from = ? WHERE room_code = ? AND member_id = ?",
                (sender_name, room_code, target_member_id),
            )
            conn.commit()
            return sender_name

    def get_room(
        self,
        room_code: str,
        joined_member_id: Optional[str] = None,
    ) -> Optional[CoFocusRoomResponse]:
        now_dt = _utc_now()
        now_iso = _utc_now_iso(now_dt)
        now_mono = time.monotonic()
        with self._lock, self._connect() as conn:
            self._prune_expired_rooms_locked(conn, now_iso)
            room = conn.execute(
                "SELECT * FROM cofocus_rooms WHERE room_code = ?",
                (room_code,),
            ).fetchone()
            conn.commit()
            if not room:
                return None
            return self._build_room_response_locked(
                conn,
                room,
                now_dt,
                now_mono,
                joined_member_id=joined_member_id,
            )


session_store = SessionStore()
