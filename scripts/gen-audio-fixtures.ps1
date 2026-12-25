#requires -Version 5.1
<#
.SYNOPSIS
  Generate synthetic audio fixtures for the S0-04 pm-audio probe.

.DESCRIPTION
  WAV files (16-bit PCM) are always synthesized by this script in pure PowerShell.
  If an FFmpeg executable is available (dev-fixture encoder ONLY, not a product
  sidecar and never shipped), it is used to transcode the WAV fixtures into
  FLAC (44.1/48/96 kHz) and MP3 (44.1/48 kHz only; MP3 has no 96 kHz source rate).
  Without FFmpeg the WAV fixtures are still produced and FLAC/MP3 generation is
  reported as skipped.

.PARAMETER OutDir
  Output directory. Defaults to <repo>/fixtures/audio.

.PARAMETER Ffmpeg
  Optional explicit ffmpeg.exe path. Otherwise PM_FFMPEG env var, then
  D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe,
  then ffmpeg on PATH are tried.

.PARAMETER Seconds
  Fixture duration in seconds (default 1.5).

.PARAMETER WavOnly
  Skip FLAC/MP3 transcoding even if FFmpeg is available.
#>
param(
    [string]$OutDir = (Join-Path $PSScriptRoot '..\fixtures\audio'),
    [string]$Ffmpeg = $env:PM_FFMPEG,
    [double]$Seconds = 1.5,
    [switch]$WavOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$OutDir = [System.IO.Path]::GetFullPath($OutDir)
if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
}

# --- Resolve ffmpeg (optional) ------------------------------------------------
function Resolve-Ffmpeg {
    param([string]$Explicit)
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($Explicit) { $candidates.Add($Explicit) }
    if ($env:PM_FFMPEG) { $candidates.Add($env:PM_FFMPEG) }
    $candidates.Add('D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe')
    $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) { return (Resolve-Path -LiteralPath $c).Path }
    }
    return $null
}

# --- WAV writer (16-bit PCM, little endian, interleaved) ----------------------
function Write-ToneWav {
    param(
        [string]$Path,
        [int]$SampleRate,
        [int]$Channels,
        [double]$Seconds,
        [double]$Frequency = 440.0,
        [double]$Amplitude = 0.8
    )
    $frames = [int][Math]::Round($Seconds * $SampleRate)
    $dataBytes = $frames * $Channels * 2
    $buf = New-Object byte[] (44 + $dataBytes)
    $enc = [System.Text.Encoding]::ASCII

    # RIFF header
    [Array]::Copy($enc.GetBytes('RIFF'), 0, $buf, 0, 4)
    [Array]::Copy([BitConverter]::GetBytes([int](36 + $dataBytes)), 0, $buf, 4, 4)
    [Array]::Copy($enc.GetBytes('WAVEfmt '), 0, $buf, 8, 8)
    [Array]::Copy([BitConverter]::GetBytes([int]16), 0, $buf, 16, 4)             # fmt chunk size
    [Array]::Copy([BitConverter]::GetBytes([int16]1), 0, $buf, 20, 2)            # PCM
    [Array]::Copy([BitConverter]::GetBytes([int16]$Channels), 0, $buf, 22, 2)
    [Array]::Copy([BitConverter]::GetBytes([int]$SampleRate), 0, $buf, 24, 4)
    [Array]::Copy([BitConverter]::GetBytes([int]($SampleRate * $Channels * 2)), 0, $buf, 28, 4)
    [Array]::Copy([BitConverter]::GetBytes([int16]($Channels * 2)), 0, $buf, 32, 2) # block align
    [Array]::Copy([BitConverter]::GetBytes([int16]16), 0, $buf, 34, 2)           # bits per sample
    [Array]::Copy($enc.GetBytes('data'), 0, $buf, 36, 4)
    [Array]::Copy([BitConverter]::GetBytes([int]$dataBytes), 0, $buf, 40, 4)

    $fadeFrames = [int][Math]::Min([Math]::Round(0.010 * $SampleRate), [Math]::Floor($frames / 2))
    $twoPiF = 2.0 * [Math]::PI * $Frequency
    $offset = 44
    for ($i = 0; $i -lt $frames; $i++) {
        $env = 1.0
        if ($fadeFrames -gt 0) {
            if ($i -lt $fadeFrames) { $env = $i / $fadeFrames }
            elseif ($i -ge ($frames - $fadeFrames)) { $env = ($frames - 1 - $i) / $fadeFrames }
        }
        $v = $Amplitude * $env * [Math]::Sin($twoPiF * $i / $SampleRate)
        $s = [int16][Math]::Round($v * 32767.0)
        $lo = [byte]($s -band 0xFF)
        $hi = [byte](($s -shr 8) -band 0xFF)
        for ($c = 0; $c -lt $Channels; $c++) {
            $buf[$offset] = $lo
            $buf[$offset + 1] = $hi
            $offset += 2
        }
    }
    [System.IO.File]::WriteAllBytes($Path, $buf)
    return $frames
}

$manifest = New-Object System.Collections.Generic.List[object]

