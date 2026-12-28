#requires -Version 5.1
<#
.SYNOPSIS
  Generate synthetic audio fixtures for the pm-audio probe (S0-04 + S2-01).

.DESCRIPTION
  WAV files (16-bit PCM) are always synthesized by this script in pure PowerShell.
  If an FFmpeg executable is available (dev-fixture encoder ONLY, not the product
  sidecar and never shipped), it is used to transcode the WAV fixtures into
  FLAC (44.1/48/96 kHz), MP3 (44.1/48 kHz only; MP3 has no 96 kHz source rate)
  and Opus (48 kHz only; Opus is always encoded/decoded at 48 kHz).
  If the Monkey's Audio CLI (MAC.exe) is available (fixture encoder ONLY, never
  shipped), it is used to encode the WAV fixtures into APE (44.1/48 kHz, -c2000).
  Without FFmpeg / MAC.exe the WAV fixtures are still produced and the missing
  transcode outputs are reported as skipped.

.PARAMETER OutDir
  Output directory. Defaults to <repo>/fixtures/audio.

.PARAMETER Ffmpeg
  Optional explicit ffmpeg.exe path. Otherwise PM_FFMPEG env var, then
  D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe,
  then ffmpeg on PATH are tried.

.PARAMETER MacExe
  Optional explicit Monkey's Audio CLI path. Otherwise PM_MAC_EXE env var, then
  D:\toolchains\monkeysaudio\MAC.exe, then mac/MAC on PATH are tried.

.PARAMETER Seconds
  Fixture duration in seconds (default 1.5).

.PARAMETER WavOnly
  Skip all transcoding (FLAC/MP3/Opus/APE) even if the encoders are available.
