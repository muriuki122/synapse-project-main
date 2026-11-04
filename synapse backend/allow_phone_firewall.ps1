[CmdletBinding()]
param(
    [int]$Port = 8000
)

$ErrorActionPreference = 'Stop'
$ruleName = 'InvoiceSnap Backend (TCP {0})' -f $Port

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if (-not $isAdmin) {
    Write-Host 'Requesting administrator permission for local-network access...' -ForegroundColor Yellow
    $argumentLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Port {1}' -f $PSCommandPath, $Port
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argumentLine
    exit 0
}

$existing = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
if ($existing) {
    Set-NetFirewallRule -DisplayName $ruleName -Enabled True -Action Allow -Profile Any
    Write-Host ('Firewall access is already enabled for {0}.' -f $ruleName) -ForegroundColor Green
    exit 0
}

New-NetFirewallRule `
    -DisplayName $ruleName `
    -Direction Inbound `
    -Action Allow `
    -Protocol TCP `
    -LocalPort $Port `
    -RemoteAddress LocalSubnet `
    -Profile Any | Out-Null

Write-Host ('Allowed local-network phones to reach TCP port {0} (subnet only).' -f $Port) -ForegroundColor Green
Write-Host 'Start the backend with start_backend.ps1.'
