<#
.SYNOPSIS
  Download, SHA-256 verify, and serve Qwen4-35B-A3B on AMD Ryzen AI HX 370 (Radeon 890M Vulkan + CPU-RAM Engram).

.DESCRIPTION
  Pinned runtime: ggml-org/llama.cpp b12977 (Windows x64 Vulkan + CPU).
  Model weights:  unsloth/Qwen4-35B-A3B-GGUF (UD-Q4_K_M + selectable Engram precision via --ple).
  Supports DRY_RUN=1 to inspect all URLs, paths, and flags without modifying disk or starting processes.
#>

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

# Load `.env` (or custom ENV_FILE) plain KEY=value config first; process env vars take precedence.
$EnvFilePath = [Environment]::GetEnvironmentVariable("ENV_FILE")
if ([string]::IsNullOrWhiteSpace($EnvFilePath)) { $EnvFilePath = Join-Path $Root ".env" }
$DotEnv = @{}
if (Test-Path $EnvFilePath) {
    foreach ($rawLine in Get-Content $EnvFilePath) {
        $line = $rawLine.Trim()
        if ($line -eq "" -or $line.StartsWith("#")) { continue }
        $eq = $line.IndexOf("=")
        if ($eq -lt 1) { continue }
        $k = $line.Substring(0, $eq).Trim()
        $v = $line.Substring($eq + 1).Trim()
        if (($v.StartsWith('"') -and $v.EndsWith('"')) -or ($v.StartsWith("'") -and $v.EndsWith("'"))) {
            if ($v.Length -ge 2) { $v = $v.Substring(1, $v.Length - 2) }
        }
        $DotEnv[$k] = $v
    }
}

# Optional PowerShell override hook (still supported alongside `.env`)
if (Test-Path (Join-Path $Root "local.ps1")) { . (Join-Path $Root "local.ps1") }

function Get-EnvOrDefault($Name, $Default) {
    $v = [Environment]::GetEnvironmentVariable($Name)
    if (-not [string]::IsNullOrWhiteSpace($v)) { return $v }
    if ($DotEnv.ContainsKey($Name) -and -not [string]::IsNullOrWhiteSpace($DotEnv[$Name])) {
        return $DotEnv[$Name]
    }
    return $Default
}

$DryRun  = (Get-EnvOrDefault "DRY_RUN"  "0") -eq "1"
$Backend = (Get-EnvOrDefault "BACKEND"  "vulkan").ToLower()
$Mtp     = (Get-EnvOrDefault "MTP"      "1") -eq "1"
$Engram  = (Get-EnvOrDefault "ENGRAM"   "q8").ToLower()
$Vision  = (Get-EnvOrDefault "VISION"   "0") -eq "1"
$Ctx     =  Get-EnvOrDefault "CTX"      "16384"
$HostIp  =  Get-EnvOrDefault "HOST"     "127.0.0.1"
$Port    =  Get-EnvOrDefault "PORT"     "18083"
$ModelDir = Get-EnvOrDefault "MODEL_DIR" (Join-Path $Root "models")
$BinDir   = Get-EnvOrDefault "BIN_DIR"   (Join-Path $Root "bin\llama-b12977")
$LogDir   = Join-Path $Root "logs"
$PidFile  = Join-Path $LogDir "llama-server.pid"

# Pinned llama.cpp b12977 (includes PR #33626 qwen4 + --ple + draft-mtp)
$LlamaZipUrl = "https://github.com/ggml-org/llama.cpp/releases/download/b12977/llama-b12977-bin-win-vulkan-x64.zip"
$LlamaZipSha = "7eb25d19b6279242eadcd6bca45a1ffb2660b7de7fe074014ae6e2dc739c511f"
$LlamaZip    = Join-Path $Root "bin\llama-b12977-bin-win-vulkan-x64.zip"
$ServerExe   = Join-Path $BinDir "llama-server.exe"

