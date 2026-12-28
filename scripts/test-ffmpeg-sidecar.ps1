#requires -Version 5.1
<#
.SYNOPSIS
  Re-runnable S2-01 probe for the LGPL-only FFmpeg sidecar (APE + Opus decode/seek).

.DESCRIPTION
  Generates synthetic fixtures OUTSIDE the git repository (default D:\toolchains\ffmpeg-sidecar\tests):
    - 8 s stereo 44.1 kHz and 48 kHz WAVs synthesized by Python (deterministic chirp/tones/markers)
    - Ogg Opus encoded by the development FFmpeg (libopus 128k, fixture encoding ONLY)
    - APE encoded by the Monkey's Audio 13.73 CLI (fixture encoding ONLY)
  Then runs scripts/ffmpeg_sidecar_probe.py against the product sidecar binaries:
    full decode to raw s16le/f32le and WAV, bit-exact APE checks, input/output seek checks,
    ffprobe metadata, and explicit error-path checks. Results go to <TestDir>\results.json.

  The development FFmpeg (GPL, npm @ffmpeg-installer/win32-x64 4.1.0) and Monkey's Audio CLI are
  test-only tools; they are never shipped with the product and are not part of the sidecar.

  Example (Windows PowerShell 5.1):
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-ffmpeg-sidecar.ps1 -Force
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-ffmpeg-sidecar.ps1 -BootstrapTestTools -Force

  -BootstrapTestTools downloads pinned copies of the two test-only encoders to D: when missing.
#>
[CmdletBinding()]
param(
    [string]$SidecarDir = 'D:\toolchains\ffmpeg-sidecar\bin',
    [string]$TestDir = 'D:\toolchains\ffmpeg-sidecar\tests',
    [string]$DevFfmpeg = '',
    [string]$MacExe = '',
    [string]$PythonExe = '',
    [string]$DownloadDir = 'D:\toolchains\downloads',
    [switch]$BootstrapTestTools,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-Step([string]$Message) {
    Write-Host "==> $Message"
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Download-File([string]$Url, [string]$Path) {
    if (Test-Path -LiteralPath $Path) { return }
    $tmp = $Path + '.part'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -Force -LiteralPath $tmp }
    Write-Step "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -TimeoutSec 900
    Move-Item -Force -LiteralPath $tmp -Destination $Path
}

# Pinned test-only tools (never shipped).
$DevFfmpegTarballName = 'ffmpeg-installer-win32-x64-4.1.0.tgz'
$DevFfmpegTarballUrl = 'https://registry.npmjs.org/@ffmpeg-installer/win32-x64/-/win32-x64-4.1.0.tgz'
$DevFfmpegTarballSha256 = '2aa313be3585994d710197bc4196f5fcbb6a1469be1013b24d200e45d773592f'
$DevFfmpegBootstrapDir = 'D:\toolchains\ffmpeg-dev-npm'
$MacInstallerName = 'MonkeysAudio-13.73-x64-setup.exe'
$MacInstallerUrl = 'https://monkeysaudio.com/x64'
$MacInstallerSha256 = '48e550ab7cf5c0b6b693a67515e725f819bed68ff6f1d4c7e078893925b20ee0'
$MacInstallDir = 'D:\toolchains\monkeysaudio'

# Resolve Python (the DSH bundled runtime; no system Python install is required).
if (-not $PythonExe) {
    $candidates = @(
        'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe',
        'D:\toolchains\python\python.exe'
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) { $PythonExe = $c; break }
    }
}

# Resolve test-only dev tools.
if (-not $DevFfmpeg) {
    $candidates = @()
    if ($env:PM_DEV_FFMPEG) { $candidates += $env:PM_DEV_FFMPEG }
    $candidates += 'D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe'
    $candidates += (Join-Path $DevFfmpegBootstrapDir 'package\ffmpeg.exe')
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { $DevFfmpeg = $c; break }
    }
}
if (-not $MacExe) {
    $c = Join-Path $MacInstallDir 'MAC.exe'
    if (Test-Path -LiteralPath $c) { $MacExe = $c }
}

