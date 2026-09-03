# ============================================================================
#  InvoiceSnap - one-command dev runner (physical phone over USB)
#  Does three things so registration/login always reach the backend:
#    1. Ensures the FastAPI backend is running on port 8000.
#    2. Keeps "adb reverse tcp:8000 tcp:8000" alive (re-applies every 3 s),
#       so the phone can reach http://127.0.0.1:8000 even after replugging.
#    3. Launches the app on your phone.
#
#  Usage (from this folder):
#     .\run-dev.ps1                    (auto-detects the connected phone)
#     .\run-dev.ps1 10531403AT009566   (specific device id)
# ============================================================================
param([string]$DeviceId = "")

$ErrorActionPreference = "Continue"

$root        = Split-Path -Parent $MyInvocation.MyCommand.Path
$backendDir  = Join-Path $root "synapse backend"
$appDir      = Join-Path $root "invoicesnap-mobile"
$venvPython  = Join-Path $backendDir ".venv\Scripts\python.exe"
$backendOut  = Join-Path $root "backend.out.log"
$backendErr  = Join-Path $root "backend.err.log"
$watcherPs1  = Join-Path $root "adb-reverse-watcher.ps1"

function Find-Tool([string]$name, [string]$fallback) {
  $cmd = Get-Command $name -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  if ($fallback -and (Test-Path $fallback)) { return $fallback }
  return $null
}

function Test-Port([int]$port) {
  return [bool](Test-NetConnection -ComputerName "127.0.0.1" -Port $port `
    -InformationLevel Quiet -WarningAction SilentlyContinue)
}

# ---------------------------------------------------------------------------
Write-Host "`n=== InvoiceSnap Dev Runner ===" -ForegroundColor Cyan

# 1. Locate tools
$adb = Find-Tool "adb" "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (-not $adb) { $adb = Find-Tool "adb" "$env:USERPROFILE\AppData\Local\Android\Sdk\platform-tools\adb.exe" }
if (-not $adb) {
  Write-Host "[ERROR] adb not found. Install Android SDK platform-tools." -ForegroundColor Red
  exit 1
}
$flutter = Find-Tool "flutter" "C:\flutter\bin\flutter.bat"
if (-not $flutter) {
  Write-Host "[ERROR] flutter not found on PATH." -ForegroundColor Red
  exit 1
}

# 2. Detect the phone
$serial = $DeviceId
if (-not $serial) {
  $lines = @(& $adb devices) | Select-Object -Skip 1
  $devices = @()
  foreach ($line in $lines) {
    $parts = ($line -split "\s+") | Where-Object { $_ -ne "" }
    if ($parts.Count -ge 2 -and $parts[1] -eq "device") { $devices += $parts[0] }
  }
  if ($devices.Count -eq 0) {
    Write-Host "[ERROR] No phone detected. Plug it in over USB and enable USB debugging." -ForegroundColor Red
    & $adb devices
    exit 1
  } elseif ($devices.Count -gt 1) {
    Write-Host "[ERROR] Multiple phones: $($devices -join ', ')" -ForegroundColor Red
    Write-Host "        Run: .\run-dev.ps1 <device-id>"
    exit 1
  }
  $serial = $devices[0]
}
Write-Host "[OK] Phone: $serial" -ForegroundColor Green

# 3. Backend up?
if (-not (Test-Port 8000)) {
  if (Test-Path $venvPython) {
    Write-Host "[INFO] Starting backend on http://0.0.0.0:8000 ..." -ForegroundColor Yellow
    Start-Process -FilePath $venvPython `
      -ArgumentList @("-m","uvicorn","app.main:app","--host","0.0.0.0","--port","8000") `
      -WorkingDirectory $backendDir -WindowStyle Hidden `
      -RedirectStandardOutput $backendOut -RedirectStandardError $backendErr
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Milliseconds 500
      if (Test-Port 8000) { break }
    }
  } else {
    Write-Host "[WARN] Backend not running and .venv python not found." -ForegroundColor Yellow
    Write-Host "       Start it yourself in '$backendDir':" -ForegroundColor Yellow
    Write-Host "       .venv\Scripts\python -m uvicorn app.main:app --host 0.0.0.0 --port 8000"
  }
}
if (Test-Port 8000) {
  Write-Host "[OK] Backend reachable on http://127.0.0.1:8000" -ForegroundColor Green
} else {
  Write-Host "[WARN] Backend not reachable yet - make sure it is running." -ForegroundColor Yellow
}

# 4. USB tunnel: apply once, then keep it alive in the background
& $adb reverse tcp:8000 tcp:8000 | Out-Null
Write-Host "[OK] USB tunnel active (adb reverse tcp:8000 tcp:8000)" -ForegroundColor Green
$watcherArgs = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' +
  $watcherPs1 + '" -AdbPath "' + $adb + '"'
$watcher = Start-Process -FilePath "powershell.exe" -ArgumentList $watcherArgs `
  -WindowStyle Hidden -PassThru
Write-Host "[OK] USB tunnel kept alive automatically (re-applies every 3 s)" -ForegroundColor Green

# 5. Launch the app
Write-Host "[INFO] Launching app on $serial ...`n" -ForegroundColor Cyan
try {
  Push-Location $appDir
  & $flutter run -d $serial
} finally {
  Pop-Location
  Stop-Process -Id $watcher.Id -Force -ErrorAction SilentlyContinue
}