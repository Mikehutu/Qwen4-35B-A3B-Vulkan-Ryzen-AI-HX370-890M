$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$PidFile = Join-Path $Root "logs\llama-server.pid"

if (-not (Test-Path $PidFile)) {
    Write-Host "No PID file found ($PidFile)."
    exit 0
}
$pidVal = (Get-Content $PidFile -Raw).Trim()
if ($pidVal -match '^\d+$') {
    $proc = Get-Process -Id ([int]$pidVal) -ErrorAction SilentlyContinue
    if ($proc) {
        Stop-Process -Id $proc.Id -Force
        Write-Host "Stopped llama-server.exe (PID $($proc.Id))."
    } else {
        Write-Host "Process PID $pidVal is not running."
    }
}
Remove-Item -Force -ErrorAction SilentlyContinue $PidFile
