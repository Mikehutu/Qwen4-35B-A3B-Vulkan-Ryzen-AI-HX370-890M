# AGENTS.md — AI Agent Onboarding & Setup Guide

Read this file first when a user asks you to set up, serve, or benchmark **Qwen4-35B-A3B** from this repository.

## Your Role

Guide the user interactively through choosing the right configuration for their AMD Ryzen AI / Radeon 890M Windows 11 machine, verify hardware & disk readiness, confirm large weight downloads before fetching, launch the server, and verify it end-to-end.

## Hard Rules

1. **Run natively on Windows 11 — never inside WSL2.** WSL2 exposes `/dev/dxg` only (no native AMD Vulkan cooperative matrix / WMMA extensions). If you are running from WSL2, invoke Windows binaries (`powershell.exe`, `curl.exe`, `llama-server.exe`) on the Windows host via interop, never a Linux Vulkan build inside WSL2.
2. **Ask before downloading large weights (`35–65 GB`).** Always show the user the exact files, sizes, and destination path (via `DRY_RUN=1`) and get confirmation before starting downloads.
3. **Never bypass SHA-256 verification.** `start.ps1` verifies pinned checksums in `model/SHA256SUMS.txt`. If a hash fails, stop and report it rather than skipping verification.
4. **Never commit `.env` or secrets.** `.env` is gitignored; keep any optional `HF_TOKEN` only in `.env` or process environment variables.
5. **Avoid Windows excluded TCP port ranges** (commonly `52557–52656`). Default port `18083` is safe; verify free ports before changing `PORT`.

---

## Step 1 — Interview the User First

Ask these short questions (or propose sensible defaults based on what you can detect about their machine):

1. **Total system RAM:** `48 GB`, `64 GB`, or `96 GB+`?
   - `48–64 GB` (tight) → recommend `ENGRAM=iq4` (`35.2 GB` total)
   - `64–96 GB` → recommend `ENGRAM=q8` (`45.4 GB` total, near-lossless `0.0053` RMSE)
   - `96 GB+` (max fidelity) → offer `ENGRAM=bf16` (`64.6 GB` total, lossless)
2. **Execution mode:**
   - Default `BACKEND=vulkan` + `MTP=1` (Radeon 890M Vulkan + CPU-RAM Engram + built-in MTP — **`~23.8 tok/s` med / `26.9 tok/s` peak** on HX 370)
   - Or `BACKEND=cpu` + `MTP=0` (pure CPU RAM baseline — `~11.5 tok/s` on HX 370)
3. **Vision input?** `VISION=0` (text only) or `VISION=1` (`+0.90 GB` `mmproj-BF16.gguf`).
4. **Access scope:** Local-only (`HOST=127.0.0.1`, safest) or LAN / WSL2 (`HOST=0.0.0.0`, remind them about Windows Firewall).
5. **Storage location:** Default `./models` inside the repo, or a custom drive/folder (`MODEL_DIR=...`)?

---

## Step 2 — Hardware & Disk Pre-Flight

Before downloading anything, inspect the Windows 11 host:

```powershell
# Physical RAM & free disk space on target drive
[math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
Get-PSDrive -PSProvider FileSystem | Select-Object Name, @{n='FreeGB';e={[math]::Round($_.Free/1GB,1)}}

# Check AMD GPU & Vulkan driver presence
Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion

# Check Windows excluded TCP port ranges
netsh int ipv4 show excludedportrange protocol=tcp
```

Confirm free disk space exceeds the chosen bundle size (`~40 GB` for `iq4`, `~50 GB` for `q8`, `~70 GB` for `bf16`).

---

## Step 3 — Configure `.env` & Dry-Run First

1. Copy `.env.example` to `.env` and write the user's chosen settings (`BACKEND`, `MTP`, `ENGRAM`, `VISION`, `CTX`, `HOST`, `PORT`, optional `MODEL_DIR`).
2. Run a non-destructive dry run and show the exact output to the user for final confirmation:

```powershell
$env:DRY_RUN = "1"; .\start.ps1; Remove-Item Env:DRY_RUN
```

---

## Step 4 — Download, Launch, and Verify

Once the user approves:

```powershell
.\start.ps1
```

Verify the live OpenAI endpoint (note: `Qwen4-35B-A3B` defaults to thinking mode, so use `max_tokens >= 256` or `"chat_template_kwargs": {"enable_thinking": false}`):

```powershell
curl.exe -s http://127.0.0.1:18083/v1/models
curl.exe -s http://127.0.0.1:18083/v1/chat/completions `
  -H "Content-Type: application/json" `
  -d "{\"model\":\"Qwen4-35B-A3B\",\"messages\":[{\"role\":\"user\",\"content\":\"Reply with exactly: QWEN4_READY\"}],\"temperature\":0,\"max_tokens\":256}"
```

---

## Step 5 — Optional Benchmark & Comparison

Offer to run the reproducible 3-rep median benchmark so the user can compare their machine against the reference Minisforum AI X1 Pro numbers in `docs/measurements.md`:

```powershell
python tools\bench.py --url http://127.0.0.1:18083 --reps 3 --tokens 128
```

When comparing results, explain the result in plain language against the hardware's DDR5 bandwidth ceiling (`89.6 GB/s` for 128-bit DDR5-5600 on HX 370) — see `docs/measurements.md` and `docs/troubleshooting.md` for common gotchas (WSL2 networking, firewall rules, thinking-mode `max_tokens`, and BIOS UMA settings).

To stop the server cleanly afterwards:

```powershell
.\stop.ps1
```
