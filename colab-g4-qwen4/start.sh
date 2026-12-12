#!/usr/bin/env bash
# One-command launcher: provisions Google Colab G4 (RTX PRO 6000 Blackwell 96 GB),
# builds Project Maya's Qwen4 engine (maya-qwen4moe) for sm_120, downloads and
# verifies a Qwen4-35B-A3B GGUF quant, writes the Maya config, starts the
# OpenAI/Anthropic server on remote :8090, and opens an SSH port-forward to
# http://127.0.0.1:<PORT>/v1.
#
# Usage:
#   ./start.sh [q8|q6|q4|iq4|iq2] [--gpu G4|H100|A100|L4|T4] [--ctx 131072|262144|1048576]
#              [--port 18100] [--session qwen4] [--bg] [--no-wait]
#
# Examples:
#   ./start.sh                 # UD-Q8_K_XL (62.3 GB), G4, 131K ctx, localhost:18100
#   ./start.sh iq4 --gpu L4 --ctx 32768   # 24 GB card: a smaller quant
#   ./start.sh q4 --ctx 262144 --bg
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COLAB_BIN="${COLAB_BIN:-$HOME/.local/bin/colab}"
KEY="${COLAB_SSH_KEY:-$HOME/.ssh/id_ed25519_colab}"

TIER="q8"
GPU="G4"
CTX="131072"
LOCAL_PORT="18100"
REMOTE_PORT="8090"
SESSION="qwen4"
TUNNEL_MODE="fg"
WAIT_FOR_GPU="1"

while [ $# -gt 0 ]; do
  case "$1" in
    q8|q6|q4|iq4|iq2) TIER="$1"; shift ;;
    --gpu)
      [ $# -ge 2 ] || { echo "Missing value for --gpu" >&2; exit 1; }
      GPUTRY="$(printf '%s' "$2" | tr '[:lower:]' '[:upper:]')"
      case "$GPUTRY" in
        G4|H100|A100|L4|T4) GPU="$GPUTRY" ;;
        *) echo "Unknown GPU: $2 (use G4, H100, A100, L4 or T4)" >&2; exit 1 ;;
      esac
      shift 2
      ;;
    --ctx)
      [ $# -ge 2 ] || { echo "Missing value for --ctx" >&2; exit 1; }
      CTX="$2"; shift 2
      ;;
    --port)
      [ $# -ge 2 ] || { echo "Missing value for --port" >&2; exit 1; }
      LOCAL_PORT="$2"; shift 2
      ;;
    --session|-s)
      [ $# -ge 2 ] || { echo "Missing value for $1" >&2; exit 1; }
      SESSION="$2"; shift 2
      ;;
    --bg)           TUNNEL_MODE="--bg"; shift ;;
    --no-wait)      WAIT_FOR_GPU="0"; shift ;;
    -h|--help)
      sed -n '2,14p' "$0"
      exit 0
      ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

case "$TIER" in
  q8) SETUP_ID="qwen4-ud-q8_k_xl" ; QUANT_LABEL="UD-Q8_K_XL (62.3 GB)" ;;
  q6) SETUP_ID="qwen4-ud-q6_k_xl" ; QUANT_LABEL="UD-Q6_K_XL (52.2 GB)" ;;
  q4)  SETUP_ID="qwen4-ud-q4_k_xl" ; QUANT_LABEL="UD-Q4_K_XL (36.2 GB)" ;;
  iq4) SETUP_ID="qwen4-ud-iq4_xs" ; QUANT_LABEL="UD-IQ4_XS (32.0 GB, 20.5 GB on the GPU)" ;;
  iq2) SETUP_ID="qwen4-ud-iq2_m" ; QUANT_LABEL="UD-IQ2_M (26.6 GB, 15.1 GB on the GPU)" ;;
esac

MODEL_NAME="qwen4-35b-a3b"

