#!/usr/bin/env bash
# Safely tear down local SSH tunnel AND stop the billable Colab G4 session.
# Usage:
#   ./stop.sh [SESSION=qwen4u] [LOCAL_PORT=18300]
#   ./stop.sh [--session qwen4u] [--port 18300]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COLAB_BIN="${COLAB_BIN:-$HOME/.local/bin/colab}"

SESSION="qwen4u"
LOCAL_PORT="18300"
POS_IDX=0

while [ $# -gt 0 ]; do
  case "$1" in
    --session|-s)
      [ $# -ge 2 ] || { echo "Missing value for $1" >&2; exit 1; }
      SESSION="$2"; shift 2
      ;;
    --port|-p)
      [ $# -ge 2 ] || { echo "Missing value for $1" >&2; exit 1; }
      LOCAL_PORT="$2"; shift 2
      ;;
    -h|--help)
      sed -n '2,5p' "$0"
      exit 0
      ;;
    *)
      if [ "$POS_IDX" -eq 0 ]; then
        SESSION="$1"
      elif [ "$POS_IDX" -eq 1 ]; then
        LOCAL_PORT="$1"
      else
        echo "Unknown arg: $1" >&2
        exit 1
      fi
      POS_IDX=$((POS_IDX + 1))
      shift
      ;;
  esac
done

PIDFILE="/tmp/colab-tunnel-${SESSION}-${LOCAL_PORT}.pid"
METAFILE="/tmp/colab-tunnel-${SESSION}-${LOCAL_PORT}.env"

# Kill one PID and give it time to exit before the session stop below.
kill_pid() {
  local pid="$1"
  kill -0 "$pid" 2>/dev/null || return 0
  kill "$pid" 2>/dev/null || true
  for _ in 1 2 3 4 5 6; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.5
  done
  kill -9 "$pid" 2>/dev/null || true
}

if [ -f "$PIDFILE" ]; then
  PID="$(cat "$PIDFILE" 2>/dev/null || true)"
  if [ -n "$PID" ]; then
    echo "[stop] Stopping tunnel PID $PID..."
    kill_pid "$PID"
  fi
  rm -f "$PIDFILE"
fi
rm -f "$METAFILE"

# The tunnel script is the parent of the ssh port-forward. Kill both, and do it
# before the session stop: a tunnel that reconnects starts a new Colab session.
# pkill is missing on some Git Bash installs, so each step is optional.
if command -v pkill >/dev/null 2>&1; then
  pkill -f "tunnel.sh ${SESSION} ${LOCAL_PORT}" 2>/dev/null || true
  pkill -f "127.0.0.1:${LOCAL_PORT}:127.0.0.1:" 2>/dev/null || true
fi

# Windows: ps shows no arguments, so ask PowerShell for the local ssh port-forward
# and the tunnel script that owns this session and port. Keep the match narrow:
# it must not hit other bash windows that only talk about the script.
if command -v powershell.exe >/dev/null 2>&1; then
  powershell.exe -NoProfile -Command \
    "Get-CimInstance Win32_Process | Where-Object { \$_.ProcessId -ne \$PID -and \$_.CommandLine -and (\$_.CommandLine -like '*-L 127.0.0.1:${LOCAL_PORT}:127.0.0.1:*' -or \$_.CommandLine -match 'tunnel[.]sh\\s+${SESSION}\\s+${LOCAL_PORT}') } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force -ErrorAction SilentlyContinue }" \
    >/dev/null 2>&1 || true
fi
sleep 1

if ! command -v "$COLAB_BIN" >/dev/null 2>&1 && [ ! -x "$COLAB_BIN" ]; then
  echo "[stop] Warning: colab CLI not found at '$COLAB_BIN'; local tunnel cleaned up only." >&2
  exit 1
fi

echo "[stop] Stopping Colab session '${SESSION}' (from ${SCRIPT_DIR})..."
"$COLAB_BIN" stop -s "$SESSION" || true

# A stop can leave a small CPU session with the same name. It still bills, and
# the launcher would reuse it and get no GPU. Clear it.
for _try in 1 2 3; do
  if ! "$COLAB_BIN" sessions 2>&1 | grep -q "\[${SESSION}\]"; then break; fi
  echo "[stop] Session '${SESSION}' is still listed. Stopping it again..."
  "$COLAB_BIN" stop -s "$SESSION" || true
  sleep 2
done

echo ""
echo "=== Active sessions ==="
"$COLAB_BIN" sessions || true
echo "=== Compute unit usage ==="
"$COLAB_BIN" usage || true
