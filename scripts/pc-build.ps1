#Requires -Version 5.1
# Windows PC build wrapper. Maps the repo to a short ASCII drive so MSVC/CMake and
# Cargokit avoid non-ASCII path bugs in this Chinese workspace path. ASCII-only.
# Release builds also pass PM_VERSION/PM_BUILD/PM_RELEASE_BUILD dart-defines and
# Flutter's --build-name/--build-number so the app identity and the Windows
# version resource (Runner.rc, via FLUTTER_VERSION) both carry the release
# version and build. Release version/build are never defaulted to a dev value.
# After a successful Windows build the pinned FFmpeg sidecar package is copied to
# <build>/windows/x64/runner/<Debug|Release>/ffmpeg/ by scripts/copy-pc-sidecar.ps1.
# PM_FFMPEG_SIDECAR must point to the sidecar package root (for example
# D:\toolchains\ffmpeg-sidecar) or its bin directory; an unset env or a missing,
# mismatched or incomplete sidecar fails the build explicitly (no silent skip).
[CmdletBinding()]
param(
    [switch]$Clean,
    [switch]$Release,
    [string]$Drive = 'P:',
    [string]$PmVersion = '',
    [string]$PmBuild = '',
    [string[]]$ReleaseDartDefines = @()
)
$ErrorActionPreference = 'Stop'

# Validate release metadata before any subst/env side effects.
if ($Release) {
    if ($PmVersion -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
        throw 'Release build requires -PmVersion in X.Y.Z semver form (for example 1.0.0); a leading v is not accepted.'
    }
    foreach ($part in $PmVersion.Split('.')) {
        if ([int]$part -gt 65535) {
            throw "Release version components must be <= 65535 (Windows version resource limit): $PmVersion"
        }
    }
    if ($PmBuild -notmatch '^[0-9]+$') {
        throw 'Release build requires a numeric -PmBuild (for example 7).'
    }
    if ([int]$PmBuild -gt 65535) {
        throw 'Release -PmBuild must be <= 65535 (Windows version resource limit).'
    }
} else {
    if ($PmVersion -or $PmBuild -or (@($ReleaseDartDefines).Count -gt 0)) {
        throw '-PmVersion, -PmBuild and -ReleaseDartDefines are only valid together with -Release.'
    }
}
foreach ($define in @($ReleaseDartDefines)) {
    if ($define -notmatch '^[A-Za-z_][A-Za-z0-9_]*=') {
        throw "Invalid -ReleaseDartDefines entry (expected NAME=VALUE): $define"
    }
    if ($define -match '^PM_(VERSION|BUILD|RELEASE_BUILD)=') {
        throw "Do not pass PM_VERSION/PM_BUILD/PM_RELEASE_BUILD through -ReleaseDartDefines: $define"
    }
}

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not (Test-Path -LiteralPath ($Drive + '\'))) {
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
$buildExit = 1
if ($Release) {
    # Keep these environment variables only for the duration of the build so the
    # optional Runner.rc/CMake version-resource patch can read the same metadata.
    $saved = @{}
    foreach ($name in 'PM_RELEASE_BUILD', 'PM_VERSION', 'PM_BUILD') {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    try {
        $env:PM_RELEASE_BUILD = 'true'
        $env:PM_VERSION = $PmVersion
        $env:PM_BUILD = $PmBuild
        $buildArgs = @(
            'build', 'windows', '--release',
            '--build-name', $PmVersion,
            '--build-number', $PmBuild,
            "--dart-define=PM_VERSION=$PmVersion",
            "--dart-define=PM_BUILD=$PmBuild",
            '--dart-define=PM_RELEASE_BUILD=true'
        )
        foreach ($define in @($ReleaseDartDefines)) {
            $buildArgs += "--dart-define=$define"
        }
        Write-Output ("Building personal-music PC release {0}+{1} (PM_VERSION/PM_BUILD/PM_RELEASE_BUILD=true)" -f $PmVersion, $PmBuild)
        & flutter.bat @buildArgs
        $buildExit = $LASTEXITCODE
    } finally {
        foreach ($name in 'PM_RELEASE_BUILD', 'PM_VERSION', 'PM_BUILD') {
            [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process')
        }
    }
} else {
    & flutter.bat build windows --debug
    $buildExit = $LASTEXITCODE
}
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