# Pinned unsloth/Qwen4-35B-A3B-GGUF files + verified SHA-256
$HfBase = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main"
$MainFile = "Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf"
$MainUrl  = "$HfBase/UD-Q4_K_M/$MainFile"
$MainSha  = "e726deb276e49404c7f4c9f9b095755f658504fc7a2debd81c23f50be45f7d76"

switch ($Engram) {
    "q8" {
        $EngramFile = "Qwen4-35B-A3B-engram-Q8_0.gguf_file"
        $EngramUrl  = "$HfBase/engram/$EngramFile"
        $EngramSha  = "0d6fdae2bf06db3dc0275cc307f147b2b4f74d0c1406f22713a6ee45ce4e31ec"
        $MinRamGb   = 52
    }
    "iq4" {
        $EngramFile = "Qwen4-35B-A3B-engram-IQ4_NL.gguf_file"
        $EngramUrl  = "$HfBase/engram/$EngramFile"
        $EngramSha  = ""
        $MinRamGb   = 40
    }
    "bf16" {
        $EngramFile = "Qwen4-35B-A3B-engram-BF16.gguf_file"
        $EngramUrl  = "$HfBase/engram/$EngramFile"
        $EngramSha  = ""
        $MinRamGb   = 72
    }
    default { throw "Unsupported ENGRAM='$Engram'. Use q8, iq4, or bf16." }
}

$MmprojFile = "mmproj-Qwen4-35B-A3B-BF16.gguf"
$MmprojUrl  = "$HfBase/mmproj-BF16.gguf"
$MmprojSha  = "db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e"

$MainPath   = Join-Path $ModelDir $MainFile
$EngramPath = Join-Path $ModelDir $EngramFile
$MmprojPath = Join-Path $ModelDir $MmprojFile

# Build llama-server arguments
$ArgsList = @(
    "-m", $MainPath,
    "--ple", $EngramPath,
    "--host", $HostIp,
    "--port", $Port,
    "--alias", "Qwen4-35B-A3B",
    "-c", $Ctx,
    "-fa", "on",
    "-np", "1",
    "--jinja"
)
if ($Backend -eq "vulkan") {
    $ArgsList += @("-ngl", "99", "-ot", "per_layer_token_embd=CPU")
} elseif ($Backend -eq "cpu") {
    $ArgsList += @("-ngl", "0")
} else {
    throw "Unsupported BACKEND='$Backend'. Use vulkan or cpu."
}
if ($Mtp) {
    $ArgsList += @("--spec-type", "draft-mtp")
}
if ($Vision) {
    $ArgsList += @("--mmproj", $MmprojPath)
}

Write-Host "=== Qwen4-35B-A3B Ryzen AI HX 370 (Radeon 890M) Recipe ==="
Write-Host "  Backend : $Backend | MTP=$Mtp | Engram=$Engram | Vision=$Vision | Ctx=$Ctx"
Write-Host "  Endpoint: http://${HostIp}:${Port}/v1"
Write-Host "  Models  : $ModelDir"
Write-Host "  Runtime : $ServerExe"

if ($DryRun) {
    Write-Host "`n[DRY_RUN=1] Planned artifacts:"
    Write-Host "  1. $LlamaZipUrl -> $LlamaZip (sha256=$LlamaZipSha)"
    Write-Host "  2. $MainUrl -> $MainPath (sha256=$MainSha)"
    Write-Host "  3. $EngramUrl -> $EngramPath"
    if ($Vision) { Write-Host "  4. $MmprojUrl -> $MmprojPath (sha256=$MmprojSha)" }
    Write-Host "`n[DRY_RUN=1] Planned launch command:"
    Write-Host "  $ServerExe $($ArgsList -join ' ')"
    exit 0
}

# Check total physical RAM
$TotalRamGb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
if ($TotalRamGb -lt $MinRamGb) {
    Write-Warning "Detected ${TotalRamGb} GB RAM; ENGRAM=$Engram recommends >= ${MinRamGb} GB. Consider ENGRAM=iq4."
}

