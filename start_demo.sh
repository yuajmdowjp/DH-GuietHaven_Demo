#!/usr/bin/env bash
set -euo pipefail

PORT="${1:-8765}"
DIR="$(cd "$(dirname "$0")/quiethaven_pwa" && pwd)"

echo "Starting QuietHaven 靜伴空間 × AbyssGaze Offline-First PWA Demo..."
echo "URL: http://127.0.0.1:${PORT}/"
echo "Pure Mobile OLED URL: http://127.0.0.1:${PORT}/?oled=1"
echo "NFC Simulation URLs:"
echo "  - Sun (Open):     http://127.0.0.1:${PORT}/?m=open&v=1"
echo "  - Rings (Focus):  http://127.0.0.1:${PORT}/?m=focus&v=1"
echo "  - Crescent (Rest): http://127.0.0.1:${PORT}/?m=recharge&v=1"
echo ""
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$DIR"
