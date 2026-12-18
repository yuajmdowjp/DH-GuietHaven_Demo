#!/usr/bin/env python3
"""QuietHaven 靜伴空間 × AbyssGaze — Zero-Cloud Local Wi-Fi Demo Server & LAN Sync Hub.

Run locally:
    uv run main.py

Expose to phones on the same Wi-Fi network:
    uv run main.py --host 0.0.0.0
"""

from __future__ import annotations

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import queue
import socket
import sys
import threading
import time
from typing import Any

PWA_DIR = Path(__file__).resolve().parent / "quiethaven_pwa"
MAX_EVENT_BODY_BYTES = 32 * 1024


def get_lan_ip() -> str | None:
    """Best-effort detection of the active local Wi-Fi/LAN IPv4 address without sending network traffic."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("10.255.255.255", 1))
        ip = sock.getsockname()[0]
        if ip and not ip.startswith("127."):
            return ip
    except OSError:
        pass
    finally:
        sock.close()

    try:
        hostname_ip = socket.gethostbyname(socket.gethostname())
        if hostname_ip and not hostname_ip.startswith("127."):
            return hostname_ip
    except OSError:
        pass

    return None


class LocalDemoSyncHub:
    """Ephemeral in-memory pub/sub for computer-to-phone simulator sync over same Wi-Fi.

    Stores zero PII, writes nothing to disk, and never contacts external servers.
    """

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._seq = 0
        self._subscribers: list[queue.Queue[dict[str, Any]]] = []
        self._snapshot: dict[str, Any] = {
            "seq": 0,
            "state": "STATE_OPEN",
            "buffer_card_open": False,
            "recharge_minutes": 10,
            "breath_pattern": "4-4",
            "oled_standby": False,
            "iris_skin": "classic_amber",
            "phone_tab": "companion",
            "active_slot": 0,
            "task_cards": None,
            "held_notes": [],
        }

    def subscribe(self) -> tuple[queue.Queue[dict[str, Any]], dict[str, Any]]:
        q: queue.Queue[dict[str, Any]] = queue.Queue(maxsize=64)
        with self._lock:
            self._subscribers.append(q)
            snap = dict(self._snapshot)
            snap["clients"] = len(self._subscribers)
        return q, snap

    def unsubscribe(self, q: queue.Queue[dict[str, Any]]) -> None:
        with self._lock:
            if q in self._subscribers:
                self._subscribers.remove(q)

    def publish(self, payload: dict[str, Any]) -> dict[str, Any]:
        with self._lock:
            self._seq += 1
            seq = self._seq
            event = {
                "seq": seq,
                "ts": int(time.time() * 1000),
                **payload,
            }
            for key in (
                "state",
                "buffer_card_open",
                "recharge_minutes",
                "breath_pattern",
                "oled_standby",
                "iris_skin",
                "phone_tab",
                "active_slot",
                "task_cards",
            ):
                if key in payload:
                    self._snapshot[key] = payload[key]

            evt_type = payload.get("type")
            if evt_type == "colleague_note":
                note = str(payload.get("note_text") or "").strip()[:28]
                if note:
                    notes = list(self._snapshot.get("held_notes") or [])
                    notes.append(note)
                    self._snapshot["held_notes"] = notes[-5:]
            elif evt_type in ("clear_colleague_notes", "wipe_local_data"):
                self._snapshot["held_notes"] = []

            self._snapshot["seq"] = seq

            dead: list[queue.Queue[dict[str, Any]]] = []
            for q in self._subscribers:
                try:
                    q.put_nowait(event)
                except queue.Full:
                    dead.append(q)
            for q in dead:
                self._subscribers.remove(q)

            return {"ok": True, "seq": seq, "clients": len(self._subscribers)}

    def client_count(self) -> int:
        with self._lock:
            return len(self._subscribers)


class QuietHavenHandler(SimpleHTTPRequestHandler):
    """Static PWA server + same-origin ephemeral LAN Demo Sync SSE/POST endpoints."""

    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".html": "text/html; charset=utf-8",
        ".css": "text/css; charset=utf-8",
        ".js": "application/javascript; charset=utf-8",
        ".mjs": "application/javascript; charset=utf-8",
        ".webmanifest": "application/manifest+json; charset=utf-8",
        ".json": "application/json; charset=utf-8",
        ".png": "image/png",
        ".jpg": "image/jpeg",
        ".jpeg": "image/jpeg",
        ".svg": "image/svg+xml",
    }

    def __init__(self, *args: Any, sync_hub: LocalDemoSyncHub, **kwargs: Any) -> None:
        self.sync_hub = sync_hub
        super().__init__(*args, **kwargs)

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-store, no-cache, must-revalidate, max-age=0")
        self.send_header("Pragma", "no-cache")
        super().end_headers()

    def log_message(self, format: str, *args: Any) -> None:
        # Suppress noisy keepalive logs while keeping request visibility clean
        super().log_message(format, *args)

    def do_GET(self) -> None:
        clean_path = self.path.split("?", 1)[0]
        if clean_path == "/api/demo-sync/stream":
            self._handle_sse_stream()
            return
        if clean_path == "/api/demo-sync/health":
            self._send_json(
                200,
                {
                    "ok": True,
                    "clients": self.sync_hub.client_count(),
                    "lan_ip": get_lan_ip(),
                    "port": self.server.server_port,
                },
            )
            return
        super().do_GET()

    def do_POST(self) -> None:
        clean_path = self.path.split("?", 1)[0]
        if clean_path != "/api/demo-sync/event":
            self._send_json(404, {"ok": False, "error": "Not found"})
            return

        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self._send_json(400, {"ok": False, "error": "Invalid Content-Length"})
            return

        if length <= 0 or length > MAX_EVENT_BODY_BYTES:
            self._send_json(413 if length > MAX_EVENT_BODY_BYTES else 400, {"ok": False, "error": "Invalid body size"})
            return

        raw = self.rfile.read(length)
        try:
            data = json.loads(raw.decode("utf-8"))
            if not isinstance(data, dict):
                raise ValueError("Payload must be a JSON object")
        except (UnicodeDecodeError, json.JSONDecodeError, ValueError):
            self._send_json(400, {"ok": False, "error": "Malformed JSON"})
            return

        result = self.sync_hub.publish(data)
        self._send_json(200, result)

    def _send_json(self, status: int, body: dict[str, Any]) -> None:
        encoded = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def _handle_sse_stream(self) -> None:
        q, snapshot = self.sync_hub.subscribe()
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Connection", "keep-alive")
        self.send_header("X-Accel-Buffering", "no")
        super().end_headers()

        try:
            init_payload = json.dumps(
                {
                    "type": "snapshot",
                    "lan_ip": get_lan_ip(),
                    "port": self.server.server_port,
                    **snapshot,
                },
                ensure_ascii=False,
            )
            self.wfile.write(f"data: {init_payload}\n\n".encode("utf-8"))
            self.wfile.flush()

            while True:
                try:
                    event = q.get(timeout=15.0)
                    msg = json.dumps(event, ensure_ascii=False)
                    self.wfile.write(f"data: {msg}\n\n".encode("utf-8"))
                    self.wfile.flush()
                except queue.Empty:
                    self.wfile.write(b": keepalive\n\n")
                    self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass
        finally:
            self.sync_hub.unsubscribe(q)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Serve QuietHaven 靜伴空間 × AbyssGaze Demo over HTTP with local Wi-Fi sync"
    )
    parser.add_argument(
        "--host",
        default="127.0.0.1",
        help="Bind address (use 0.0.0.0 to allow same Wi-Fi phones to connect)",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=8080,
        help="Port to listen on (default: 8080)",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)

    if not PWA_DIR.is_dir():
        print(f"Error: PWA directory not found at {PWA_DIR}", file=sys.stderr)
        return 1

    sync_hub = LocalDemoSyncHub()
    handler_cls = partial(QuietHavenHandler, directory=str(PWA_DIR), sync_hub=sync_hub)

    try:
        server = ThreadingHTTPServer((args.host, args.port), handler_cls)
        server.daemon_threads = True
    except OSError as exc:
        print(
            f"無法啟動伺服器於 {args.host}:{args.port}（{exc}）。\n"
            f"請嘗試更換埠號，例如：uv run main.py --host {args.host} --port 8090",
            file=sys.stderr,
        )
        return 1

    local_url = f"http://127.0.0.1:{args.port}/"
    print("=" * 64)
    print("QuietHaven 靜伴空間 × AbyssGaze Demo 伺服器已啟動（含區網實機同步）")
    print(f"  本機電腦展示台：{local_url}")
    if args.host == "0.0.0.0":
        lan_ip = get_lan_ip()
        if lan_ip:
            lan_url = f"http://{lan_ip}:{args.port}/"
            print(f"  同 Wi-Fi 手機連線：{lan_url}")
            print(f"  手機純黑 OLED 立架：{lan_url}?oled=1")
            print("  NFC 單向觸發網址：")
            print(f"    ☀ 太陽面 (Open):     {lan_url}?m=open&v=1")
            print(f"    ◎ 雙環面 (Focus):    {lan_url}?m=focus&v=1")
            print(f"    🌙 弦月面 (Recharge): {lan_url}?m=recharge&v=1")
        else:
            print(f"  已監聽全部網路介面 (0.0.0.0:{args.port})，請用本機區域網路 IP 連線。")
    print("按 Ctrl+C 停止伺服器")
    print("=" * 64, flush=True)

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止 QuietHaven Demo 伺服器。")
    finally:
        server.server_close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
