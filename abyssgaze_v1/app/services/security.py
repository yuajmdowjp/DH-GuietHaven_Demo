from __future__ import annotations

import ipaddress
import os
import threading
import time
from collections import OrderedDict
from typing import List, Optional

from fastapi import Request

_DEFAULT_ALLOWED_ORIGINS = [
    "http://localhost:8000",
    "http://127.0.0.1:8000",
    "http://localhost:8081",
    "http://localhost:19006",
]


def get_allowed_origins() -> List[str]:
    """Loads explicit CORS/WebSocket allowlisted origins from ABYSSGAZE_ALLOWED_ORIGINS."""
    raw = os.getenv("ABYSSGAZE_ALLOWED_ORIGINS", "")
    if not raw.strip():
        return list(_DEFAULT_ALLOWED_ORIGINS)
    origins: List[str] = []
    for item in raw.split(","):
        cleaned = item.strip().rstrip("/")
        if cleaned and cleaned != "*":
            origins.append(cleaned)
    return origins


def is_allowed_ws_origin(origin: Optional[str]) -> bool:
    """Allows non-browser native sockets without Origin, and enforces strict allowlist when Origin is present."""
    if origin is None or not origin.strip():
        return True
    normalized = origin.strip().rstrip("/").lower()
    allowed = {o.lower() for o in get_allowed_origins()}
    return normalized in allowed


def extract_bearer_token(authorization: Optional[str]) -> Optional[str]:
    """Parses `Authorization: Bearer <token>` case-insensitively."""
    if not authorization:
        return None
    parts = authorization.strip().split(None, 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return None
    token = parts[1].strip()
    if not token or len(token) > 512:
        return None
    return token


def _parse_trusted_proxy_networks() -> List[ipaddress._BaseNetwork]:
    raw = os.getenv("ABYSSGAZE_TRUSTED_PROXY_IPS", "")
    nets: List[ipaddress._BaseNetwork] = []
    for item in raw.split(","):
        cleaned = item.strip()
        if not cleaned:
            continue
        try:
            nets.append(ipaddress.ip_network(cleaned, strict=False))
        except ValueError:
            continue
    return nets


def resolve_client_host(request: Request) -> str:
    """Resolves caller IP safely, honoring X-Forwarded-For only from configured trusted proxies."""
    direct_host = request.client.host if request.client and request.client.host else ""
    if not direct_host:
        return "unknown"

    trusted_nets = _parse_trusted_proxy_networks()
    if trusted_nets:
        try:
            direct_ip = ipaddress.ip_address(direct_host)
            if any(direct_ip in net for net in trusted_nets):
                xff = request.headers.get("x-forwarded-for", "")
                hops = [h.strip() for h in xff.split(",") if h.strip()]
                # Walk right-to-left to stop at the first untrusted client hop
                for hop in reversed(hops):
                    try:
                        hop_ip = ipaddress.ip_address(hop)
                    except ValueError:
                        continue
                    if not any(hop_ip in net for net in trusted_nets):
                        return str(hop_ip)
                if hops:
                    return hops[0][:64]
        except ValueError:
            pass
    return direct_host[:64]


class BoundedSlidingRateLimiter:
    """Thread-safe bounded sliding-window rate limiter with idle key pruning."""

    def __init__(self, *, max_keys: int = 4096, window_seconds: float = 60.0, max_events: int = 20) -> None:
        self._lock = threading.Lock()
        self._buckets: OrderedDict[str, List[float]] = OrderedDict()
        self.max_keys = max_keys
        self.window_seconds = window_seconds
        self.max_events = max_events

    def is_limited(self, key: str) -> bool:
        now = time.monotonic()
        with self._lock:
            entries = self._buckets.get(key)
            if not entries:
                return False
            recent = [ts for ts in entries if (now - ts) <= self.window_seconds]
            if not recent:
                del self._buckets[key]
                return False
            self._buckets[key] = recent
            self._buckets.move_to_end(key)
            return len(recent) >= self.max_events

    def record(self, key: str) -> bool:
        """Records an event and returns True if the bucket has now reached the limit."""
        now = time.monotonic()
        with self._lock:
            existing = self._buckets.get(key, [])
            recent = [ts for ts in existing if (now - ts) <= self.window_seconds]
            recent.append(now)
            self._buckets[key] = recent
            self._buckets.move_to_end(key)
            while len(self._buckets) > self.max_keys:
                self._buckets.popitem(last=False)
            return len(recent) >= self.max_events

    def clear(self) -> None:
        with self._lock:
            self._buckets.clear()
