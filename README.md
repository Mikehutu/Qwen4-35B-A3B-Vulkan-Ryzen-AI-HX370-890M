<h1 align="center">Qwen4-35B-A3B on AMD Ryzen AI 9 HX 370 (Radeon 890M Vulkan + CPU-RAM Engram)</h1>

<p align="center">
  <sub>Reproducible Windows 11 serving & benchmark recipe for 64–96 GB AMD Strix Point mini-PCs (tested on Minisforum AI X1 Pro)</sub>
</p>

Serve [**Qwen/Qwen4-35B-A3B**](https://huggingface.co/Qwen/Qwen4-35B-A3B) (Apache-2.0) on a single **AMD Ryzen AI 9 HX 370** (16-CU **Radeon 890M** RDNA 3.5 iGPU + 96 GB DDR5-5600) through an OpenAI-compatible API, with:

- **Near-lossless `21.76 GB` `Q8_0` Engram / PLE table pinned in CPU RAM** (`--ple` + `-ot per_layer_token_embd=CPU`) — zero VRAM squeeze, `0.0053` relative RMSE vs BF16.
- **Built-in MTP speculative decoding** (`--spec-type draft-mtp`) using the `blk.40.nextn` draft tensors already bundled inside the checkpoint — **+39% decode speedup** over base Vulkan (**`23.81 tok/s` median**, **`26.92 tok/s` peak**).
- **One-command Windows 11 setup** (`.\start.ps1` / `start.cmd`): downloads, **SHA-256 verifies**, and launches pinned `llama.cpp b12977` (Vulkan + Zen 4/5 CPU).
- **Zero ROCm / HIP / SDK installs** — runs directly on standard Windows 11 AMD Vulkan drivers.

> **Why this model fits 96 GB Ryzen AI mini-PCs:** `Qwen4-35B-A3B` pairs a `3B`-active 256-expert MoE (`23.66 GB` in `UD-Q4_K_M`) with a 10-million-entry n-gram Engram lookup table (`21.76 GB` in `Q8_0`). Because Engram is a sparse row lookup (not a matrix multiply), pinning it in host DDR5 RAM (`-ot per_layer_token_embd=CPU`) keeps virtually zero speed penalty while letting the 16-CU Radeon 890M stream the active 3B MoE weights at full Vulkan speed.

---

## Verified Performance (Minisforum AI X1 Pro — Ryzen AI 9 HX 370, 96 GB DDR5-5600)

Measured on Windows 11 with pinned `llama-server.exe b12977` (`commit 1579b0254`, `-fa on -c 4096 -np 1`, `temperature=0`, `cache_prompt=false`, 1 warmup + 3 timed reps via [`tools/bench.py`](tools/bench.py)), serving `45.4 GB` total (`UD-Q4_K_M` + `engram-Q8_0`):

| Configuration | Cold Load | Prefill `pp905` (med) | Decode `tg128` (med) | Raw 3-Rep Decode (`tok/s`) | Speedup vs CPU |
|---|---:|---:|---:|---|---:|
| **Pure CPU RAM** (`-ngl 0`) | `35.8 s` | `182.0 tok/s` | **`11.54 tok/s`** | `11.41 / 11.57 / 11.54` | `1.00×` |
| **Radeon 890M Vulkan + CPU-RAM Engram** (`-ngl 99 -ot per_layer_token_embd=CPU`) | `32.2 s` | **`329.1 tok/s`** | **`17.17 tok/s`** | `17.18 / 17.17 / 16.92` | **`1.49×`** |
| **Radeon 890M Vulkan + CPU-RAM Engram + Built-In MTP** (`--spec-type draft-mtp`) | `38.1 s` | `276.6 tok/s` | **`23.81 tok/s`** | `23.81 / 15.96 / 26.92` *(med `66.1%` accept, peak `80.2%`)* | **`2.06×`** |

Full methodology, physics bandwidth check (`89.6 GB/s` 128-bit DDR5-5600 wall), and Engram precision trade-offs (`IQ4_NL` / `Q8_0` / `BF16`) are in [docs/measurements.md](docs/measurements.md).

---

## Requirements

- **Hardware:** AMD Ryzen AI 9 HX 370 (Radeon 890M `gfx1150`) or any AMD RDNA 3 / 3.5 / 4 unified-memory APU (Strix Point / Strix Halo / Krackan).
- **Memory:**
  - **Recommended (`ENGRAM=q8`, default):** **64 GB–96 GB RAM** (`45.4 GB` model + Engram + KV cache + OS headroom).
  - **Compact (`ENGRAM=iq4`):** **48 GB–64 GB RAM** (`35.2 GB` total using `engram-IQ4_NL`).
  - **Lossless Engram (`ENGRAM=bf16`):** **96 GB+ RAM** (`64.6 GB` total using lossless `engram-BF16`).
- **OS:** **Windows 11 x64** with current AMD Adrenalin Vulkan drivers (tested on Vulkan `1.4.359`). *Run natively on Windows 11, not inside WSL2 — WSL2 only exposes `/dev/dxg` without native AMD Vulkan cooperative matrix access.*
- **Disk:** `~50 GB` free for default `UD-Q4_K_M` + `engram-Q8_0` + `llama.cpp b12977` (plus `0.90 GB` if enabling `VISION=1`).

---

## Quick Start (Windows 11 PowerShell)

> **Using an AI coding agent (Claude Code, Antigravity, Codex, Cursor, Hermes)?**
> Point your agent to **[AGENTS.md](AGENTS.md)** — it will inspect your RAM/GPU/disk, ask a few quick questions, configure `.env`, run a dry-run for your approval, launch the server, and benchmark it for you.

```powershell
git clone https://github.com/Mikehutu/Qwen4-35B-A3B-Vulkan-Ryzen-AI-HX370-890M.git
cd Qwen4-35B-A3B-Vulkan-Ryzen-AI-HX370-890M

# 1. Copy and edit `.env` (plain KEY=value settings for BACKEND, MTP, ENGRAM, VISION, PORT, etc.)
Copy-Item .env.example .env

# 2. Dry run first — prints every download URL, path, and server flag without changing anything
$env:DRY_RUN = "1"; .\start.ps1; Remove-Item Env:DRY_RUN

# 3. Download (SHA-256 verified) and start OpenAI-compatible server on http://127.0.0.1:18083
.\start.ps1

# 4. Stop the server cleanly
.\stop.ps1
```

Or double-click / run `start.cmd` and `stop.cmd` from `cmd.exe`.

### Configuration (`.env` or Environment Variables)

Edit `.env` (copied from [`.env.example`](.env.example)); any process environment variable overrides `.env`.

| Variable | Default | Options / Notes |
|---|---|---|
| `BACKEND` | `vulkan` | `vulkan` (Radeon 890M `-ngl 99` + CPU Engram) or `cpu` (`-ngl 0`) |
| `MTP` | `1` | `1` enables built-in `--spec-type draft-mtp` (+39% decode); `0` disables |
| `ENGRAM` | `q8` | `q8` (`21.76 GB`, `0.0053` RMSE), `iq4` (`11.52 GB`), or `bf16` (`40.96 GB` lossless) |
| `VISION` | `0` | `1` downloads `mmproj-BF16.gguf` (`0.90 GB`) and enables multimodal image input |
| `CTX` | `16384` | Context length (`4096`..`131072+`; Qwen4 supports up to 1M with sparse indexer) |
| `PORT` | `18083` | Avoid Windows excluded range `52557–52656` (see [docs/troubleshooting.md](docs/troubleshooting.md)) |
| `HOST` | `127.0.0.1` | Set `0.0.0.0` for LAN / WSL2 access (requires Windows Firewall allow rule) |
| `DRY_RUN` | `0` | `1` prints planned downloads and launch command without executing |

Example — pure CPU baseline test without MTP:

```powershell
$env:BACKEND="cpu"; $env:MTP="0"; .\start.ps1
```

### Reproduce the Benchmarks

With the server running on `http://127.0.0.1:18083`:

```powershell
python tools\bench.py --url http://127.0.0.1:18083 --reps 3 --tokens 128
```

### Test the OpenAI API

```powershell
curl.exe -s http://127.0.0.1:18083/v1/chat/completions `
  -H "Content-Type: application/json" `
  -d "{\"model\":\"Qwen4-35B-A3B\",\"messages\":[{\"role\":\"user\",\"content\":\"Explain MoE + Engram in two sentences.\"}],\"temperature\":0,\"max_tokens\":256}"
```

---

## Roadmap: XDNA 2 NPU Engine Track (Preview)

This recipe gives you fast, reproducible **Radeon 890M Vulkan + CPU-RAM Engram** serving today. On the same Minisforum AI X1 Pro, we are also building an open-source **32-core (`8×4`) XDNA 2 AIE2P NPU** engine path (IRON/MLIR-AIE fused INT4 grouped GEMV + a standalone `<1 MB` pure-Zig `hrx.dll` runtime with `ERT_CMD_CHAIN` batching):

- All 5 `Qwen4-35B-A3B` 32-core NPU projection shapes divide `8×4 = 32` AIE2P cores evenly with zero padding and pass `0.00e0` parity on live silicon.
- Measured **`40.03 GB/s` raw INT4** (`142.3 GB/s` FP16-eq) on `gdn_qkvz` (`12288×2048`), **`38.71 GB/s`** on fused 8+1 MoE Gate+Up (`9216×2048`), **`36.75–39.02 ms` (`25.6–27.2 tok/s`)** 40-layer projection ceiling, and **`9.5 µs`** CPU-RAM Engram gather.
- Once full end-to-end NPU serving + hill-climbing lands, we'll publish the dedicated **XDNA 2 NPU + CPU-RAM** recipe alongside head-to-head power/wattage and throughput comparisons!

---

## Credits & Attribution

- **Model:** [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) (Apache-2.0)
- **GGUF & Mix-and-Match Engram Splits:** [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF)
- **Inference Engine:** [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) (`b12977`, PR `#33626` `model: qwen4` & PR `#31185` `--ple`)
- **Recipe Format Inspiration:** [MiaAI-Lab](https://github.com/MiaAI-Lab) reproducible local-AI hardware recipes
