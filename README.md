<div align="center">

# tools

Things I build while running models on my own hardware,
cleaned up enough for other people to use.

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Rig](https://img.shields.io/badge/measured%20on-4x%20RTX%203090-76b900.svg)](https://x.com/superalesha)
[![X](https://img.shields.io/badge/@superalesha-follow-black.svg)](https://x.com/superalesha)

</div>

---

## Sections

Every section stands on its own, with its own installer and its own docs. There
is no shared setup to get through first.

### [minimax-h3](minimax-h3)

Video with sound, generated at home.
[MiniMax H3](https://huggingface.co/Comfy-Org/MiniMax-H3) writes the picture and
the synchronized audio in one pass, so voice, effects and music come out of the
same generation as the frames. Open weights.

Thirteen ComfyUI workflows in two sets. One set runs on any single 24 GB card. The
other puts every card in a multi-GPU box to work and hits **3.12x on four
cards**, taking a 15-second shot from 19 minutes of sampling down to 6:41.

Ships with the custom nodes, the patch that makes the turbo LoRA actually load,
and a three-command installer.

```bash
cd minimax-h3 && ./install/setup.sh check
```

### [qwen-image-2.1](qwen-image-2.1)

Image generation, editing and transparent PNGs on **one GPU**. The baseline is
an RTX 3090 with 24 GB VRAM, using official INT8 ConvRot weights.

Five native ComfyUI workflows, an isolated installer, SHA-256 model verification,
and a script that submits a generation and checks the resulting PNG. Includes
an [English guide](qwen-image-2.1/README.md), a
[Russian guide](qwen-image-2.1/README.ru.md), and an
[installation brief for an agent](qwen-image-2.1/INSTALL-WITH-AGENT.md).

For smaller GPUs, use the **[low-VRAM guide](qwen-image-2.1/LOW-VRAM.md)**:
GGUF Q4_K_M, CPU offloading, 7 workflows, and measured memory requirements.

```bash
cd qwen-image-2.1
python3 install/setup.py check
```

### [colab-g4-glm53](colab-g4-glm53)

Abliterated **GLM-5.3-Flash (321B-A18B)** on **Google Colab G4** (RTX PRO 6000
Blackwell, 96 GB VRAM, 176 GiB RAM) via Project Maya (`v1.1.74`) and DFlash2
speculative decoding, tunneled straight to `127.0.0.1:18100`.

Hits **102.3 tok/s** decode at **131K** (`2.51 bpw` EXL3, `k8v4` KV) and
**98.9 tok/s** at **262K**, with `3.05 bpw` and `4.05 bpw` tiers ready out of
the box at **10.05 CU/hr** (~19.9 hours on Google AI Pro, ~99.5 hours per
1,000 CU on Ultra). Exposes local OpenAI (`/v1`), Anthropic (`/v1/messages`),
and Web UI endpoints plus reference configs.

```bash
cd colab-g4-glm53
./start.sh
```

### [colab-g4-qwen4](colab-g4-qwen4)

**Qwen4-35B-A3B** (35B MoE, 3B active, 1M-token context, Apache 2.0) on **Google
Colab G4** (RTX PRO 6000 Blackwell, 96 GB VRAM, 176 GiB RAM), on Project Maya's
**`maya-qwen4moe`** engine, tunneled straight to `127.0.0.1:18100`.

The launcher builds the engine for `sm_120`, has Maya's setup download and
sha256-check an unsloth GGUF quant (UD-Q8_K_XL, UD-Q6_K_XL or UD-Q4_K_XL) with
the MTP drafter, then serves OpenAI's `/v1`, Anthropic's `/v1/messages` and the
Maya dashboard. Same launcher, tunnel and stop scripts as `colab-g4-glm53`.
There are reference configs for 131K and 262K context, and a `--gpu` flag for G4,
H100, A100, L4 and T4. Measured on a Colab L4 with UD-IQ4_XS at 32K: about 62
tok/s decode, and 778-1,717 tok/s prefill for 288-2,334 input tokens. G4 with
UD-Q8_K_XL is the quality pick but is often full.

A small local page in [`colab-g4-qwen4/speedtest/`](colab-g4-qwen4/speedtest/)
measures input and output speed against the running server and shows the engine
timings. `./run.sh` brings up the VM, the model, the tunnel and the page in one
command, and the page has one VM button (start or stop) plus the CU balance and a link to the Maya chat page.

```bash
cd colab-g4-qwen4
./start.sh
```

### [colab-g4-qwen4-uncensored](colab-g4-qwen4-uncensored)

**Qwen4-35B-A3B-UNCENSORED** is the dealignai abliterated build of the same
model, as llama.cpp GGUF (`Q8_0`, `Q6_K`, `Q4_K_M`, `IQ2_XXS`, plus a BF16
vision projector and MTP draft heads). This folder runs it on the same Colab
cards with a prebuilt `llama-server` instead of the Maya engine, so there is no
build step: the launcher downloads the binary and the GGUF files and starts the
server. It uses its own session (`qwen4u`) and ports (API `18300`, page
`18400`), so it can run next to `colab-g4-qwen4`. The page is the same speed
test with one VM button. Model files: 21 GiB (`iq2`, fits an L4) to 56 GiB
(`q8`, needs the G4).

```bash
cd colab-g4-qwen4-uncensored
./run.sh
```

### [skills](skills)

Agent skills that stand on their own.

**[hand-drawn-canvas-animation](skills/hand-drawn-canvas-animation)** makes short
films with authored poses and expressive strokes in JavaScript and Canvas 2D.
It covers pencil, ink, risograph, screen print and drawings interacting with
real photos, plus sand animation and projected paper. The
[60-second phoenix film](skills/hand-drawn-canvas-animation/examples/becoming-phoenix/)
combines the materials through one story, including a moving storm and wings
that unfold from a book. The skill includes editable examples, original sound,
an MP4 renderer and browser regression checks. No Blender or video-generation
model is required.

```bash
cp -r skills/hand-drawn-canvas-animation ~/.agents/skills/
```

**[motion-reel](skills/motion-reel)** makes product films, showreels and UI morphs
from a brief and visual references. It includes a Canvas renderer, spring motion,
original music and SFX, beat analysis, contact sheets and MP4 checks. The skill
covers planning, animation, review and export, with source files you can edit.

More lands here as I clean it up.

---

## The rig everything is measured on

4x RTX 3090, 96 GB VRAM total, PCIe 3.0 x16, no NVLink, 320 W per card. Ubuntu.

Numbers in these READMEs come from real runs on that machine, not from
datasheets. Your absolute times will differ, the ratios usually hold.

There is one thing worth checking on your own box before anything else. Cards
ship at whatever power limit the vendor set, and it is often well under the
default. Mine were at 220 W against a 350 W default, and raising them to 320
took an identical run from 220 seconds down to 170.

```bash
nvidia-smi --query-gpu=name,power.limit,power.default_limit --format=csv
```

---

<div align="center">

I post the benchmarks behind all of this. Local inference on 4x RTX 3090,
open-weights models, argv and raw logs attached.

**[@superalesha](https://x.com/superalesha)**

MIT. Take it, change it, ship it.

</div>
