#!/usr/bin/env bash
# One-command launcher for Qwen4-35B-A3B-UNCENSORED (dealignai GGUF) on Google
# Colab. It creates the Colab GPU session, downloads a llama.cpp CUDA build and
# the chosen GGUF files from Hugging Face, starts llama-server on remote :8090,
# and opens an SSH port-forward to http://127.0.0.1:<PORT>/v1.
#
# This folder uses llama.cpp directly. The sibling folder colab-g4-qwen4 uses the
# Project Maya engine for the base Qwen4 model.
#
# Usage:
#   ./start.sh [q8|q6|q4|iq2] [--gpu G4|H100|A100|L4] [--ctx 131072]
#              [--port 18300] [--session qwen4u] [--bg] [--no-wait]
#              [--no-vision] [--no-mtp]
#
# Examples:
#   ./start.sh                      # Q4_K_M (35 GiB), G4, 131K
#   ./start.sh iq2 --gpu L4 --ctx 32768   # 21 GiB file, 24 GB card
#   ./start.sh q8 --ctx 262144 --bg
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COLAB_BIN="${COLAB_BIN:-$HOME/.local/bin/colab}"
KEY="${COLAB_SSH_KEY:-$HOME/.ssh/id_ed25519_colab}"

TIER="q4"
GPU="G4"
CTX="131072"
LOCAL_PORT="18300"
REMOTE_PORT="8090"
SESSION="qwen4u"
TUNNEL_MODE="fg"
WAIT_FOR_GPU="1"
WANT_VISION="1"
WANT_MTP="1"

while [ $# -gt 0 ]; do
  case "$1" in
    q8|q6|q4|iq2) TIER="$1"; shift ;;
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
    --bg)        TUNNEL_MODE="--bg"; shift ;;
    --no-wait)   WAIT_FOR_GPU="0"; shift ;;
    --no-vision) WANT_VISION="0"; shift ;;
    --no-mtp)    WANT_MTP="0"; shift ;;
    -h|--help)
      sed -n '2,21p' "$0"
      exit 0
      ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

MAIN_FILE=""
MTP_FILE=""
QUANT_LABEL=""
GPU_HINT=""
case "$TIER" in
  q8)
    MAIN_FILE="Qwen4-35B-A3B-Q8_0.gguf"
    MTP_FILE="mtp-Qwen4-35B-A3B-Q8_0.gguf"
    QUANT_LABEL="Q8_0 (56 GiB, needs a 96 GB card)"
    GPU_HINT="G4"
    ;;
  q6)
    MAIN_FILE="Qwen4-35B-A3B-Q6_K.gguf"
    MTP_FILE="mtp-Qwen4-35B-A3B-Q8_0.gguf"
    QUANT_LABEL="Q6_K (48 GiB, needs a 96 GB card)"
    GPU_HINT="G4"
    ;;
  q4)
    MAIN_FILE="Qwen4-35B-A3B-Q4_K_M.gguf"
    MTP_FILE="mtp-Qwen4-35B-A3B-Q4_K_M.gguf"
    QUANT_LABEL="Q4_K_M (35 GiB, needs a 96 GB card or 32 GB of RAM)"
    GPU_HINT="G4"
    ;;
  iq2)
    MAIN_FILE="Qwen4-35B-A3B-IQ2_XXS.gguf"
    MTP_FILE="mtp-Qwen4-35B-A3B-Q4_K_M.gguf"
    QUANT_LABEL="IQ2_XXS (21 GiB, fits a 24 GB card)"
    GPU_HINT="L4"
    ;;
esac

MODEL_NAME="qwen4-35b-a3b-uncensored"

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

printf '\n'
printf '%s╭──────────────────────────────────────────────────────────────────────╮%s\n' "$C_CYAN" "$C_RESET"
printf '%s│%s  %sQwen4-35B-A3B-UNCENSORED · Colab launcher (llama.cpp)%s       %s│%s\n' \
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
if [ "$GPU" = "L4" ] && [ "$TIER" != "iq2" ]; then
  printf '  %s▸ %s on L4 needs more VRAM than 24 GB. Use %s or switch to iq2.%s\n' \
    "$C_YELLOW" "$QUANT_LABEL" "$GPU_HINT" "$C_RESET"
fi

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
MAIN_FILE="$1"
MTP_FILE="$2"
CTX="$3"
IS_TTY="${4:-0}"
WANT_VISION="${5:-1}"
WANT_MTP="${6:-1}"
MODEL_ALIAS="$7"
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
fmt_gib() {
  awk -v b="$1" 'BEGIN { printf "%.1f GiB", b / 1073741824 }'
}