function Add-ManifestEntry {
    param([string]$Name, [string]$Format, [int]$SampleRate, [int]$Channels, [string]$Producer)
    $p = Join-Path $OutDir $Name
    $item = Get-Item -LiteralPath $p
    $sha = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()
    $manifest.Add([ordered]@{
        file        = $Name
        format      = $Format
        sample_rate = $SampleRate
        channels    = $Channels
        bits        = 16
        seconds     = $Seconds
        bytes       = [int64]$item.Length
        sha256      = $sha
        producer    = $Producer
    })
    Write-Host ("[ok] {0} ({1}, {2} Hz, {3} ch, {4} bytes, sha256 {5}...)" -f $Name, $Format, $SampleRate, $Channels, $item.Length, $sha.Substring(0, 12))
}

# --- 1. WAV fixtures (pure PowerShell, always available) ----------------------
$wavSpecs = @(
    @{ Name = 'tone_44100_stereo.wav'; Rate = 44100; Channels = 2 },
    @{ Name = 'tone_48000_stereo.wav'; Rate = 48000; Channels = 2 },
    @{ Name = 'tone_96000_stereo.wav'; Rate = 96000; Channels = 2 },
    @{ Name = 'tone_44100_mono.wav';   Rate = 44100; Channels = 1 }
)
foreach ($spec in $wavSpecs) {
    $path = Join-Path $OutDir $spec.Name
    $frames = Write-ToneWav -Path $path -SampleRate $spec.Rate -Channels $spec.Channels -Seconds $Seconds
    Add-ManifestEntry -Name $spec.Name -Format 'wav' -SampleRate $spec.Rate -Channels $spec.Channels -Producer 'scripts/gen-audio-fixtures.ps1 (pure PowerShell 440 Hz sine, 16-bit PCM, 10 ms fade)'
    if ($frames -ne [int][Math]::Round($Seconds * $spec.Rate)) { throw "unexpected frame count for $($spec.Name)" }
}

# --- 2. FLAC / MP3 fixtures via optional ffmpeg -------------------------------
$ffmpeg = if ($WavOnly) { $null } else { Resolve-Ffmpeg -Explicit $Ffmpeg }
$ffmpegVersion = $null
if ($ffmpeg) {
    $versionLine = (& $ffmpeg -hide_banner -version 2>&1 | Select-Object -First 1)
    if ($LASTEXITCODE -ne 0 -or -not $versionLine) { throw "ffmpeg at $ffmpeg is not runnable" }
    $ffmpegVersion = [string]$versionLine
    Write-Host "[info] ffmpeg (dev fixture encoder only): $ffmpeg"
    Write-Host "[info] $ffmpegVersion"

    # FLAC: 44.1 / 48 / 96 kHz, stereo
    foreach ($rate in 44100, 48000, 96000) {
        $src = Join-Path $OutDir ("tone_{0}_stereo.wav" -f $rate)
        $dst = Join-Path $OutDir ("tone_{0}_stereo.flac" -f $rate)
        & $ffmpeg -y -hide_banner -loglevel error -i $src -c:a flac -compression_level 5 $dst
        if ($LASTEXITCODE -ne 0) { throw "ffmpeg FLAC transcode failed for $src (exit $LASTEXITCODE)" }
        Add-ManifestEntry -Name (Split-Path $dst -Leaf) -Format 'flac' -SampleRate $rate -Channels 2 -Producer ("ffmpeg ($ffmpegVersion) -c:a flac -compression_level 5, from pure-PowerShell WAV")
    }

    # MP3: 44.1 / 48 kHz only, stereo, 192 kbps CBR via libmp3lame
    foreach ($rate in 44100, 48000) {
        $src = Join-Path $OutDir ("tone_{0}_stereo.wav" -f $rate)
        $dst = Join-Path $OutDir ("tone_{0}_stereo.mp3" -f $rate)
        & $ffmpeg -y -hide_banner -loglevel error -i $src -c:a libmp3lame -b:a 192k -ar $rate $dst
        if ($LASTEXITCODE -ne 0) { throw "ffmpeg MP3 transcode failed for $src (exit $LASTEXITCODE)" }
        Add-ManifestEntry -Name (Split-Path $dst -Leaf) -Format 'mp3' -SampleRate $rate -Channels 2 -Producer ("ffmpeg ($ffmpegVersion) -c:a libmp3lame -b:a 192k, from pure-PowerShell WAV")
    }
    Write-Host '[note] 96 kHz MP3 is intentionally not generated: MP3 does not support 96 kHz source rate; 96 kHz coverage uses WAV + FLAC.'
}
else {
    Write-Host '[skip] ffmpeg not found (tried -Ffmpeg, PM_FFMPEG, D:\toolchains\ffmpeg-dev\..., PATH).'
    Write-Host '[skip] FLAC/MP3 fixtures were NOT generated; WAV fixtures above are complete. Re-run with -Ffmpeg <path> once ffmpeg is available.'
}

# --- 3. Manifest --------------------------------------------------------------
$meta = [ordered]@{
    generated_at_utc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    generator        = 'scripts/gen-audio-fixtures.ps1'
    description      = 'Synthetic 440 Hz sine fixtures for the S0-04 Rust audio probe. ffmpeg is a development-only fixture encoder, not a product dependency/sidecar.'
    seconds          = $Seconds
    ffmpeg_used      = [bool]$ffmpeg
    ffmpeg_version   = $ffmpegVersion
    ffmpeg_path      = $ffmpeg
    files            = $manifest
}
$manifestPath = Join-Path $OutDir 'manifest.json'
$meta | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
Write-Host "[ok] manifest: $manifestPath"
Write-Host ("done: {0} fixture file(s) + manifest -> {1}" -f $manifest.Count, $OutDir)
