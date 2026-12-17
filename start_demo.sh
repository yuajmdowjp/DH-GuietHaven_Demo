#!/usr/bin/env bash
set -euo pipefail

PORT="${1:-8080}"
HOST="${2:-0.0.0.0}"
ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"

if command -v uv >/dev/null 2>&1; then
  exec uv run "${ROOT_DIR}/main.py" --host "$HOST" --port "$PORT"
else
  exec python3 "${ROOT_DIR}/main.py" --host "$HOST" --port "$PORT"
fi
