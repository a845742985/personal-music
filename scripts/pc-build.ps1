#Requires -Version 5.1
# Windows PC build wrapper. Maps the repo to a short ASCII drive so MSVC/CMake and
# Cargokit avoid non-ASCII path bugs in this Chinese workspace path. ASCII-only.
[CmdletBinding()]
param(
    [switch]$Clean,
    [switch]$Release,
    [string]$Drive = 'P:'
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not (Test-Path (Join-Path $Drive '\'))) {
    & subst.exe $Drive $repo
    if ($LASTEXITCODE -ne 0) { throw "Failed to map $Drive to $repo" }
} elseif (-not (Test-Path (Join-Path $Drive 'apps\pc\pubspec.yaml'))) {
    throw "$Drive is already in use and does not point to this repo"
}
. (Join-Path $repo 'scripts\env.ps1')
if (-not $env:PM_CARGOKIT_TARGET_DIR) { throw 'PM_CARGOKIT_TARGET_DIR is not set by env.ps1' }
$app = Join-Path $Drive 'apps\pc'
Set-Location $app
if ($Clean) { & flutter.bat clean; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE } }
& flutter.bat pub get; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$mode = if ($Release) { 'release' } else { 'debug' }
& flutter.bat build windows --$mode
exit $LASTEXITCODE
