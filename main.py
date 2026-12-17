#!/usr/bin/env python3
"""QuietHaven 靜伴空間 × AbyssGaze — Zero-Backend Static Demo Server.

Run locally:
    uv run main.py

Expose to phones on the same Wi-Fi network:
    uv run main.py --host 0.0.0.0
"""

from __future__ import annotations

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import socket
import sys

PWA_DIR = Path(__file__).resolve().parent / "quiethaven_pwa"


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


class QuietHavenHandler(SimpleHTTPRequestHandler):
    """Static file handler with explicit ES module / PWA manifest MIME types and no-cache headers."""

    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".html": "text/html; charset=utf-8",
        ".css": "text/css; charset=utf-8",
        ".js": "application/javascript; charset=utf-8",
        ".mjs": "application/javascript; charset=utf-8",
        ".webmanifest": "application/manifest+json; charset=utf-8",
        ".json": "application/json; charset=utf-8",
        ".png": "image/png",
        ".svg": "image/svg+xml",
    }

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Serve QuietHaven 靜伴空間 × AbyssGaze Demo over HTTP"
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

    handler_cls = partial(QuietHavenHandler, directory=str(PWA_DIR))

    try:
        server = ThreadingHTTPServer((args.host, args.port), handler_cls)
    except OSError as exc:
        print(
            f"無法啟動伺服器於 {args.host}:{args.port}（{exc}）。\n"
            f"請嘗試更換埠號，例如：uv run main.py --host {args.host} --port 8090",
            file=sys.stderr,
        )
        return 1

    local_url = f"http://127.0.0.1:{args.port}/"
    print("=" * 62)
    print("QuietHaven 靜伴空間 × AbyssGaze Demo 伺服器已啟動")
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
    print("=" * 62, flush=True)

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止 QuietHaven Demo 伺服器。")
    finally:
        server.server_close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