New-Item -ItemType Directory -Force -Path (Join-Path $Root "bin"), $BinDir, $ModelDir, $LogDir | Out-Null

function Fetch-And-Verify($Url, $Dest, $ExpectedSha) {
    if (-not (Test-Path $Dest)) {
        Write-Host "`n[Download] $Url -> $Dest"
        $curlArgs = @("-fL", "-C", "-", "--retry", "5", "--retry-delay", "3", "-o", $Dest, $Url)
        $tok = Get-EnvOrDefault "HF_TOKEN" ""
        if ($tok -and $Url.Contains("huggingface.co")) {
            $curlArgs = @("-H", "Authorization: Bearer $tok") + $curlArgs
        }
        & curl.exe @curlArgs
        if ($LASTEXITCODE -ne 0) { throw "curl.exe failed ($LASTEXITCODE) for $Url" }
    } else {
        Write-Host "[Found] $Dest"
    }
    if (-not [string]::IsNullOrWhiteSpace($ExpectedSha)) {
        $got = (Get-FileHash -Algorithm SHA256 -Path $Dest).Hash.ToLower()
        if ($got -ne $ExpectedSha.ToLower()) {
            throw "SHA-256 mismatch for ${Dest}: got $got, expected $ExpectedSha"
        }
        Write-Host "  [SHA-256 OK] $($got.Substring(0,16))..."
    }
}

# 1. Runtime
if (-not (Test-Path $ServerExe)) {
    Fetch-And-Verify $LlamaZipUrl $LlamaZip $LlamaZipSha
    Write-Host "[Extract] $LlamaZip -> $BinDir"
    & tar.exe -xf $LlamaZip -C $BinDir
    if ($LASTEXITCODE -ne 0) { throw "tar.exe extraction failed" }
}

# 2. Model weights & Engram table
Fetch-And-Verify $MainUrl $MainPath $MainSha
Fetch-And-Verify $EngramUrl $EngramPath $EngramSha
if ($Vision) {
    Fetch-And-Verify $MmprojUrl $MmprojPath $MmprojSha
}

# 3. Launch server cleanly
if (Test-Path $PidFile) {
    $oldPid = Get-Content $PidFile -ErrorAction SilentlyContinue
    if ($oldPid -and (Get-Process -Id $oldPid -ErrorAction SilentlyContinue)) {
        Write-Host "Server already running (PID $oldPid). Run .\stop.ps1 first."
        exit 0
    }
}

$OutLog = Join-Path $LogDir "llama-server.out.log"
$ErrLog = Join-Path $LogDir "llama-server.err.log"
Write-Host "`n[Start] Launching llama-server.exe..."
$proc = Start-Process -FilePath $ServerExe -ArgumentList $ArgsList -RedirectStandardOutput $OutLog -RedirectStandardError $ErrLog -PassThru -WindowStyle Hidden
$proc.Id | Out-File -FilePath $PidFile -Encoding ascii -NoNewline

# Wait for /health
$HealthUrl = "http://127.0.0.1:${Port}/health"
Write-Host "Waiting for $HealthUrl (cold load takes ~30-45s)..."
for ($i = 0; $i -lt 180; $i++) {
    if ($proc.HasExited) {
        Write-Error "llama-server.exe exited early (code $($proc.ExitCode)). Check $ErrLog"
        exit 1
    }
    try {
        $resp = Invoke-RestMethod -Uri $HealthUrl -TimeoutSec 2
        if ($resp.status -eq "ok") {
            Write-Host "READY! PID=$($proc.Id) | OpenAI API: http://${HostIp}:${Port}/v1"
            exit 0
        }
    } catch {}
    Start-Sleep -Seconds 1
}
Write-Error "Timed out waiting for $HealthUrl. Check $ErrLog"
exit 1
