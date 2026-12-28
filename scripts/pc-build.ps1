#Requires -Version 5.1
# Windows PC build wrapper. Maps the repo to a short ASCII drive so MSVC/CMake and
# Cargokit avoid non-ASCII path bugs in this Chinese workspace path. ASCII-only.
# After a successful Windows build the pinned FFmpeg sidecar package is copied to
# <build>/windows/x64/runner/<Debug|Release>/ffmpeg/ by scripts/copy-pc-sidecar.ps1.
# PM_FFMPEG_SIDECAR must point to the sidecar package root (for example
# D:\toolchains\ffmpeg-sidecar) or its bin directory; an unset env or a missing,
# mismatched or incomplete sidecar fails the build explicitly (no silent skip).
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
$buildExit = $LASTEXITCODE
if ($buildExit -ne 0) { exit $buildExit }

# Bundle the verified FFmpeg sidecar next to the produced runner executable.
$config = if ($Release) { 'Release' } else { 'Debug' }
$runnerDir = Join-Path $app "build\windows\x64\runner\$config"
if (-not (Test-Path -LiteralPath $runnerDir -PathType Container)) {
    Write-Error "Flutter build succeeded but the expected output directory was not found: $runnerDir"
    exit 1
}
. (Join-Path $repo 'scripts\copy-pc-sidecar.ps1')
try {
    Copy-PcSidecar -Source $env:PM_FFMPEG_SIDECAR -Destination (Join-Path $runnerDir 'ffmpeg')
} catch {
    Write-Error $_.Exception.Message
    exit 1
}
exit 0
