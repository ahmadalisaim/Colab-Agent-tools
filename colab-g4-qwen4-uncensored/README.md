<div align="center">

# Qwen4-35B-A3B-UNCENSORED on Google Colab

**dealignai's uncensored Qwen4-35B-A3B GGUF** (56B total, 3B active) on a Colab **G4** (RTX PRO 6000 Blackwell, 96 GB) or **L4** (24 GB) card, served by **llama.cpp** `llama-server` and tunneled straight to `127.0.0.1:18300`.

[Model files](https://huggingface.co/dealignai/Qwen4-35B-A3B-UNCENSORED-GGUF) · [Reference configs](configs/)

</div>

---

One folder, four scripts. `start.sh` creates the Colab session, downloads a prebuilt **llama.cpp CUDA build** and the GGUF files, starts `llama-server` on the VM at `127.0.0.1:8090`, and opens an SSH port-forward to your machine. `run.sh` also starts the speed test page on `127.0.0.1:18400`.

This is the sibling of [colab-g4-qwen4](../colab-g4-qwen4), which runs the **base** Qwen4-35B-A3B on the Project Maya engine. The difference matters:

| | `colab-g4-qwen4` | this folder |
|---|---|---|
| Model files | unsloth GGUFs, sha256-checked by Maya | dealignai uncensored GGUFs, plain download |
| Engine | Project Maya `maya-qwen4moe`, built on the VM | prebuilt `llama-server` from llama.cpp releases |
| Setup time | build the engine (about 10 min) | no build, download only |
| Ports | API 18100, page 18200 | API 18300, page 18400 |
| Colab session | `qwen4` | `qwen4u` |

Both folders can run at the same time, because the session names and ports do not overlap. Each one bills on its own.

## What you get

- OpenAI `/v1` (chat completions, models, streaming) on `http://127.0.0.1:18300/v1`.
- llama.cpp's own web chat UI on `http://127.0.0.1:18300/`.
- Model name `qwen4-35b-a3b-uncensored`. The API key is `sk-local`; `llama-server` accepts any string.
- Vision and video through the 861 MB BF16 `mmproj` projector.
- Native MTP speculative decoding through the quant's own draft head.
- 131K context by default, up to 262K with `--ctx 262144`. Both windows work on an L4 with `iq2`, and a 74,533-token prompt passed in a 262K window.

## Quants

| Tier | File on Hugging Face | Size | Card it needs |
|---|---|---|---|
| `q8` | `Qwen4-35B-A3B-Q8_0.gguf` | 56 GiB | G4 (96 GB) |
| `q6` | `Qwen4-35B-A3B-Q6_K.gguf` | 48 GiB | G4 (96 GB) |
| `q4` (default) | `Qwen4-35B-A3B-Q4_K_M.gguf` | 35 GiB | G4 (96 GB) |
| `iq2` | `Qwen4-35B-A3B-IQ2_XXS.gguf` | 21 GiB | L4 (24 GB) |

The MTP draft head comes with the file set: `mtp-...-Q8_0.gguf` for `q8` and `q6`, `mtp-...-Q4_K_M.gguf` for `q4` and `iq2`. The model card says the `IQ2_XXS` quant uses the Q4_K_M head. The vision projector `mmproj-Qwen4-35B-A3B-BF16.gguf` is shared by all four.

## Quick start

```bash
git clone https://github.com/ahmadalisaim/Colab-Agent-tools.git
cd Colab-Agent-tools/colab-g4-qwen4-uncensored

./run.sh                       # q4 on G4, 131K, page on 18400
```

The cheap run on a 24 GB card, with the full window:

```bash
cd Colab-Agent-tools/colab-g4-qwen4-uncensored
TIER=iq2 GPU=L4 CTX=262144 ./run.sh
```

Or the launcher alone:

```bash
./start.sh                     # q4 on G4, 131K, API on 18300
./start.sh iq2 --gpu L4 --ctx 32768    # 21 GiB file on a 24 GB card
./start.sh q8 --ctx 262144 --bg        # 56 GiB file, background tunnel
./start.sh q4 --no-vision --no-mtp     # plain server, no extra flags
```

Then `./stop.sh` when you finish. The stop ends billing and prints the balance.

`run.sh` reads five settings from the environment:

| Setting | Default | What it does |
|---|---|---|
| `TIER` | `q4` | Quant: `q8`, `q6`, `q4` or `iq2`. See [Quants](#quants). |
| `GPU` | `G4` | Card to ask Colab for: `G4`, `H100`, `A100`, `L4` or `T4`. |
| `CTX` | `131072` | Context window in tokens, up to `262144`. |
| `SPEED_PORT` | `18400` | Port of the speed test page on your machine. |
| `LOCAL_PORT` | `18300` | Local API port. The tunnel forwards it to the VM's port `8090`. |

`q4`, `q6` and `q8` need a G4. `iq2` fits an L4.

## The process, from a fresh clone

1. **Install the local tools once:** Git Bash (Windows) for `bash`, `ssh`, `ssh-keygen`, `curl`; bun for the page; and the Colab CLI from `uv tool install google-colab-cli`.
2. **Sign in once:** `colab sessions` opens a browser window for your Google account. No key to paste.
3. **Clone and run:** `./run.sh` from this folder.
4. **First start:** the VM downloads about 300 MB of llama.cpp and then the GGUF files. On `q4` that is 35 GiB, so expect **15-30 minutes** on a fresh VM. The page shows the log.
5. **Readiness:** `http://127.0.0.1:18300/v1/models` returns `200 OK` and the page shows **VM running · model loaded**.
6. **Use it:** page `18400`, API `18300`, chat UI `18300/`.
7. **Stop:** press **Stop VM** on the page, or `./stop.sh`. The disk is deleted, so the next start downloads again.

`start.sh` keeps four things on the VM under `/content`: `llama.cpp/` (the build), `models/qwen4-uncensored/` (the GGUF files), `llama-server.log` and `qwen4u-files.txt` (the file set it downloaded). A later start in the **same** VM reuses them.

## How the server is started

`start.sh` tries the model card's full flag set first, and falls back if the build does not know a flag:

1. `-md <mtp> --mmproj <mmproj> --spec-type draft-mtp --spec-draft-n-max 3 --load-mode mmap --lazy-mode on -fa on`
2. the same without `--load-mode` and `--lazy-mode`
3. MTP only, no vision
4. vision only, no MTP
5. `-fa on`
6. plain

If a variant exits at once, the script starts the next one. The variant that worked is printed as **Loaded with:** and written to the log. `--no-vision` and `--no-mtp` skip the matching steps.

The build is `b13171` (newest CUDA 12.8 Linux archive of llama.cpp). Set `LLAMA_BUILD` on the VM to use another one. Qwen4 needs build `b12969` or newer; older builds stop with `unknown pre-tokenizer type 'qwen4'`.

## Configs

| File | What it is |
|---|---|
| [`configs/llama-server-q4-131k.json`](configs/llama-server-q4-131k.json) | Q4_K_M, MTP, vision, 131K: the default command |
| [`configs/llama-server-iq2-32k.json`](configs/llama-server-iq2-32k.json) | IQ2_XXS on an L4, 32K |

These are reference copies of the command line. `start.sh` builds its own.

## Connect an agent

The server speaks the OpenAI API, so any agent that takes a custom base URL works: Hermes Desktop, OpenCode, Codex, aider, or your own script.

| Setting | Value |
|---|---|
| Base URL | `http://127.0.0.1:18300/v1` |
| API key | `sk-local` (the server accepts any text) |
| Model | `qwen4-35b-a3b-uncensored` |
| Context | `262144`, or the value you started with (131072 by default) |

**Hermes Desktop:** Settings → Providers → API keys → **Local / custom endpoint**. Paste the base URL and the key. The wizard reads the model list from `GET /v1/models`. The CLI way is `OPENAI_BASE_URL` and `OPENAI_API_KEY` in `~/.hermes/.env`.

**Two limits for agent work:**

- The server runs with `-np 1`, so parallel tool calls wait in a queue. That is safe, but slower.
- The tunnel must stay open. Closing the window kills the endpoint. `./tunnel.sh --bg` keeps it in the background and reconnects.
- For agentic coding, use `q4` on a G4. `IQ2_XXS` is the fast, small quant and the model card puts it at 85.9% top-1 match against BF16; agents drift on weak quants.

## Compute units and cost

| Card | Rate | A 30-minute test |
|---|---|---|
| G4 (96 GB) | about 10.05 CU/hr | about 5 CU |
| L4 (24 GB) | about 2.73 CU/hr | about 1.4 CU |

`q4`, `q6` and `q8` need the G4. `iq2` runs on the L4. Run `colab usage` for your own balance.

## Speed

The page measures input and output speed from the engine's own `timings` block, so the numbers are not browser estimates.

**Measured on Colab L4** (24 GB), `iq2`, 32K context, full flag set, 2026-12-13:

| Window | Prompt | Input speed | Output speed | MTP draft accepted |
|---|---|---|---|---|
| 32K | 35 tokens | 45 tok/s | 67.8 tok/s | 94 of 253 (37%) |
| 32K | 1,520 tokens | 1,849 tok/s | 72.0 tok/s | 13 of 25 (52%) |
| 131K | 42,133 tokens | 2,098 tok/s | 52.4 tok/s | 9 of 15 (60%) |
| 262K | 74,533 tokens | 2,054 tok/s | 58.3 tok/s | 8 of 17 (47%) |

Long context costs no extra speed on this card: a 74K-token prompt reads at about 2,050 tok/s and the answer still decodes at about 58 tok/s. A 262K window needs about 5 GB of KV cache, and the L4 still has room for it with `iq2`.

A G4 was not free while I tested, so `q4`, `q6` and `q8` have no numbers here yet. The model card reports 45.8%-53.6% MTP draft acceptance across the four quants on a B300.

First run on this folder, the model answered at **7.7 tok/s**. The CUDA runtime ships in its own folder, `cudart-llama-*`, and it was not on `LD_LIBRARY_PATH`, so llama.cpp loaded no CUDA device and ran on 6 CPU threads. `start.sh` now sets both folders and stops with an error if no CUDA device is found. `ALLOW_CPU=1` accepts the slow path on purpose.

## Troubleshooting

| What you see | What it means | What to do |
|---|---|---|
| `That variant did not start. Next one.` | The build refused one flag, or the card is too small | The script moves on; read `Loaded with:` to see what worked |
| `llama-server did not answer on /v1/models` | All variants failed | Read the last 60 lines the script prints, or `/content/llama-server.log` |
| `unknown pre-tokenizer type 'qwen4'` | The llama.cpp build is too old | Set `LLAMA_BUILD` to `b12969` or newer |
| `failed to allocate CUDA buffer` | The quant is bigger than the VRAM | Use `iq2` on L4, or `q4` on G4 |
| `llama.cpp found no CUDA device` | The CUDA runtime is not on the library path | This script sets it; check that `cudart-*` exists under `/content/llama.cpp` |
| Output speed near 8 tok/s | The server runs on the CPU | Look at the `Devices:` line in the log; it must show `CUDA0` |
| `L4 busy (503). Retry #n` | Colab has no free card right now | Wait; the launcher retries by itself |
| `Backend rejected accelerator` | No quota for that GPU on your account | Try the other card |
| `Cannot reach http://127.0.0.1:18300` | The tunnel is down, or the model is loading | Press the VM button again and read the page log |

## Licence and credit

The model files are from [dealignai/Qwen4-35B-A3B-UNCENSORED-GGUF](https://huggingface.co/dealignai/Qwen4-35B-A3B-UNCENSORED-GGUF), under the **DealignAI Community Model License v0.3**, built on `Qwen/Qwen4-35B-A3B` (Apache 2.0). The card asks for credit to [DealignAI](https://huggingface.co/dealignai) when you host or redistribute it, and says that a third-party hosted inference service needs a separate written agreement. The scripts here are MIT, like the rest of this repo.
