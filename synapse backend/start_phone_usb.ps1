[CmdletBinding()]
param(
    [int]$Port = 8000,
    [int]$LocalPort = 0,
    [string]$Device
)

$ErrorActionPreference = 'Stop'
if ($LocalPort -le 0) {
    $LocalPort = $Port
}

$adbCandidates = @()
$adbCommand = Get-Command adb.exe -ErrorAction SilentlyContinue
if ($adbCommand) {
    $adbCandidates += $adbCommand.Source
}
if ($env:ANDROID_HOME) {
    $adbCandidates += (Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe')
}
if ($env:ANDROID_SDK_ROOT) {
    $adbCandidates += (Join-Path $env:ANDROID_SDK_ROOT 'platform-tools\adb.exe')
}
$adbCandidates += (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe')

$adb = $adbCandidates |
    Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } |
    Select-Object -First 1

if ($adb) {
    & $adb start-server | Out-Null
    $deviceLines = & $adb devices |
        Select-Object -Skip 1 |
        Where-Object { $_ -match '\sdevice\s*$' }

    if (-not $deviceLines) {
        throw 'No authorized Android device is connected.'
    }

    if (-not $Device) {
        $Device = (($deviceLines | Select-Object -First 1) -split '\s+') |
            Select-Object -First 1
    }

    & $adb -s $Device reverse ('tcp:{0}' -f $Port) ('tcp:{0}' -f $LocalPort)
    if ($LASTEXITCODE -ne 0) {
        throw ('Could not create the USB tunnel for device {0}.' -f $Device)
    }

    Write-Host ''
    Write-Host ('USB tunnel ready: phone 127.0.0.1:{0} -> PC 127.0.0.1:{1}' -f $Port, $LocalPort) -ForegroundColor Green
    Write-Host 'Keep the USB cable connected while using the app.' -ForegroundColor Yellow
    Write-Host ''
    & $adb -s $Device reverse --list
    exit 0
}

# Some Flutter installations can run a device without exposing adb.exe to the
# terminal. Talk to the already-running ADB server directly instead.
$tunnelScript = Join-Path $PSScriptRoot 'phone_usb_tunnel.py'
$python = Get-Command python3.12 -ErrorAction SilentlyContinue
if (-not $python) {
    $python = Get-Command python -ErrorAction SilentlyContinue
}
if (-not $python) {
    throw 'No Android device tool found. Install platform-tools or make Python available.'
}

Write-Host 'adb.exe was not found; using the running ADB server directly.' -ForegroundColor Yellow
$tunnelArgs = @(
    $tunnelScript
    '--remote-port', $Port
    '--local-port', $LocalPort
)
if ($Device) {
    $tunnelArgs += @('--serial', $Device)
}

& $python.Source @tunnelArgs
exit $LASTEXITCODE