if ! command -v "$COLAB_BIN" >/dev/null 2>&1 && [ ! -x "$COLAB_BIN" ]; then
  echo "[start] Error: colab CLI not found at '$COLAB_BIN'." >&2
  echo "[start] Install google-colab-cli or set COLAB_BIN=/path/to/colab." >&2
  exit 1
fi

LOCAL_IS_TTY=0
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  LOCAL_IS_TTY=1
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_CYAN=$'\033[36m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_CYAN=""; C_GREEN=""; C_YELLOW=""
fi

if [ ! -f "$KEY" ]; then
  printf '%s[start]%s Generating ed25519 SSH key at %s ...\n' "$C_CYAN" "$C_RESET" "$KEY"
  mkdir -p "$(dirname "$KEY")"
  ssh-keygen -t ed25519 -N "" -C "colab-cli" -f "$KEY"
fi

# Prevent macOS idle sleep while provisioning and tunneling
if [ "$(uname -s)" = "Darwin" ] && command -v caffeinate >/dev/null 2>&1; then
  caffeinate -i -w $$ >/dev/null 2>&1 &
fi

printf '\n'
printf '%s╭──────────────────────────────────────────────────────────────────────╮%s\n' "$C_CYAN" "$C_RESET"
printf '%s│%s  %sQwen4-35B-A3B · Colab G4 Launcher (Project Maya)%s                  %s│%s\n' \
  "$C_CYAN" "$C_RESET" "$C_BOLD" "$C_RESET" "$C_CYAN" "$C_RESET"
printf '%s╰──────────────────────────────────────────────────────────────────────╯%s\n' "$C_CYAN" "$C_RESET"
printf '  %s%-12s%s %s%s%s\n' "$C_DIM" "Session" "$C_RESET" "$C_BOLD" "$SESSION" "$C_RESET"
if [ "$GPU" = "G4" ]; then
  GPU_DESC="Colab G4 (RTX PRO 6000 Blackwell 96 GB)"
else
  GPU_DESC="Colab ${GPU}"
fi
printf '  %s%-12s%s %s\n' "$C_DIM" "GPU" "$C_RESET" "$GPU_DESC"
printf '  %s%-12s%s %s%s%s\n' "$C_DIM" "Quant" "$C_RESET" "$C_CYAN" "$QUANT_LABEL" "$C_RESET"
printf '  %s%-12s%s %s\n' "$C_DIM" "Context" "$C_RESET" "$CTX"
printf '  %s%-12s%s %s\n' "$C_DIM" "Local Port" "$C_RESET" "$LOCAL_PORT"

