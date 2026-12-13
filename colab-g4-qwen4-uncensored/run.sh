#!/usr/bin/env bash
# One file to run the whole setup: VM, model, tunnel and the speed test page.
#
#   ./run.sh                        # q4 on G4, 131K context, page on 18400
#   TIER=iq2 GPU=L4 CTX=32768 ./run.sh   # cheap run on a 24 GB card
#   SPEED_PORT=18500 ./run.sh
#
# Keep this window open. The VM keeps billing until you press Stop VM on the
# page, or run ./stop.sh. Closing this window stops the page and the tunnel,
# not the VM.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

TIER="${TIER:-q4}"
GPU="${GPU:-G4}"
CTX="${CTX:-131072}"
PAGE_PORT="${SPEED_PORT:-18400}"
LOCAL_PORT="${LOCAL_PORT:-18300}"

BUN="${BUN:-$(command -v bun || true)}"
if [ -z "$BUN" ] && [ -n "${FREEBUFF_BUN:-}" ]; then BUN="$FREEBUFF_BUN"; fi
if [ -z "$BUN" ] || [ ! -x "$BUN" ]; then
  echo "[run] bun not found. Install bun, or set BUN=/path/to/bun." >&2
  exit 1
fi

mkdir -p speedtest/.logs
PAGE_LOG="speedtest/.logs/page.log"
PAGE_PID="speedtest/.logs/page.pid"

page_up() { curl -fsS -m 2 "http://127.0.0.1:${PAGE_PORT}/" >/dev/null 2>&1; }

if page_up; then
  echo "[run] Page already answers on 127.0.0.1:${PAGE_PORT}."
else
  echo "[run] Starting the page on 127.0.0.1:${PAGE_PORT} ..."
  SPEED_PORT="$PAGE_PORT" LOCAL_PORT="$LOCAL_PORT" TIER="$TIER" GPU="$GPU" CTX="$CTX" \
    "$BUN" speedtest/server.js > "$PAGE_LOG" 2>&1 &
  echo "$!" > "$PAGE_PID"
  for _ in $(seq 1 40); do
    sleep 0.25
    if page_up; then break; fi
  done
  if ! page_up; then
    echo "[run] The page did not start. Log:" >&2
    tail -n 20 "$PAGE_LOG" >&2 || true
    exit 1
  fi
fi

echo "[run] Page: http://127.0.0.1:${PAGE_PORT}"

if curl -fsS -m 3 "http://127.0.0.1:${LOCAL_PORT}/v1/models" >/dev/null 2>&1; then
  echo "[run] The model already answers on 127.0.0.1:${LOCAL_PORT}."
else
  echo "[run] Asking the page to start ${TIER} on ${GPU} ..."
  curl -fsS -m 15 -X POST "http://127.0.0.1:${PAGE_PORT}/api/vm/start" >/dev/null || true
  printf '[run] Waiting for the model'
  while ! curl -fsS -m 3 "http://127.0.0.1:${LOCAL_PORT}/v1/models" >/dev/null 2>&1; do
    sleep 5
    printf '.'
  done
  printf '\n'
fi

cat <<EOF

  Qwen4-35B-A3B-UNCENSORED is up (llama.cpp).

  Speed test page : http://127.0.0.1:${PAGE_PORT}
  OpenAI API      : http://127.0.0.1:${LOCAL_PORT}/v1
  Model           : qwen4-35b-a3b-uncensored

  The VM bills while it runs (about 10.05 CU/hr on G4, 2.73 CU/hr on L4).
  Stop it with the Stop VM button on the page, or with ./stop.sh.
  Closing this window stops the page and the tunnel, not the VM.

EOF

if [ -f "$PAGE_PID" ] && kill -0 "$(cat "$PAGE_PID")" 2>/dev/null; then
  wait "$(cat "$PAGE_PID")" || true
else
  # The page was already running before this call: stay open anyway.
  while true; do sleep 3600; done
fi
