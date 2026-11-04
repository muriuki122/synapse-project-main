[CmdletBinding()]
param(
    [int]$Port = 8000,
    [switch]$Reload,
    [switch]$Restart
)

$ErrorActionPreference = 'Stop'
$backendRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$sitePackages = Join-Path $backendRoot '.venv\Lib\site-packages'
$venvPython = Join-Path $backendRoot '.venv\Scripts\python.exe'

if (-not (Test-Path -LiteralPath $sitePackages -PathType Container)) {
    throw ('The project Python packages are missing from {0}' -f $sitePackages)
}

# Reuse the project's installed packages even if the venv base interpreter
# moved after a Python upgrade.
$pythonPathParts = @($sitePackages, $env:PYTHONPATH) |
    Where-Object { $_ }
$env:PYTHONPATH = $pythonPathParts -join [IO.Path]::PathSeparator

$pythonCandidates = @()
if (Test-Path -LiteralPath $venvPython -PathType Leaf) {
    $pythonCandidates += $venvPython
}
$pythonCandidates += @('python3.12', 'py -3.12', 'python')

$python = $null
foreach ($candidate in $pythonCandidates) {
    try {
        if ($candidate -eq 'py -3.12') {
            & py -3.12 -c 'import fastapi, uvicorn, sqlalchemy' 2>$null
        } else {
            & $candidate -c 'import fastapi, uvicorn, sqlalchemy' 2>$null
        }
        if ($LASTEXITCODE -eq 0) {
            $python = $candidate
            break
        }
    } catch {
        # Try the next available runtime.
    }
}

if (-not $python) {
    throw 'No working Python runtime with FastAPI/Uvicorn was found. Repair .venv or install the requirements.'
}

$lanAddresses = @(ipconfig |
    Select-String -Pattern 'IPv4 Address[^:]*:\s*([0-9.]+)' |
    ForEach-Object { $_.Matches[0].Groups[1].Value } |
    Where-Object { $_ -notlike '127.*' -and $_ -notlike '169.254.*' } |
    Select-Object -Unique |
    Sort-Object {
        if ($_ -eq '192.168.1.101') { 0 }
        elseif ($_ -like '192.168.*') { 1 }
        elseif ($_ -like '10.*') { 2 }
        else { 3 }
    })
$primaryLan = $lanAddresses | Select-Object -First 1
$bindHost = '0.0.0.0'

$portLines = @(netstat -ano | Select-String -Pattern ":$Port\s+.*LISTENING")
if ($portLines.Count -gt 0) {
    $reachableAddress = $null
    foreach ($address in @($lanAddresses)) {
        try {
            $null = Invoke-RestMethod -Uri ('http://{0}:{1}/test-cors' -f $address, $Port) -TimeoutSec 3
            $reachableAddress = $address
            break
        } catch {
            # Keep checking.
        }
    }

    if ($reachableAddress -and -not $Restart) {
        Write-Host ('InvoiceSnap is already available to phones on port {0}.' -f $Port) -ForegroundColor Green
        Write-Host ('Phone: http://{0}:{1}' -f $reachableAddress, $Port)
        exit 0
    }

    $listenerPids = $portLines |
        ForEach-Object { (($_ -split '\s+') | Where-Object { $_ }) | Select-Object -Last 1 } |
        Select-Object -Unique

    if ($Restart) {
        Write-Host ('Stopping the old backend process(es): {0}' -f ($listenerPids -join ', ')) -ForegroundColor Yellow
        foreach ($processId in $listenerPids) {
            Stop-Process -Id ([int]$processId) -Force -ErrorAction Stop
        }
        Start-Sleep -Milliseconds 800
    } elseif ($primaryLan) {
        # A stale process may own only 127.0.0.1. Binding this instance to the
        # LAN address avoids that conflict and restores phone access immediately.
        $bindHost = $primaryLan
        Write-Host 'A localhost-only process is using this port.' -ForegroundColor Yellow
        Write-Host ('Binding the new backend to {0} for phone access.' -f $bindHost) -ForegroundColor Yellow
        Write-Host 'To replace the old process cleanly later, run: powershell -NoProfile -ExecutionPolicy Bypass -File .\start_backend.ps1 -Restart' -ForegroundColor Yellow
    } else {
        throw ('Port {0} is already in use and no LAN address is available.' -f $Port)
    }
}

Write-Host ''
Write-Host 'InvoiceSnap backend is starting...' -ForegroundColor Cyan
Write-Host ('Python:  {0}' -f $python)
Write-Host ('Bind:    {0}:{1}' -f $bindHost, $Port)
Write-Host ('Local:   http://127.0.0.1:{0}' -f $Port)
if ($bindHost -eq '0.0.0.0') {
    foreach ($address in $lanAddresses) {
        Write-Host ('Phone:   http://{0}:{1}' -f $address, $Port)
    }
} else {
    Write-Host ('Phone:   http://{0}:{1}' -f $bindHost, $Port)
}
Write-Host ''
if ($bindHost -eq '0.0.0.0') {
    Write-Host 'The backend is bound to every IPv4 interface for phone access.' -ForegroundColor Green
} else {
    Write-Host ('The backend is bound to the phone-accessible address {0}.' -f $bindHost) -ForegroundColor Green
}
Write-Host 'If the phone still cannot connect, run: powershell -NoProfile -ExecutionPolicy Bypass -File .\allow_phone_firewall.ps1' -ForegroundColor Yellow
Write-Host 'For USB instead, run: powershell -NoProfile -ExecutionPolicy Bypass -File .\start_phone_usb.ps1' -ForegroundColor Yellow
Write-Host 'Keep this window open while using the app.' -ForegroundColor Yellow
Write-Host ''

Push-Location $backendRoot
try {
    $uvicornArgs = @('-m', 'uvicorn', 'app.main:app', '--host', $bindHost, '--port', "$Port")
    if ($Reload) {
        $uvicornArgs += '--reload'
    }

    if ($python -eq 'py -3.12') {
        & py -3.12 @uvicornArgs
    } else {
        & $python @uvicornArgs
    }
} finally {
    Pop-Location
}