#>
param(
    [string]$OutDir = (Join-Path $PSScriptRoot '..\fixtures\audio'),
    [string]$Ffmpeg = $env:PM_FFMPEG,
    [string]$MacExe = $env:PM_MAC_EXE,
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

# --- Resolve Monkey's Audio CLI (optional) ------------------------------------
function Resolve-Mac {
    param([string]$Explicit)
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($Explicit) { $candidates.Add($Explicit) }
    if ($env:PM_MAC_EXE) { $candidates.Add($env:PM_MAC_EXE) }
    $candidates.Add('D:\toolchains\monkeysaudio\MAC.exe')
    $cmd = Get-Command mac -ErrorAction SilentlyContinue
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
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "expected fixture was not produced: $Name" }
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

function Invoke-MacCompress {
    param([string]$MacPath, [string]$Directory, [string]$SourceName, [string]$DestName)
    # MAC.exe does not accept non-ASCII paths in its arguments. Run it with the
    # output directory as the working directory and pass ASCII-only file names.
    $stdoutLog = [System.IO.Path]::GetTempFileName()
    $stderrLog = [System.IO.Path]::GetTempFileName()
    try {
        $p = Start-Process -FilePath $MacPath -ArgumentList @($SourceName, $DestName, '-c2000') -WorkingDirectory $Directory -NoNewWindow -Wait -PassThru -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
        return $p.ExitCode
    }
    finally {
        Remove-Item -Force -LiteralPath $stdoutLog -ErrorAction SilentlyContinue
        Remove-Item -Force -LiteralPath $stderrLog -ErrorAction SilentlyContinue
    }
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

# --- 2. FLAC / MP3 / Opus fixtures via optional ffmpeg ------------------------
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

    # Opus: 48 kHz only (Opus is always encoded/decoded at 48 kHz), stereo, 96 kbps via libopus
    $encodersText = (& $ffmpeg -hide_banner -encoders 2>&1 | Out-String)
    if ($encodersText -match 'libopus') {
        $src = Join-Path $OutDir 'tone_48000_stereo.wav'
        $dst = Join-Path $OutDir 'tone_48000_stereo.opus'
        # +bitexact avoids random Ogg stream serials, keeping the fixture hash reproducible.
        & $ffmpeg -y -hide_banner -loglevel error -fflags +bitexact -i $src -c:a libopus -b:a 96k -fflags +bitexact $dst
        if ($LASTEXITCODE -ne 0) { throw "ffmpeg Opus transcode failed for $src (exit $LASTEXITCODE)" }
        Add-ManifestEntry -Name (Split-Path $dst -Leaf) -Format 'opus' -SampleRate 48000 -Channels 2 -Producer ("ffmpeg ($ffmpegVersion) -fflags +bitexact -c:a libopus -b:a 96k -fflags +bitexact, from pure-PowerShell WAV (48000 Hz input; Opus decodes at 48000 Hz)")
        Write-Host '[note] Opus is always encoded/decoded at 48000 Hz; no 44100 Hz Opus fixture is generated.'
    }
    else {
        Write-Host '[skip] ffmpeg has no libopus encoder; tone_48000_stereo.opus was NOT generated.'
    }
}
else {
    if ($WavOnly) {
        Write-Host '[skip] -WavOnly: FLAC/MP3/Opus transcoding skipped.'
    }
    else {
        Write-Host '[skip] ffmpeg not found (tried -Ffmpeg, PM_FFMPEG, D:\toolchains\ffmpeg-dev\..., PATH).'
        Write-Host '[skip] FLAC/MP3/Opus fixtures were NOT generated; WAV fixtures above are complete. Re-run with -Ffmpeg <path> once ffmpeg is available.'
    }
}

# --- 3. APE fixtures via optional Monkey's Audio CLI --------------------------
$mac = if ($WavOnly) { $null } else { Resolve-Mac -Explicit $MacExe }
$macVersion = $null
if ($mac) {
    $macVersion = (Get-Item -LiteralPath $mac).VersionInfo.FileVersion
    if (-not $macVersion) { $macVersion = 'unknown' }
    Write-Host "[info] Monkey's Audio CLI (dev fixture encoder only): $mac (v $macVersion)"
    foreach ($rate in 44100, 48000) {
        $srcName = "tone_{0}_stereo.wav" -f $rate
        $dstName = "tone_{0}_stereo.ape" -f $rate
        $dst = Join-Path $OutDir $dstName
        $code = Invoke-MacCompress -MacPath $mac -Directory $OutDir -SourceName $srcName -DestName $dstName
        if ($code -ne 0 -or -not (Test-Path -LiteralPath $dst -PathType Leaf)) { throw "MAC.exe APE encode failed for $srcName -> $dstName (exit $code)" }
        Add-ManifestEntry -Name $dstName -Format 'ape' -SampleRate $rate -Channels 2 -Producer ("Monkey's Audio {0} CLI (MAC.exe -c2000), from pure-PowerShell WAV: MAC.exe {1} {2} -c2000" -f $macVersion, $srcName, $dstName)
    }
}
else {
    if ($WavOnly) {
        Write-Host '[skip] -WavOnly: APE encoding skipped.'
    }
    else {
        Write-Host '[skip] Monkey''s Audio CLI not found (tried -MacExe, PM_MAC_EXE, D:\toolchains\monkeysaudio\MAC.exe, PATH).'
        Write-Host '[skip] APE fixtures were NOT generated; WAV fixtures above are complete. Re-run with -MacExe <MAC.exe> once it is available.'
    }
}

# --- 4. Manifest --------------------------------------------------------------
$meta = [ordered]@{
    generated_at_utc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    generator        = 'scripts/gen-audio-fixtures.ps1'
    description      = 'Synthetic 440 Hz sine fixtures for the Rust audio probe (S0-04 + S2-01 APE/Opus). ffmpeg and Monkey''s Audio CLI are development-only fixture encoders, not product dependencies or the product sidecar.'
    seconds          = $Seconds
    ffmpeg_used      = [bool]$ffmpeg
    ffmpeg_version   = $ffmpegVersion
    ffmpeg_path      = $ffmpeg
    mac_used         = [bool]$mac
    mac_version      = $macVersion
    mac_path         = $mac
    files            = $manifest
}
$manifestPath = Join-Path $OutDir 'manifest.json'
# Write UTF-8 without BOM so strict JSON readers in any language can parse it.
$manifestText = ($meta | ConvertTo-Json -Depth 5) + [Environment]::NewLine
[System.IO.File]::WriteAllText($manifestPath, $manifestText, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "[ok] manifest: $manifestPath"
Write-Host ("done: {0} fixture file(s) + manifest -> {1}" -f $manifest.Count, $OutDir)