if ($BootstrapTestTools) {
    if (-not (Test-Path -LiteralPath $DevFfmpeg)) {
        Write-Step 'Bootstrapping test-only development FFmpeg (npm @ffmpeg-installer/win32-x64 4.1.0)'
        New-Item -ItemType Directory -Force -Path $DownloadDir | Out-Null
        $tgz = Join-Path $DownloadDir $DevFfmpegTarballName
        Download-File -Url $DevFfmpegTarballUrl -Path $tgz
        $actual = Get-Sha256 $tgz
        if ($actual -ne $DevFfmpegTarballSha256) { throw "dev FFmpeg tarball SHA-256 mismatch: $actual" }
        if (Test-Path -LiteralPath $DevFfmpegBootstrapDir) { Remove-Item -Recurse -Force -LiteralPath $DevFfmpegBootstrapDir }
        New-Item -ItemType Directory -Force -Path $DevFfmpegBootstrapDir | Out-Null
        & tar.exe -xf $tgz -C $DevFfmpegBootstrapDir
        if ($LASTEXITCODE -ne 0) { throw "Failed to extract dev FFmpeg tarball (exit $LASTEXITCODE)" }
        $DevFfmpeg = Join-Path $DevFfmpegBootstrapDir 'package\ffmpeg.exe'
    }
    if (-not (Test-Path -LiteralPath $MacExe)) {
        Write-Step 'Bootstrapping test-only Monkey Audio 13.73 CLI (silent install to D:)'
        New-Item -ItemType Directory -Force -Path $DownloadDir | Out-Null
        $setup = Join-Path $DownloadDir $MacInstallerName
        Download-File -Url $MacInstallerUrl -Path $setup
        $actual = Get-Sha256 $setup
        if ($actual -ne $MacInstallerSha256) { throw "Monkey's Audio installer SHA-256 mismatch: $actual" }
        $p = Start-Process -FilePath $setup -ArgumentList '/S', ('/D=' + $MacInstallDir) -Wait -PassThru
        if ($p.ExitCode -ne 0) { throw "Monkey's Audio silent install failed (exit $($p.ExitCode))" }
        $MacExe = Join-Path $MacInstallDir 'MAC.exe'
    }
}

if (-not $PythonExe -or -not (Test-Path -LiteralPath $PythonExe)) {
    throw 'Python runtime not found. Pass -PythonExe <python.exe> (the DSH bundled Python is expected).'
}
if (-not $DevFfmpeg -or -not (Test-Path -LiteralPath $DevFfmpeg)) {
    throw 'Development FFmpeg fixture encoder not found. Pass -DevFfmpeg <ffmpeg.exe> or use -BootstrapTestTools.'
}
if (-not $MacExe -or -not (Test-Path -LiteralPath $MacExe)) {
    throw "Monkey's Audio CLI not found. Pass -MacExe <MAC.exe> or use -BootstrapTestTools."
}

$ffmpeg = Join-Path $SidecarDir 'ffmpeg.exe'
$ffprobe = Join-Path $SidecarDir 'ffprobe.exe'
if (-not (Test-Path -LiteralPath $ffmpeg) -or -not (Test-Path -LiteralPath $ffprobe)) {
    throw "Sidecar binaries not found in $SidecarDir. Run scripts\build-ffmpeg-sidecar.ps1 first."
}

# Refuse to ship a GPL/nonfree/version3 sidecar: check the actual configure line before testing.
$versionOut = (& $ffmpeg -hide_banner -version 2>&1 | Out-String)
$bad = @()
foreach ($flag in @('--enable-gpl', '--enable-nonfree', '--enable-version3')) {
    if ($versionOut -match [regex]::Escape($flag)) { $bad += $flag }
}
foreach ($flag in @('--disable-gpl', '--disable-nonfree', '--disable-version3')) {
    if ($versionOut -notmatch [regex]::Escape($flag)) { $bad += ('missing ' + $flag) }
}
if ($bad.Count -gt 0) {
    throw ("Sidecar configure is not LGPL-only as required: " + ($bad -join ', '))
}

$probe = Join-Path $PSScriptRoot 'ffmpeg_sidecar_probe.py'
if (-not (Test-Path -LiteralPath $probe)) { throw "Probe script not found: $probe" }
New-Item -ItemType Directory -Force -Path $TestDir | Out-Null
$outJson = Join-Path $TestDir 'results.json'

$probeArgs = @($probe, '--ffmpeg', $ffmpeg, '--ffprobe', $ffprobe, '--dev-ffmpeg', $DevFfmpeg, '--mac', $MacExe,
               '--workdir', $TestDir, '--out-json', $outJson)
if ($Force) { $probeArgs += '--force' }

Write-Step 'Running synthetic APE/Opus sidecar probe'
& $PythonExe @probeArgs
$code = $LASTEXITCODE
if ($code -eq 0) {
    Write-Host "ALL CHECKS PASSED. Results: $outJson"
} else {
    Write-Host "PROBE FAILED (exit $code). Results: $outJson"
}
exit $code
