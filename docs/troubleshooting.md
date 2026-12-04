# Troubleshooting (Windows 11 / AMD Strix Point / WSL2)

## 1. Port Bind Fails with `WSAEACCES` (`system:10013`)
Windows reserves dynamic TCP port ranges (often including `52557–52656`). Check excluded ranges with:
```powershell
netsh int ipv4 show excludedportrange protocol=tcp
```
Default port `18083` avoids this range. Override with `$env:PORT = "18085"`.

## 2. Calling the Windows Server from WSL2
- WSL2's `127.0.0.1` does **not** always reach a Windows-bound server if Windows Firewall blocks inbound WSL NAT or if `HOST` is `127.0.0.1`.
- To call from WSL2, launch with `$env:HOST = "0.0.0.0"`, allow `llama-server.exe` through Windows Defender Firewall for private/WSL networks, and target the WSL default gateway IP (`ip route | awk '/default/ {print $3}'`, e.g. `http://172.x.x.1:18083/v1`).
- Never run the Vulkan server *inside* WSL2: WSL2 exposes `/dev/dxg` only and lacks native AMD Vulkan cooperative matrix extensions.

## 3. Out of Memory / Slow Swapping on 64 GB Systems
- Default `ENGRAM=q8` uses `~45.4 GB` of RAM before KV cache. On a 64 GB box with heavy desktop apps open, switch to `$env:ENGRAM = "iq4"` (`35.2 GB` total) or reduce `$env:CTX = "8192"`.
- In BIOS, leave UMA / iGPU carved VRAM at `Auto` or `512 MB–4 GB` on Windows 11 (WDDM dynamically allocates up to half of system RAM as shared GPU memory without permanently stealing RAM from CPU-resident Engram tables).

## 4. Thinking Mode Consuming `max_tokens`
`Qwen4-35B-A3B` defaults to thinking mode (`reasoning_content`). If short requests (`max_tokens: 64`) appear to return empty `content`, either raise `max_tokens` (e.g. `>= 256`) or pass `"chat_template_kwargs": {"enable_thinking": false}` in your OpenAI API request.

## 5. Resuming Interrupted Downloads
`start.ps1` invokes `curl.exe -C -` (resumable) and checks SHA-256 via `Get-FileHash`. If a large download drops, simply re-run `.\start.ps1` to resume from where it left off.
