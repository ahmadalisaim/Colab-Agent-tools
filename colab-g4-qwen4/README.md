<div align="center">

# Qwen4-35B-A3B on Google Colab G4

**35B MoE (3B active), 1M-token context**, on the **Project Maya** Qwen4 engine (`maya-qwen4moe`), on a single **RTX PRO 6000 Blackwell (96 GB)**, tunneled straight to `127.0.0.1` on your machine.

[Reference configs](configs/)

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](../LICENSE)
[![GPU](https://img.shields.io/badge/target-Colab%20G4%20(RTX%20PRO%206000%2096GB)-76b900.svg)](https://x.com/superalesha)
[![Rate](https://img.shields.io/badge/burn%20rate-10.05%20CU%2Fhr-blue.svg)](#compute-units--cost)

</div>

---

One-command launcher for [Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) on **Google Colab G4**. It provisions the G4 VM, clones **Project Maya**, builds `maya-qwen4moe` for `sm_120`, runs Maya's own setup (`--yes --no-start`) to download and sha256-check a Qwen4 GGUF quant plus the MTP drafter, engram table and vision projector, writes the engine config, starts the OpenAI/Anthropic server on the VM, and opens a self-healing SSH port-forward to `http://127.0.0.1:18100`.

Once the tunnel passes a live `200 OK` check on `/v1/models`, it prints your local endpoints, model name, copy-pasteable `OPENAI_*` and Claude Code env snippets, and the stop command.

This is the sibling of [colab-g4-glm53](../colab-g4-glm53). Same launcher, tunnel and stop scripts, same engine project. The model differs: GLM-5.3-Flash runs the `maya` engine on EXL3 packs, Qwen4-35B-A3B runs its own engine `maya-qwen4moe` on unsloth's GGUF quants, read in place with no pack step.

**Measured on Colab L4** (22.5 GB VRAM, 52 GB RAM), UD-IQ4_XS, 32K context, drafting `auto`, thinking off: **about 62 tok/s decode**, and **778-1,717 tok/s prefill** for 288-2,334 input tokens (2026-12-12). The numbers come from the engine `timings` block, read by the [speed test page](#speed-test-page-input-and-output-toks). Not measured on G4 yet. The sizes below come from Project Maya's [docs/QWEN4.md](https://github.com/mw00/project-maya/blob/main/docs/QWEN4.md).

**Licence:** Project Maya is MIT, but the Qwen4 engine (`src/qwen4moe/`, `tools/qwen4moe_*.py`, `cmake/qwen4moe.cmake`) is under the **Project Maya Attribution License 1.0**, not MIT. A program built on it must display the notice _Qwen4 engine by Peasant Smith / Project Maya - https://github.com/mw00/project-maya_. The engine and the dashboard show it; keep it if you redistribute.

## Prerequisites

- **Google Colab** account with Compute Units (Colab Pro, Google AI Pro, or Google AI Ultra).
- **`google-colab-cli`** (`colab`) installed and authenticated on your machine (checked at `~/.local/bin/colab` by default, or override with `COLAB_BIN=/path/to/colab`).
- Standard local tools: `bash`, `ssh`, `ssh-keygen`, `curl`.

If you do not have an `ed25519` key at `~/.ssh/id_ed25519_colab`, `start.sh` / `tunnel.sh` generates one automatically.

---

## Complete process after a fresh clone

This is the whole path from a new computer to a model that answers. Steps 1 to 3 are setup and you do them once. Every run after that is steps 4 to 8. The commands work in **Git Bash** on Windows and in a normal shell on macOS and Linux.

### 1. Install the local tools (once)

You need `git`, `bash`, `ssh`, `ssh-keygen`, `curl`, **bun** and the **Colab CLI**.

On Windows, install [Git for Windows](https://git-scm.com/download/win). It gives you Git Bash with `bash`, `ssh`, `ssh-keygen` and `curl`.

bun:

```bash
# macOS / Linux
curl -fsSL https://bun.sh/install | bash

# Windows, in PowerShell
powershell -c "irm bun.sh/install.ps1 | iex"
```

The Colab CLI comes from `uv`:

```bash
# macOS / Linux
curl -LsSf https://astral.sh/uv/install.sh | sh

# Windows, in PowerShell
powershell -c "irm https://astral.sh/uv/install.ps1 | iex"

# both
uv tool install google-colab-cli
```

This puts `colab` in `~/.local/bin/` (`colab.exe` on Windows). If the scripts say `colab CLI not found`, set the full path:

```bash
export COLAB_BIN="$HOME/.local/bin/colab.exe"   # Windows
export COLAB_BIN="$HOME/.local/bin/colab"       # macOS / Linux
```

### 2. Sign in to Colab (once)

```bash
colab sessions
```

The first call opens a browser window and asks for your Google account. After that:

```bash
colab usage     # balance, hourly rate, active assignments
```

`colab logout` signs you out later.

### 3. Get the project

```bash
git clone https://github.com/ahmadalisaim/Colab-Agent-tools.git
cd Colab-Agent-tools/colab-g4-qwen4
```

On Windows, run the scripts with `bash ./run.sh` if `./run.sh` gives `Permission denied`.

### 4. Start the page and the VM

```bash
./run.sh
```

This starts the page on `http://127.0.0.1:18200`, creates the Colab session, and asks the page to load the model. **Keep this window open.** The page and the tunnel belong to it.

It uses `iq4` on an **L4** with **131K** context. To change that, put the setting in front of the command:

```bash
TIER=q8 GPU=G4 ./run.sh                        # 96 GB card, UD-Q8_K_XL
CTX=32768 ./run.sh                             # smaller cache on a 24 GB card
SPEED_PORT=18300 ./run.sh                      # another port for the page
```

### 5. Watch the first start

The first start on a new VM downloads the weights, so expect **20-40 minutes**. The page shows the launcher log and `VM starting…`. Readiness is a `200 OK` on `http://127.0.0.1:18100/v1/models`.

### 6. Use the model

- Speed test page: `http://127.0.0.1:18200`. Pick an input size, press **Run test**, read the input (prefill) and output (decode) speeds.
- Maya chat: press **Open Maya chat** next to the VM button, or open `http://127.0.0.1:18100/`.
- OpenAI clients: base URL `http://127.0.0.1:18100/v1`, key `sk-local`, model `qwen4-35b-a3b`.
- Anthropic clients: base URL `http://127.0.0.1:18100`, token `sk-local`.

### 7. The one button

The button on the page reads **Start VM** when nothing runs and **Stop VM** when the VM is up. After a start it shows the log until the model answers.

### 8. Stop when you finish

Press **Stop VM**, or run:

```bash
./stop.sh
```

This ends billing and deletes the VM disk, so the next start downloads the weights again. `./stop.sh` also prints `colab sessions` and `colab usage`; the rate must read `0.00/hr` with `0 active assignments`.

### If something goes wrong

| What you see | What it means | What to do |
|---|---|---|
| `L4 busy (503). Retry #n` | Colab has no free card now | Wait; the launcher retries by itself and stops asking after a while |
| `Backend rejected accelerator` | Your account has no quota for that GPU | Use the default L4 |
| `colab CLI not found` | The CLI is not on `PATH` | Set `COLAB_BIN` to the full path (step 1) |
| `Permission denied` on `./run.sh` | The file is not marked as a program | Run `bash ./run.sh` |
| `Cannot reach http://127.0.0.1:18100` | The tunnel is down or the model is loading | Look at the page log; press the button again |
| The page says `VM stopped` after a start | The launcher failed | Press the button and read the log in the page |

---

## Quick start

```bash
git clone https://github.com/ahmadalisaim/Colab-Agent-tools.git
cd Colab-Agent-tools/colab-g4-qwen4

# One file: VM, model, tunnel and the speed test page
./run.sh
```

`run.sh` needs `bun`. It starts the page on `http://127.0.0.1:18200`, asks the page to bring up the VM (iq4 on L4, 131K), waits for the model, and prints the URLs. Keep the window open: the page and the tunnel belong to it. The VM keeps billing until you press the VM button on the page or run `./stop.sh`.

Use the launcher directly for another tier, card or context:

```bash
# Default: G4, UD-Q8_K_XL (62.3 GB download), 131K context, foreground tunnel
./start.sh

# Smaller, faster to download: UD-Q6_K_XL (52.2 GB) or UD-Q4_K_XL (36.2 GB)
./start.sh q6
./start.sh q4

# 24 GB card (Colab L4): the small quants, 32K context
./start.sh iq4 --gpu L4 --ctx 32768
./start.sh iq2 --gpu L4 --ctx 32768

# Another accelerator, and 262K context in the background
./start.sh q4 --gpu A100 --ctx 262144 --bg
```

All three scripts resolve their own directory via `SCRIPT_DIR`, so you can also invoke them from any working directory.

### Cold start

A cold start allocates the G4 VM, installs build tools, clones Project Maya, builds `maya-qwen4moe` and its ggml, downloads the quant (62.3 GB on the default tier), verifies every file by sha256, then loads the model. Expect roughly **25-40 minutes** for the first run and **3-6 minutes** for a later start in the same VM (the clone, build, venv and weights are cached under `/content`). These are estimates from the download and build sizes, not measured on Colab.

### Reconnect the tunnel

If your laptop sleeps or the WebSocket drops while the Colab VM is still running:

```bash
./tunnel.sh qwen4 18100
# or in the background:
./tunnel.sh qwen4 18100 --bg
```

### Stop everything (always run when done!)

```bash
./stop.sh
```

`stop.sh` kills the tunnel first, then calls `colab stop -s qwen4` to end billing, then runs `colab sessions` and `colab usage` so you can verify the usage rate is back to `0.00/hr`.

The order matters. A tunnel that reconnects starts a new Colab session with the same name. That session has no GPU, but it still bills a little. `stop.sh` kills the tunnel and the ssh port-forward, and stops the session again if it is still listed. `start.sh` also drops a CPU session with the same name before it asks for a GPU one. The speed page counts only a session with a GPU as `VM running`.

---

## Quants

All from [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) at Maya's pinned revision. Sizes are Project Maya's, GB.

| Flag | Setup id | Main files on the GPU | Engram table (RAM) | Download |
|---|---|---:|---:|---:|
| `q8` *(default)* | `qwen4-ud-q8_k_xl` | 40.5 | 21.8 | 62.3 |
| `q6` | `qwen4-ud-q6_k_xl` | 30.5 | 21.8 | 52.2 |
| `q4` | `qwen4-ud-q4_k_xl` | 24.7 | 11.5 | 36.2 |
| `iq4` *(24 GB cards)* | `qwen4-ud-iq4_xs` | 20.5 | 11.5 | 32.0 |
| `iq2` *(24 GB cards)* | `qwen4-ud-iq2_m` | 15.1 | 11.5 | 26.6 |

- On a 96 GB card every tier fits fully in VRAM with room for the context cache, the 2 GB MTP drafter and the 0.9 GB vision projector. The engram table stays in host RAM; Colab G4 has 176 GiB.
- On an L4 (22.5 GB of VRAM) only `iq4` and `iq2` are sensible. What VRAM does not hold, Maya keeps in RAM or on the disk. The measured L4 run above uses `iq4` at 32K. 131K is the model's own default and also fits: the cache of the ten attention layers grows by about 1.1 GiB from 32K to 131K, so fewer experts stay in VRAM and decode can be a little slower. Measure it on the page with `CTX=131072`.
- The launcher records the chosen quant in `/content/qwen4-quant.txt`. Changing the flag removes the old model files first, because two tiers do not fit together on the 236 GB `/content` disk.
- Any other Maya setup id works too: `./start.sh` takes `q8`, `q6` or `q4`; for the rest, edit `SETUP_ID` in `start.sh` (for example `qwen4-ud-iq4_xs`, `qwen4-q8_0`, `qwen4-gsq-rco-iq3_s`).

## Compute Units & cost

Colab G4 burn rate, as measured for the GLM-5.3-Flash setup: **10.05 CU/hr**.

| Plan | Included monthly quota | G4 runtime per month |
|---|---:|---:|
| **Google AI Pro** | 200 CU / mo | **~19.9 hours** |
| **Google AI Ultra** *(1,000 CU tier)* | 1,000 CU / mo | **~99.5 hours** |
| **Google AI Ultra** *(2,000 CU tier)* | 2,000 CU / mo | **~199.0 hours** |

---

## Connecting harnesses and clients

Once `tunnel.sh` reports `200 OK` on `http://127.0.0.1:18100/v1/models`:

- **OpenAI Base URL:** `http://127.0.0.1:18100/v1` (`/v1/chat/completions`, `/v1/responses`)
- **Anthropic Base URL:** `http://127.0.0.1:18100` (`/v1/messages`, with thinking blocks and tool calls)
- **Web UI + Maya monitor:** `http://127.0.0.1:18100/`
- **API Key:** any non-empty string, e.g. `sk-local`
- **Model Name:** `qwen4-35b-a3b` (the id the engine reports; Maya accepts any string)

### OpenAI SDK / OpenCode / Codex

```bash
export OPENAI_BASE_URL="http://127.0.0.1:18100/v1"
export OPENAI_API_KEY="sk-local"
export OPENAI_MODEL="qwen4-35b-a3b"
```

### Claude Code

```bash
ANTHROPIC_BASE_URL="http://127.0.0.1:18100" \
ANTHROPIC_AUTH_TOKEN="sk-local" \
ANTHROPIC_MODEL="qwen4-35b-a3b" \
claude
```

### Quick health check

```bash
curl -s http://127.0.0.1:18100/v1/models
```

### Thinking levels

Qwen4 thinks by default (`reasoning_effort=high`). The engine takes four levels: `off` (also `none`, `minimal`), `low`, `high`, `max` (`xhigh`); `medium` is read as high. Thinking comes back as `reasoning_content` on the OpenAI API, as reasoning items on `/v1/responses`, and as thinking blocks on `/v1/messages`.

Sampling: thinking mode uses `temperature=1.0`, `top_p=0.95`, `top_k=20`; with thinking off use `temperature=0.7`, `top_p=0.8`, `top_k=20`, `presence_penalty=1.5`. The config Maya writes already carries the model's own defaults.

Reference configs are in [`configs/`](configs/).

---

## Speed test page (input and output tok/s)

[`speedtest/`](speedtest/) is a small local page that measures prefill (input) and decode (output) speed of the running model. It has one HTML file and one Bun server. No build, no packages.

The page also starts and stops the VM, so it owns the whole run:

- **One VM button.** It says **Start VM** when nothing runs, and **Stop VM** when the VM or a leftover session exists. Start runs `start.sh` in the background and keeps the tunnel open.
- **Stop** asks first, because it ends billing and deletes the VM disk, so the next start downloads the weights again.
- **Open Maya chat** appears next to the button when the model answers. It opens the tunnel's own web UI, `http://127.0.0.1:18100/`, where you can talk to the model.
- It shows the CU balance, the burn rate, and the first lines of the launcher log while the VM starts.

```bash
# one file: page, VM, model and tunnel
./run.sh

# or by hand: the tunnel must be up first
./tunnel.sh qwen4 18100
bun speedtest/server.js
```

`run.sh` takes its settings from the environment: `TIER` (default `iq4`), `GPU` (default `L4`), `CTX` (default `131072`), `SPEED_PORT` (default `18200`), `LOCAL_PORT` (default `18100`).

Open `http://127.0.0.1:18200`, choose an input size, then press **Run test**. The page sends a prompt of that size and streams the answer. It shows input tokens, time to first token, input speed, output tokens, output speed, total time, a chart of output tokens over time, and a table of past runs.

How the numbers are made:

- The speeds come from the engine's own `timings` block (`prompt_per_second`, `predicted_per_second`), not from a guess. The browser clock fills in time to first token.
- Each run adds a random nonce, so the prompt is new and the engine prefills real tokens. Clear **Cold prompt (no cache)** to repeat the same prompt and see the prompt cache.
- A run that takes most of its input from the cache gets a `*`. Its input speed is a cache lookup, not a full prefill.
- **Thinking** is off by default, so the output tokens are all answer tokens.
- The proxy is needed because the Maya server sends no CORS headers, so a page cannot call it from the browser directly.
- `SPEED_PORT=18300` changes the page port. `MAYA_URL=http://127.0.0.1:18100` changes the upstream. `TIER`, `GPU`, `CTX`, `SESSION` and `LOCAL_PORT` set what the Start button builds.
- The VM button needs the scripts in the parent folder, so run the page from this folder or with `run.sh`.

Measured on Colab L4, UD-IQ4_XS, 32K context, thinking off, 128-200 output tokens, 2026-12-12:

| Input tokens | Time to first token | Input (prefill) | Output (decode) |
|---:|---:|---:|---:|
| 288 | 1.03 s | 778 tok/s | 63.6 tok/s |
| 961 | 1.31 s | 1,557 tok/s | 62.5 tok/s |
| 2,334 | 2.09 s | 1,717 tok/s | 61.7 tok/s |
| 4,696 | 3.95 s | 1,460 tok/s | 61.5 tok/s |

Decode stays near 62 tok/s at every input size. Prefill rises with the batch, then falls at 4.7K input tokens on this 24 GB card.

Same card and quant at **131K context** (the new default), same settings, 2026-12-12:

| Input tokens | Time to first token | Input (prefill) | Output (decode) |
|---:|---:|---:|---:|
| 4,693 | 5.93 s | 789 tok/s | 54.0 tok/s |
| 9,425 | 13.75 s | 686 tok/s | 53.6 tok/s |

131K is slower than 32K on the same 4.7K prompt: prefill about half (789 against 1,460 tok/s), decode about 12% lower (54 against 61.5 tok/s), and the first token comes 2 s later. The larger cache leaves less VRAM for the experts, so more of them are read from host memory.

---

## What the launcher sets, and why

1. **`./maya.sh --setup --model qwen4-ud-q8_k_xl --yes --no-start --context 131072 --port 8090 --host 127.0.0.1`:** Maya's own setup does the build, the pinned download, the sha256 checks, the tokenizer and chat template, and writes `maya-qwen4-ud-q8_k_xl.json`. The launcher does not reimplement any of it. `--no-start` keeps the setup from starting a dashboard the SSH call would block on.
2. **Only `maya-qwen4moe` is built:** the setup compiles that target and its ggml, not the six other engines.
3. **`--port 8090`:** Colab already uses `8080`.
4. **The server start:** `.venv/bin/python maya.py --config <config> --port 8090`. Maya creates that venv itself; do not start the server with the system Python.
5. **Drafting is `auto`:** at the first start the engine measures whether the MTP drafter pays on this card and keeps the answer in its calibration file. Draft window is 4, so up to 3 drafted tokens a step.
6. **`--no-start` skips speed tuning:** a later `./start.sh` in the same VM reuses the config and the cached weights; if you want the engine's speed calibration, run `python3 maya.py --config <config> --speed-calibration` on the VM once.

## Colab gotchas (handled by the scripts)

1. **Do not pass `--high-mem` to `colab new --gpu G4`:** the backend rejects `shape=hm`. G4 already allocates the full 176 GiB RAM / 48 vCPU VM.
2. **Port `8080` is taken on Colab** by an internal service. Maya listens on `127.0.0.1:8090`; the tunnel maps it to local `18100`.
3. **SSH key type:** Colab accepts `ed25519` / `ecdsa` and rejects RSA keys. The scripts manage a dedicated `~/.ssh/id_ed25519_colab`.
4. **Non-interactive `colab ssh` omits `/usr/local/cuda/bin` from `PATH`** — the remote script exports it explicitly.
5. **The 236 GB `/content` disk is ephemeral:** `colab stop` deletes the VM, the venv, the build and the weights. One Q8 quant (62.3 GB) plus its folder fits; two do not.
6. **The setup needs `bash`, `git`, `cmake`, `ninja`, `g++` and a Python with `venv` + `ensurepip`.** Colab's `python3` is a `/usr/local` build without `ensurepip`, so `maya.sh` stops with "Python 3.10 or newer with venv is needed". The launcher seeds `/content/project-maya/.venv` with `uv` before the setup runs.
7. **`--yes` alone does not download the weights.** It only prints the `curl` commands, because Maya wants a human to see a 21-62 GB download. The launcher adds `--download-model` and closes stdin.
8. **`--bg` tunnel on Windows:** the background tunnel is a child of the launcher shell, so it dies when that shell exits. Run `./tunnel.sh qwen4 18100` in a terminal of its own and keep it open; it reconnects by itself.
9. **`setup.sh`/`maya.sh` writes a `.venv` beside `maya.py`.** Use that Python for anything you run by hand on the VM, or `./maya.sh --config ...` does it for you.
