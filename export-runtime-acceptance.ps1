# Read-only PC export. No PC Roblox client / Studio required for solo tests.
param([Parameter(Position=0,ValueFromRemainingArguments=$true)][string[]]$ReportCodes)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$python = Join-Path $root '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $python)) {
    $python = (Get-Command python -ErrorAction Stop).Source
}
& $python (Join-Path $root 'system\tools\export_runtime_acceptance.py') @ReportCodes
if ($LASTEXITCODE -ne 0) { throw 'QA export failed; see message above' }
