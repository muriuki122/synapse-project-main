[CmdletBinding()]
param(
    [int]$Port = 8000,
    [switch]$Reload,
    [switch]$Restart
)

$ErrorActionPreference = 'Stop'
$backendScript = Join-Path $PSScriptRoot 'synapse backend\start_backend.ps1'

if (-not (Test-Path -LiteralPath $backendScript -PathType Leaf)) {
    throw ('Backend launcher not found at {0}' -f $backendScript)
}

& $backendScript @PSBoundParameters
exit $LASTEXITCODE
