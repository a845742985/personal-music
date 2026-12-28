#Requires -Version 5.1
# Copies the pinned FFmpeg sidecar package next to the PC build output.
# ASCII-only for Windows PowerShell 5.1. Dot-source this file to use the
# Copy-PcSidecar function, or invoke it directly with -Source and -Destination.
[CmdletBinding()]
param(
    [string]$Source = $env:PM_FFMPEG_SIDECAR,
    [string]$Destination
)

# Must stay in sync with native/rust_core/src/sidecar.rs PINNED_* constants and
# with scripts/build-ffmpeg-sidecar.ps1 generated manifest.json.
$script:PinnedFFmpegSha256 = '88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee'
$script:PinnedFFprobeSha256 = '263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d'

function Copy-PcSidecar {
    [CmdletBinding()]
    param(
        [string]$Source,
        [string]$Destination
    )
    if ([string]::IsNullOrWhiteSpace($Source)) {
        throw 'PM_FFMPEG_SIDECAR is not set; set it to the FFmpeg sidecar package root (for example D:\toolchains\ffmpeg-sidecar) or its bin directory before building the PC app.'
    }
    if ([string]::IsNullOrWhiteSpace($Destination)) {
        throw 'Copy-PcSidecar requires a destination directory.'
    }
    if (-not (Test-Path -LiteralPath $Source)) {
        throw "FFmpeg sidecar source not found: $Source"
    }

    $sourceItem = Get-Item -LiteralPath $Source
    if ($sourceItem.PSIsContainer) {
        $direct = Join-Path $Source 'ffmpeg.exe'
        $nested = Join-Path (Join-Path $Source 'bin') 'ffmpeg.exe'
        if (Test-Path -LiteralPath $direct -PathType Leaf) {
            $binDir = $Source
        } elseif (Test-Path -LiteralPath $nested -PathType Leaf) {
            $binDir = Split-Path -Parent $nested
        } else {
            throw "FFmpeg sidecar source not found: ffmpeg.exe was not found under $Source (expected the sidecar root or its bin directory)."
        }
    } else {
        if ((Split-Path -Leaf $Source) -ine 'ffmpeg.exe') {
            throw "FFmpeg sidecar source is not a directory or ffmpeg.exe: $Source"
        }
        $binDir = Split-Path -Parent $sourceItem.FullName
    }
    $ffmpegSource = Join-Path $binDir 'ffmpeg.exe'
    $ffprobeSource = Join-Path $binDir 'ffprobe.exe'
    foreach ($required in @($ffmpegSource, $ffprobeSource)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
            throw "FFmpeg sidecar source not found: $required is missing (the package must contain both ffmpeg.exe and ffprobe.exe)."
        }
    }

    $parentDir = Split-Path -Parent $binDir
    $rootDir = $null
    if ((Split-Path -Leaf $binDir) -ieq 'bin' -and
        (Test-Path -LiteralPath (Join-Path $parentDir 'manifest.json') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $parentDir 'SHA256SUMS.txt') -PathType Leaf)) {
        $rootDir = $parentDir
    } elseif ((Test-Path -LiteralPath (Join-Path $binDir 'manifest.json') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $binDir 'SHA256SUMS.txt') -PathType Leaf)) {
        $rootDir = $binDir
    } else {
        throw "FFmpeg sidecar package is incomplete: manifest.json and SHA256SUMS.txt were not found (expected the sidecar root with a bin directory, or both files next to the binaries). Checked under $binDir and its parent."
    }
    $manifestSource = Join-Path $rootDir 'manifest.json'
    $sumsSource = Join-Path $rootDir 'SHA256SUMS.txt'

    # Pinned check (keep in sync with sidecar.rs).
    $ffmpegHash = (Get-FileHash -LiteralPath $ffmpegSource -Algorithm SHA256).Hash.ToLowerInvariant()
    $ffprobeHash = (Get-FileHash -LiteralPath $ffprobeSource -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ffmpegHash -ne $script:PinnedFFmpegSha256) {
        throw "FFmpeg sidecar verification failed: ffmpeg.exe SHA-256 does not match the pinned value (expected $($script:PinnedFFmpegSha256), got $ffmpegHash); refusing to copy."
    }
    if ($ffprobeHash -ne $script:PinnedFFprobeSha256) {
        throw "FFmpeg sidecar verification failed: ffprobe.exe SHA-256 does not match the pinned value (expected $($script:PinnedFFprobeSha256), got $ffprobeHash); refusing to copy."
    }

    # manifest.json must agree with the pinned hashes as well.
    try {
        $manifest = Get-Content -LiteralPath $manifestSource -Raw | ConvertFrom-Json
    } catch {
        throw "FFmpeg sidecar package is invalid: manifest.json could not be parsed ($($_.Exception.Message))."
    }
    $manifestFfmpeg = [string]$manifest.ffmpeg_exe.sha256
    $manifestFfprobe = [string]$manifest.ffprobe_exe.sha256
    if ($manifestFfmpeg -ine $script:PinnedFFmpegSha256 -or $manifestFfprobe -ine $script:PinnedFFprobeSha256) {
        throw 'FFmpeg sidecar verification failed: manifest.json hashes do not match the pinned ffmpeg.exe/ffprobe.exe values; refusing to copy.'
    }

    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        throw "Copy destination is a file, not a directory: $Destination"
    }
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    }
    $copies = @(
        @{ Source = $ffmpegSource; Name = 'ffmpeg.exe' },
        @{ Source = $ffprobeSource; Name = 'ffprobe.exe' },
        @{ Source = $manifestSource; Name = 'manifest.json' },
        @{ Source = $sumsSource; Name = 'SHA256SUMS.txt' }
    )
    foreach ($entry in $copies) {
        Copy-Item -LiteralPath $entry.Source -Destination (Join-Path $Destination $entry.Name) -Force
    }

    # Re-check the copied binaries and compare all four files with their sources.
    $copiedFfmpegHash = (Get-FileHash -LiteralPath (Join-Path $Destination 'ffmpeg.exe') -Algorithm SHA256).Hash.ToLowerInvariant()
    $copiedFfprobeHash = (Get-FileHash -LiteralPath (Join-Path $Destination 'ffprobe.exe') -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($copiedFfmpegHash -ne $ffmpegHash -or $copiedFfprobeHash -ne $ffprobeHash) {
        throw 'FFmpeg sidecar verification failed: copied binaries do not match the verified sources.'
    }
    foreach ($entry in $copies) {
        $copied = Join-Path $Destination $entry.Name
        if (-not (Test-Path -LiteralPath $copied -PathType Leaf)) {
            throw "FFmpeg sidecar copy failed: $($entry.Name) was not written to $Destination"
        }
        $sourceHash = (Get-FileHash -LiteralPath $entry.Source -Algorithm SHA256).Hash
        $destinationHash = (Get-FileHash -LiteralPath $copied -Algorithm SHA256).Hash
        if ($sourceHash -ne $destinationHash) {
            throw "FFmpeg sidecar copy failed: $($entry.Name) differs from its source."
        }
    }
    Write-Output "Copied FFmpeg sidecar (4 files) to $Destination"
}

# Direct invocation (not dot-sourcing): copy right away.
if ($MyInvocation.InvocationName -ne '.') {
    Copy-PcSidecar -Source $Source -Destination $Destination
}