create_session() {
  local attempt=1
  local base_delays=(30 45 60 90 120)
  local max_cap="${COLAB_WAIT_CAP:-120}"
  local max_attempts="${COLAB_MAX_ATTEMPTS:-0}"

  printf '\n  %s▸%s Creating new Colab %s session %s%s%s...\n' \
    "$C_YELLOW" "$C_RESET" "$GPU" "$C_BOLD" "$SESSION" "$C_RESET"

  while true; do
    local out rc=0
    # NOTE: never pass --high-mem for G4; G4 already allocates the full 176 GiB RAM / 48 vCPU shape.
    out="$(COLAB_CLI_ASSIGN_RETRIES=0 "$COLAB_BIN" new -s "$SESSION" --gpu "$GPU" 2>&1)" || rc=$?

    if [ "$rc" -eq 0 ] && ! grep -qiE "Error:|Traceback|Service Unavailable|Allocation refused|Backend rejected" <<<"$out"; then
      printf '  %s✓%s Colab %s session %s%s%s allocated (attempt #%s)\n' \
        "$C_GREEN" "$C_RESET" "$GPU" "$C_BOLD" "$SESSION" "$C_RESET" "$attempt"
      return 0
    fi

    local clean_err
    clean_err="$(printf '%s\n' "$out" | sed -E '/^[╭│╰]/d' | tr '\n' ' ' | tr -s ' ')"

    if grep -qiE "Allocation refused|precondition failed|Backend rejected|TooManyAssignmentsError|Too Many Requests|Unauthorized|Forbidden|not entitled|no quota|insufficient|invalid_grant|token.*expired|HTTP[^0-9]*(401|403|429)" <<<"$clean_err"; then
      printf '\n  %s✗%s Colab rejected allocation (hard stop, not retrying):\n' "$C_YELLOW" "$C_RESET" >&2
      printf '%s\n' "$out" >&2
      return 1
    fi

    if [ "$WAIT_FOR_GPU" = "1" ] && grep -qiE "Service[[:space:]]*Unavailable|503|502|504|ReadTimeout|timed out|Temporary|capacity|Resource[[:space:]]*Exhausted" <<<"$clean_err"; then
      if [ "$max_attempts" -gt 0 ] && [ "$attempt" -ge "$max_attempts" ]; then
        printf '\n  %s✗%s Reached COLAB_MAX_ATTEMPTS=%s without a free %s.\n' "$C_YELLOW" "$C_RESET" "$max_attempts" "$GPU" >&2
        return 1
      fi
      local idx=$((attempt - 1))
      if [ "$idx" -ge "${#base_delays[@]}" ]; then
        idx=$((${#base_delays[@]} - 1))
      fi
      local delay="${base_delays[$idx]}"
      if [ "$delay" -gt "$max_cap" ]; then
        delay="$max_cap"
      fi
      attempt=$((attempt + 1))
      printf '  %s busy (503). Retry #%s in %ss... (Ctrl+C to stop)\n' "$GPU" "$attempt" "$delay"
      sleep "$delay"
      continue
    fi

          printf '\n  %s✗%s Failed to create Colab %s session:\n' "$C_YELLOW" "$C_RESET" "$GPU" >&2
    printf '%s\n' "$out" >&2
    return 1
  done
}

session_rc=0
session_check="$("$COLAB_BIN" status -s "$SESSION" 2>&1)" || session_rc=$?
# A CPU session with the same name is left over from a stop. Reuse would give a
# VM with no GPU, so drop it and create a fresh GPU session.
if [ "$session_rc" -eq 0 ] && grep -qiE "Hardware:[[:space:]]*CPU" <<<"$session_check"; then
  printf '  Session %s has no GPU (hardware: CPU). Stopping it first...\n' "$SESSION"
  "$COLAB_BIN" stop -s "$SESSION" >/dev/null 2>&1 || true
  session_rc=1
fi
if [ "$session_rc" -ne 0 ] || grep -qiE "not found|no active sessions|does not exist" <<<"$session_check"; then
  create_session
fi

printf '\n'
if status_out="$("$COLAB_BIN" status -s "$SESSION" 2>&1)"; then
  while IFS= read -r line; do
    if [ -n "$line" ]; then printf '  %s%s%s\n' "$C_DIM" "$line" "$C_RESET"; fi
  done <<< "$status_out"
fi
if usage_out="$("$COLAB_BIN" usage 2>&1)"; then
  while IFS= read -r line; do
    if [ -n "$line" ]; then printf '  %s%s%s\n' "$C_DIM" "$line" "$C_RESET"; fi
  done <<< "$usage_out"
fi

REMOTE_SCRIPT_FILE="$(mktemp)"
trap 'rm -f "$REMOTE_SCRIPT_FILE"' EXIT

cat > "$REMOTE_SCRIPT_FILE" <<'REMOTE_EOF'
set -euo pipefail
SETUP_ID="$1"
CTX="$2"
TIER="$3"
IS_TTY="${4:-0}"
if [ -n "${NO_COLOR:-}" ]; then IS_TTY=0; fi

if [ "$IS_TTY" -eq 1 ]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_CYAN=$'\033[36m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_RED=$'\033[31m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_CYAN=""; C_GREEN=""; C_YELLOW=""; C_RED=""
fi

cleanup_line() {
  if [ "$IS_TTY" -eq 1 ]; then printf '\r\033[K'; fi
}
trap 'cleanup_line; exit 130' INT TERM

fmt_duration() {
  local s="${1:-0}"
  printf '%02d:%02d' $((s / 60)) $((s % 60))
}

step_header() {
  printf '\n%s[%s/5]%s %s%s%s\n' "$C_CYAN$C_BOLD" "$1" "$C_RESET" "$C_BOLD" "$2" "$C_RESET"
}

step_ok() {
  printf '  %s✓%s %s\n' "$C_GREEN" "$C_RESET" "$1"
}

fail_with_log() {
  local msg="$1" logfile="$2" lines="${3:-40}"
  cleanup_line
  printf '  %s✗ %s%s\n' "$C_RED" "$msg" "$C_RESET" >&2
  if [ -f "$logfile" ]; then
    printf 'Last %s lines of %s:\n' "$lines" "$logfile" >&2
    tail -n "$lines" "$logfile" >&2 || true
  fi
  exit 42
}

LAST_DURATION=0
run_with_spinner() {
  local label="$1" logfile="$2"
  shift 2
  local t0=$SECONDS
  "$@" > "$logfile" 2>&1 &
  local pid=$!
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local idx=0
  if [ "$IS_TTY" -eq 1 ]; then
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r\033[K  %s%s%s %s %s%s%s' \
        "$C_CYAN" "${frames[$idx]}" "$C_RESET" "$label" \
        "$C_DIM" "$(fmt_duration $((SECONDS - t0)))" "$C_RESET"
      idx=$(( (idx + 1) % ${#frames[@]} ))
      sleep 0.15
    done
    printf '\r\033[K'
  else
    printf '  %s\n' "$label"
  fi
  local rc=0
  wait "$pid" || rc=$?
  LAST_DURATION=$((SECONDS - t0))
  return "$rc"
}

export PATH="/usr/local/cuda/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
export DEBIAN_FRONTEND=noninteractive

MAYA_DIR=/content/project-maya
MAYA_DATA=/content/Maya-data/models/Qwen4-35B-A3B
MARKER=/content/qwen4-quant.txt
SERVER_LOG=/content/maya-qwen4-server.log
SETUP_LOG=/content/maya-qwen4-setup.log

step_header 1 "Checking tools (git, cmake, ninja, build-essential)"
install_deps() {
  apt-get -qq update
  apt-get -qq install -y git ninja-build cmake build-essential python3-venv
}
need_deps=0
for t in git cmake ninja g++ make; do
  if ! command -v "$t" >/dev/null 2>&1; then need_deps=1; fi
done
if [ "$need_deps" -eq 0 ]; then
  step_ok "Cached"
else
  run_with_spinner "Installing build tools..." /content/qwen4-deps.log install_deps || \
    fail_with_log "Failed to install build tools." /content/qwen4-deps.log 40
  step_ok "Tools ready in $(fmt_duration "$LAST_DURATION")"
fi

step_header 2 "Cloning Project Maya"
if [ -f "$MAYA_DIR/maya.py" ]; then
  step_ok "Cached"
else
  rm -rf "$MAYA_DIR"
  run_with_spinner "Cloning project-maya (~133 MB)..." /content/qwen4-clone.log \
    git clone --depth 1 https://github.com/mw00/project-maya.git "$MAYA_DIR" || \
    fail_with_log "Failed to clone Project Maya." /content/qwen4-clone.log 40
  step_ok "Cloned in $(fmt_duration "$LAST_DURATION")"
fi

step_header 3 "Setting up Qwen4-35B-A3B (${SETUP_ID}): build maya-qwen4moe, download, config"
prev=""
if [ -f "$MARKER" ]; then prev="$(cat "$MARKER")"; fi
if [ -n "$prev" ] && [ "$prev" != "$SETUP_ID" ]; then
  printf '  %s▸%s Quant changed (%s -> %s): removing the previous model files\n' \
    "$C_CYAN" "$C_RESET" "$prev" "$SETUP_ID"
  rm -rf "$MAYA_DATA"
fi
echo "$SETUP_ID" > "$MARKER"

prepare_venv() {
  # maya.sh makes its own .venv and needs python3 with venv+ensurepip; Colab's
  # python3 (/usr/local, 3.13) has no ensurepip. Seed the venv with uv instead.
  if "$MAYA_DIR/.venv/bin/python" -m pip --version >/dev/null 2>&1; then return 0; fi
  rm -rf "$MAYA_DIR/.venv"
  apt-get -qq install -y python3-venv python3.12-venv python3-pip >/dev/null 2>&1 || true
  if ! command -v uv >/dev/null 2>&1; then
    (python3 -m pip install -q -U uv || pip3 install -q -U uv) || true
  fi
  if command -v uv >/dev/null 2>&1; then
    cd "$MAYA_DIR" && uv venv --seed .venv
  fi
}

setup_maya() {
  prepare_venv
  cd "$MAYA_DIR"
  # --download-model: --yes alone only prints the download commands, it does not run them.
  ./maya.sh --setup --model "$SETUP_ID" --yes --download-model --no-start \
    --context "$CTX" --port 8090 --host 127.0.0.1 < /dev/null
}

CFG_PATH="$(ls -1 "$MAYA_DIR"/maya-qwen4*.json 2>/dev/null | head -1 || true)"
if [ -x "$MAYA_DIR/build/maya-qwen4moe" ] && [ -n "$CFG_PATH" ]; then
  step_ok "Cached (engine and $CFG_PATH)"
else
  run_with_spinner "Building the engine and downloading the GGUF quant (long)..." "$SETUP_LOG" setup_maya || \
    fail_with_log "Project Maya setup failed." "$SETUP_LOG" 60
  CFG_PATH="$(ls -1 "$MAYA_DIR"/maya-qwen4*.json 2>/dev/null | head -1 || true)"
  if [ -z "$CFG_PATH" ]; then
    fail_with_log "Setup finished without a Qwen4 config." "$SETUP_LOG" 60
  fi
  step_ok "Engine, weights and config ready in $(fmt_duration "$LAST_DURATION")"
fi

step_header 4 "Starting the Maya server on 127.0.0.1:8090"
pkill -f "serve/server.py" 2>/dev/null || true
pkill -f "maya.py --config" 2>/dev/null || true
sleep 1

cd "$MAYA_DIR"
nohup "$MAYA_DIR/.venv/bin/python" "$MAYA_DIR/maya.py" \
  --config "$CFG_PATH" \
  --port 8090 \
  >> "$SERVER_LOG" 2>&1 < /dev/null &
srv_pid=$!
step_ok "Maya started (PID $srv_pid), log: $SERVER_LOG"

step_header 5 "Loading Qwen4-35B-A3B (${TIER}) into 96 GB VRAM"
ready=0
t0=$SECONDS
last_probe=-1
last_log=0
frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
idx=0

if [ "$IS_TTY" -eq 0 ]; then
  printf '  Waiting for the model (first load can take a few minutes)...\n'
fi

while true; do
  elapsed=$((SECONDS - t0))
  if ! kill -0 "$srv_pid" 2>/dev/null; then
    fail_with_log "Maya exited during load." "$SERVER_LOG" 50
  fi
  if [ "$elapsed" -ge 1800 ]; then
    break
  fi
  if [ "$last_probe" -lt 0 ] || [ $((elapsed - last_probe)) -ge 3 ]; then
    last_probe=$elapsed
    if curl -sf http://127.0.0.1:8090/v1/models >/dev/null 2>&1; then
      ready=1
      break
    fi
  fi
  if [ "$IS_TTY" -eq 1 ]; then
    printf '\r\033[K  %s%s%s Loading model... %s%s%s' \
      "$C_CYAN" "${frames[$idx]}" "$C_RESET" "$C_DIM" "$(fmt_duration "$elapsed")" "$C_RESET"
    idx=$(( (idx + 1) % ${#frames[@]} ))
    sleep 0.2
  else
    if [ "$elapsed" -gt 0 ] && [ $((elapsed / 30)) -gt "$last_log" ]; then
      last_log=$((elapsed / 30))
      printf '  still loading... (%s)\n' "$(fmt_duration "$elapsed")"
    fi
    sleep 3
  fi
done

cleanup_line
if [ "$ready" -ne 1 ]; then
  fail_with_log "Maya did not become ready within 1800s." "$SERVER_LOG" 50
fi
step_ok "Model ready in $(fmt_duration "$((SECONDS - t0))")"
REMOTE_EOF

run_remote_provision() {
  local max_ssh_tries=4
  local ssh_try=1
  local ssh_bin="${SSH_BIN:-ssh}"

  while [ "$ssh_try" -le "$max_ssh_tries" ]; do
    local rc=0
    # A broken first try leaves the runtime thinking an ssh client is still
    # connected (HTTP 429). Only --force clears that, so use it on retries.
    local proxy="${COLAB_BIN} ssh --proxy-mode -s ${SESSION} -i ${KEY}"
    if [ "$ssh_try" -ge 2 ]; then proxy="${proxy} --force"; fi
    "$ssh_bin" -i "$KEY" \
      -o "ProxyCommand=${proxy}" \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o ServerAliveInterval=20 \
      -o ServerAliveCountMax=6 \
      -o ConnectTimeout=25 \
      root@colab \
      "bash -s -- $(printf '%q ' "$SETUP_ID" "$CTX" "$TIER" "$LOCAL_IS_TTY")" \
      < "$REMOTE_SCRIPT_FILE" || rc=$?

    if [ "$rc" -eq 0 ]; then
      return 0
    fi
    if [ "$rc" -eq 42 ] || [ "$rc" -eq 130 ]; then
      return "$rc"
    fi

    if [ "$ssh_try" -lt "$max_ssh_tries" ]; then
      local st_rc=0 st_out
      st_out="$("$COLAB_BIN" status -s "$SESSION" 2>&1)" || st_rc=$?
      if [ "$st_rc" -ne 0 ] || grep -qiE "not found|no active sessions|does not exist" <<<"$st_out"; then
        printf '\n  %s✗%s Colab session %s%s%s is no longer active.\n' \
          "$C_YELLOW" "$C_RESET" "$C_BOLD" "$SESSION" "$C_RESET" >&2
        if [ "$WAIT_FOR_GPU" = "1" ]; then
          printf '  %s▸%s Re-allocating G4 session...\n' "$C_YELLOW" "$C_RESET"
          create_session
          ssh_try=$((ssh_try + 1))
          continue
        fi
        return 1
      fi

      local wait_s=$((ssh_try * 5))
      printf '\n  %s▸%s SSH/WebSocket interrupted (rc=%s). Reconnecting (%s/%s) in %ss...\n' \
        "$C_YELLOW" "$C_RESET" "$rc" "$ssh_try" "$max_ssh_tries" "$wait_s" >&2
      sleep "$wait_s"
    fi
    ssh_try=$((ssh_try + 1))
  done

  printf '\n  %s✗%s Could not complete SSH provisioning after %s attempts.\n' \
    "$C_YELLOW" "$C_RESET" "$max_ssh_tries" >&2
  printf '  If the Colab VM is still running, stop billing with: %s/stop.sh %s %s\n' \
    "$SCRIPT_DIR" "$SESSION" "$LOCAL_PORT" >&2
  return 1
}

run_remote_provision
rm -f "$REMOTE_SCRIPT_FILE"

METAFILE="/tmp/colab-tunnel-${SESSION}-${LOCAL_PORT}.env"
cat > "$METAFILE" <<EOF
MODEL_TIER="${TIER}"
MODEL_CTX="${CTX}"
MODEL_NAME="${MODEL_NAME}"
REMOTE_PORT="${REMOTE_PORT}"
EOF

export MODEL_TIER="$TIER"
export MODEL_CTX="$CTX"
export MODEL_NAME="$MODEL_NAME"
export REMOTE_PORT
exec "${SCRIPT_DIR}/tunnel.sh" "$SESSION" "$LOCAL_PORT" "$TUNNEL_MODE"