step_header() {
  printf '\n%s[%s/4]%s %s%s%s\n' "$C_CYAN$C_BOLD" "$1" "$C_RESET" "$C_BOLD" "$2" "$C_RESET"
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

LLAMA_BUILD="${LLAMA_BUILD:-b13171}"
LLAMA_TAR="llama-${LLAMA_BUILD}-bin-ubuntu-cuda-12.8-x64.tar.gz"
CUDART_TAR="cudart-llama-${LLAMA_BUILD}-bin-ubuntu-cuda-12.8-x64.tar.gz"
RELEASE_URL="https://github.com/ggml-org/llama.cpp/releases/download/${LLAMA_BUILD}"
HF_URL="https://huggingface.co/dealignai/Qwen4-35B-A3B-UNCENSORED-GGUF/resolve/main"
MMPROJ_FILE="mmproj-Qwen4-35B-A3B-BF16.gguf"

LLAMA_DIR=/content/llama.cpp
MODELS_DIR=/content/models/qwen4-uncensored
SERVER_LOG=/content/llama-server.log
READY_LOG=/content/llama-download.log
MARKER=/content/qwen4u-files.txt

step_header 1 "Checking curl"
if command -v curl >/dev/null 2>&1; then
  step_ok "Cached"
else
  run_with_spinner "Installing curl..." /content/qwen4u-deps.log \
    bash -c 'apt-get -qq update && apt-get -qq install -y curl ca-certificates' || \
    fail_with_log "Failed to install curl." /content/qwen4u-deps.log 30
  step_ok "curl ready"
fi

step_header 2 "Getting the llama.cpp CUDA build (${LLAMA_BUILD})"
BIN="$(find "$LLAMA_DIR" -maxdepth 3 -type f -name llama-server 2>/dev/null | head -1 || true)"
if [ -n "$BIN" ]; then
  step_ok "Cached ($BIN)"
else
  mkdir -p "$LLAMA_DIR"
  download_llama() {
    cd "$LLAMA_DIR"
    curl -fL --retry 3 --retry-delay 5 --silent --show-error -O "$RELEASE_URL/$LLAMA_TAR"
    curl -fL --retry 3 --retry-delay 5 --silent --show-error -O "$RELEASE_URL/$CUDART_TAR"
    tar -xzf "$LLAMA_TAR"
    tar -xzf "$CUDART_TAR"
  }
  run_with_spinner "Downloading llama.cpp + CUDA runtime (about 300 MB)..." "$READY_LOG" download_llama || \
    fail_with_log "llama.cpp download failed." "$READY_LOG" 40
  BIN="$(find "$LLAMA_DIR" -maxdepth 3 -type f -name llama-server 2>/dev/null | head -1 || true)"
  if [ -z "$BIN" ]; then
    fail_with_log "The archive has no llama-server binary." "$READY_LOG" 20
  fi
  chmod +x "$BIN"
  step_ok "Ready in $(fmt_duration "$LAST_DURATION") ($BIN)"
fi
# The CUDA runtime ships in its own folder (cudart-llama-*). Without it the
# ggml-cuda backend fails to load and llama-server runs on the CPU at about 8
# tok/s. Both folders must be on the library path.
CUDART_DIR="$(find "$LLAMA_DIR" -maxdepth 2 -type d -name 'cudart-*' 2>/dev/null | head -1 || true)"
if [ -z "$CUDART_DIR" ]; then
  printf '  %s!%s No cudart folder found next to the build.\n' "$C_YELLOW" "$C_RESET"
fi
export LD_LIBRARY_PATH="$(dirname "$BIN"):${CUDART_DIR:+$CUDART_DIR:}/usr/local/cuda/lib64:${LD_LIBRARY_PATH:-}"
DEVICES="$("$BIN" --list-devices 2>&1 || true)"
if ! grep -qE 'CUDA[0-9]' <<<"$DEVICES"; then
  printf '  %s✗%s llama.cpp found no CUDA device:\n' "$C_RED" "$C_RESET" >&2
  printf '%s\n' "$DEVICES" >&2
  if [ "${ALLOW_CPU:-0}" != "1" ]; then
    printf '  The model would run on the CPU (about 8 tok/s). Set ALLOW_CPU=1 to accept that.\n' >&2
    exit 42
  fi
fi
printf '  %sDevices:%s %s\n' "$C_DIM" "$C_RESET" "$(printf '%s' "$DEVICES" | tr '\n' ' ' | tr -s ' ')"

step_header 3 "Downloading the model files"
mkdir -p "$MODELS_DIR"
prev=""
if [ -f "$MARKER" ]; then prev="$(cat "$MARKER")"; fi
want="$MAIN_FILE vision=$WANT_VISION mtp=$WANT_MTP"
if [ -n "$prev" ] && [ "$prev" != "$want" ]; then
  printf '  %s▸%s File set changed (%s -> %s): removing the old files\n' \
    "$C_CYAN" "$C_RESET" "$prev" "$want"
  rm -rf "$MODELS_DIR"
  mkdir -p "$MODELS_DIR"
fi

fetch_file() {
  local name="$1"
  local dest="$MODELS_DIR/$name"
  if [ -s "$dest" ] && [ "$(stat -c%s "$dest")" -gt 1000000 ]; then
    printf '  %s✓%s %s (cached, %s)\n' "$C_GREEN" "$C_RESET" "$name" "$(fmt_gib "$(stat -c%s "$dest")")"
    return 0
  fi
  if ! curl -fL --retry 3 --retry-delay 5 -C - --silent --show-error -o "$dest.part" "$HF_URL/$name"; then
    rm -f "$dest.part"
    fail_with_log "Download failed: $name" /dev/null 0
  fi
  mv "$dest.part" "$dest"
  printf '  %s✓%s %s (%s)\n' "$C_GREEN" "$C_RESET" "$name" "$(fmt_gib "$(stat -c%s "$dest")")"
}

run_with_spinner "Downloading $MAIN_FILE (this is the long step)..." "$READY_LOG" fetch_file "$MAIN_FILE" || \
  fail_with_log "Download failed: $MAIN_FILE" "$READY_LOG" 40
if [ "$WANT_MTP" = "1" ]; then
  run_with_spinner "Downloading $MTP_FILE..." "$READY_LOG" fetch_file "$MTP_FILE" || \
    fail_with_log "Download failed: $MTP_FILE" "$READY_LOG" 40
fi
if [ "$WANT_VISION" = "1" ]; then
  run_with_spinner "Downloading $MMPROJ_FILE..." "$READY_LOG" fetch_file "$MMPROJ_FILE" || \
    fail_with_log "Download failed: $MMPROJ_FILE" "$READY_LOG" 40
fi
printf '%s' "$want" > "$MARKER"
step_ok "Files are in $MODELS_DIR"

step_header 4 "Starting llama-server on 127.0.0.1:8090"
pkill -f "llama-server" 2>/dev/null || true
sleep 1
: > "$SERVER_LOG"
SRV_PID=""

BASE_ARGS=(-m "$MODELS_DIR/$MAIN_FILE" -c "$CTX" -ngl 999 -np 1 --jinja
  --alias "$MODEL_ALIAS" --host 127.0.0.1 --port 8090
  --temp 1.0 --top-p 0.95 --top-k 20)

# Variant order: the full set from the model card first, then less. A build that
# does not know a flag exits at once, and the next variant runs instead.
VARIANTS=()
if [ "$WANT_MTP" = "1" ] && [ "$WANT_VISION" = "1" ]; then
  VARIANTS+=("-md $MODELS_DIR/$MTP_FILE --mmproj $MODELS_DIR/$MMPROJ_FILE --spec-type draft-mtp --spec-draft-n-max 3 --load-mode mmap --lazy-mode on -fa on")
  VARIANTS+=("-md $MODELS_DIR/$MTP_FILE --mmproj $MODELS_DIR/$MMPROJ_FILE --spec-type draft-mtp --spec-draft-n-max 3 -fa on")
fi
if [ "$WANT_MTP" = "1" ]; then
  VARIANTS+=("-md $MODELS_DIR/$MTP_FILE --spec-type draft-mtp --spec-draft-n-max 3 -fa on")
fi
if [ "$WANT_VISION" = "1" ]; then
  VARIANTS+=("--mmproj $MODELS_DIR/$MMPROJ_FILE -fa on")
fi
VARIANTS+=("-fa on")
VARIANTS+=("")

wait_ready() {
  local limit="$1" i
  for ((i = 0; i < limit; i++)); do
    if ! kill -0 "$SRV_PID" 2>/dev/null; then return 2; fi
    if curl -sf -m 2 http://127.0.0.1:8090/v1/models >/dev/null 2>&1; then return 0; fi
    sleep 2
  done
  return 1
}

READY=0
USED_VARIANT=""
T_LOAD=$SECONDS
for variant in "${VARIANTS[@]}"; do
  label="${variant:-plain}"
  printf '  %s▸%s Trying: %s%s%s\n' "$C_YELLOW" "$C_RESET" "$C_DIM" "$label" "$C_RESET"
  # shellcheck disable=SC2086
  nohup "$BIN" "${BASE_ARGS[@]}" $variant >> "$SERVER_LOG" 2>&1 < /dev/null &
  SRV_PID=$!
  wait_ready 40
  rc=$?
  if [ "$rc" -eq 0 ]; then
    READY=1
    USED_VARIANT="$label"
    break
  fi
  kill "$SRV_PID" 2>/dev/null || true
  sleep 1
  printf '  %s✗%s That variant did not start. Next one.\n' "$C_RED" "$C_RESET"
done

if [ "$READY" -ne 1 ]; then
  fail_with_log "llama-server did not answer on /v1/models." "$SERVER_LOG" 60
fi
step_ok "Model ready in $(fmt_duration $((SECONDS - T_LOAD)))"
printf '  %sLoaded with:%s %s\n' "$C_DIM" "$C_RESET" "$USED_VARIANT"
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
      "bash -s -- $(printf '%q ' "$MAIN_FILE" "$MTP_FILE" "$CTX" "$LOCAL_IS_TTY" "$WANT_VISION" "$WANT_MTP" "$MODEL_NAME")" \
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
          printf '  %s▸%s Re-allocating %s session...\n' "$C_YELLOW" "$C_RESET" "$GPU"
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
MODEL_GPU="${GPU}"
EOF

export MODEL_TIER="$TIER"
export MODEL_CTX="$CTX"
export MODEL_NAME="$MODEL_NAME"
export REMOTE_PORT
exec "${SCRIPT_DIR}/tunnel.sh" "$SESSION" "$LOCAL_PORT" "$TUNNEL_MODE"
