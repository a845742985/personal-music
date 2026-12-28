#requires -Version 5.1
<#
.SYNOPSIS
  Builds the reproducible LGPL-only FFmpeg sidecar for personal-music (S2-01).

.DESCRIPTION
  All artifacts stay on D: (never in the git repository):
    <Root>\bin\ffmpeg.exe, ffprobe.exe   product sidecar binaries
    <Root>\compliance\...                source, config, licenses, relink materials, logs
    <Root>\manifest.json, SHA256SUMS.txt

  Steps:
    1. Optional MSYS2 bootstrap (-BootstrapMsys): pinned msys2-base archive + pacman packages
       (mingw-w64-x86_64-gcc, mingw-w64-x86_64-nasm, make, diffutils, pkgconf).
    2. Download FFmpeg source tarball (pinned SHA-256), verify its PGP signature when gpg exists.
    3. Configure a minimal LGPL-only build (--disable-gpl --disable-nonfree --disable-version3).
    4. make; relink with V=1 to capture the exact link command; make install.
    5. Copy binaries, write compliance copies and checksums.

  Run (Windows PowerShell 5.1):
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1

  First-time full bootstrap (MSYS2 download + packages):
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1 -BootstrapMsys

  Rebuild from scratch (-Force removes and re-extracts the build tree first):
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1 -Force

  Notes:
    - Script is ASCII-only so Windows PowerShell 5.1 parses it without BOM issues.
    - MSYS2 must live at <MsysRoot> whose leaf directory is 'msys64' (tar layout of the base archive).
    - The FFmpeg tarball and optional MSYS2 archive are cached in <DownloadDir>.
#>
[CmdletBinding()]
param(
    [string]$Root = 'D:\toolchains\ffmpeg-sidecar',
    [string]$MsysRoot = 'D:\toolchains\msys64',
    [string]$DownloadDir = 'D:\toolchains\downloads',
    [string]$FfmpegVersion = '9.1',
    [string]$FfmpegSha256 = '1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433',
    [string]$MsysBaseArchive = 'msys2-base-x86_64-20261216.tar.xz',
    [string]$MsysBaseUrl = 'https://github.com/msys2/msys2-installer/releases/download/2026-12-16/msys2-base-x86_64-20261216.tar.xz',
    [string]$MsysBaseSha256 = '4fc0648206189b7a97146dcd52ab305e26f64475910d7933f2e905d3d5c2b702',
    [string]$GpgKeyFingerprint = 'FCF986EA15E6E293A5644F10B4322F04D67658D8',
    [switch]$BootstrapMsys,
    [switch]$Force,
    [int]$Jobs = 0
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if ($Jobs -le 0) {
    $Jobs = [Math]::Min(12, [Environment]::ProcessorCount)
    if ($Jobs -lt 1) { $Jobs = 1 }
}

function Write-Step([string]$Message) {
    Write-Host "==> $Message"
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function ConvertTo-MsysPath([string]$WinPath) {
    $p = $WinPath -replace '\\', '/'
    if ($p -match '^([A-Za-z]):/(.*)$') {
        return '/' + $Matches[1].ToLowerInvariant() + '/' + $Matches[2]
    }
    return $p
}

function Download-File([string]$Url, [string]$Path) {
    if (Test-Path -LiteralPath $Path) { return }
    $tmp = $Path + '.part'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -Force -LiteralPath $tmp }
    Write-Step "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -TimeoutSec 900
    Move-Item -Force -LiteralPath $tmp -Destination $Path
}

function Get-LogTail([string]$Path, [int]$Count) {
    if (Test-Path -LiteralPath $Path) {
        return (Get-Content -LiteralPath $Path -Tail $Count | Out-String)
    }
    return ''
}

# ---------------------------------------------------------------- paths
$srcParent = Join-Path $Root 'compliance\source'
$srcDir = Join-Path $srcParent "ffmpeg-$FfmpegVersion"
$binDir = Join-Path $Root 'bin'
$cfgDir = Join-Path $Root 'compliance\config'
$licenseDir = Join-Path $Root 'compliance\licenses'
$relinkDir = Join-Path $Root 'compliance\relink'
$relinkLibs = Join-Path $relinkDir 'libs'
$relinkInclude = Join-Path $relinkDir 'include'
$relinkUnstripped = Join-Path $relinkDir 'unstripped'

foreach ($d in @($Root, $binDir, $cfgDir, $licenseDir, $relinkDir, $relinkLibs, $relinkInclude, $relinkUnstripped, $srcParent, $DownloadDir)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}

$posixRoot = ConvertTo-MsysPath $Root
$posixSrc = ConvertTo-MsysPath $srcDir
$posixCfg = ConvertTo-MsysPath $cfgDir

# ---------------------------------------------------------------- MSYS2 toolchain
if ($BootstrapMsys) {
    $archive = Join-Path $DownloadDir $MsysBaseArchive
    Download-File -Url $MsysBaseUrl -Path $archive
    $archiveHash = Get-Sha256 $archive
    if ($archiveHash -ne $MsysBaseSha256.ToLowerInvariant()) {
        throw "MSYS2 archive SHA-256 mismatch: expected $MsysBaseSha256, got $archiveHash"
    }
    $bashPath = Join-Path $MsysRoot 'usr\bin\bash.exe'
    if (-not (Test-Path -LiteralPath $bashPath)) {
        if ((Split-Path -Leaf $MsysRoot) -ne 'msys64') {
            throw "MsysRoot leaf must be 'msys64' because the MSYS2 base archive extracts to that directory."
        }
        $parent = Split-Path -Parent $MsysRoot
        Write-Step "Extracting $MsysBaseArchive to $parent"
        & tar.exe -xf $archive -C $parent
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $bashPath)) {
            throw "MSYS2 extraction failed (exit $LASTEXITCODE)"
        }
    }
    $env:MSYSTEM = 'MINGW64'
    $bootstrapCmd = 'set -e; pacman-key --init; pacman-key --populate msys2; pacman -Sy --noconfirm; pacman -S --noconfirm --needed mingw-w64-x86_64-gcc mingw-w64-x86_64-nasm make diffutils pkgconf'
    Write-Step 'Bootstrapping MSYS2 packages (needs network; repo.msys2.org / mirrors)'
    & $bashPath -lc $bootstrapCmd
    if ($LASTEXITCODE -ne 0) { throw "MSYS2 package bootstrap failed (exit $LASTEXITCODE)" }
}

$bash = Join-Path $MsysRoot 'usr\bin\bash.exe'
if (-not (Test-Path -LiteralPath $bash)) {
    throw "MSYS2 bash not found at $bash. Re-run with -BootstrapMsys or install MSYS2 at -MsysRoot."
}
$env:MSYSTEM = 'MINGW64'
Remove-Item Env:MSYS2_ARG_CONV_EXCL -ErrorAction SilentlyContinue
# The linker flag --no-insert-timestamp zeroes the PE timestamp of ffmpeg_g.exe; GNU strip
# otherwise writes the current time back into ffmpeg.exe. SOURCE_DATE_EPOCH=0 keeps strip
# deterministic so repeated relinks produce byte-identical binaries.
$env:SOURCE_DATE_EPOCH = '0'
& $bash -lc 'command -v gcc >/dev/null 2>&1 && command -v nasm >/dev/null 2>&1 && command -v make >/dev/null 2>&1 && command -v objdump >/dev/null 2>&1'
if ($LASTEXITCODE -ne 0) {
    throw 'MSYS2 MINGW64 toolchain is incomplete (need gcc, nasm, make, objdump). Re-run with -BootstrapMsys.'
}

# ---------------------------------------------------------------- downloads
$tarball = Join-Path $DownloadDir "ffmpeg-$FfmpegVersion.tar.xz"
$ascFile = Join-Path $DownloadDir "ffmpeg-$FfmpegVersion.tar.xz.asc"
$keyFile = Join-Path $DownloadDir 'ffmpeg-devel.asc'

if (-not (Test-Path -LiteralPath $tarball)) {
    Download-File -Url "https://ffmpeg.org/releases/ffmpeg-$FfmpegVersion.tar.xz" -Path $tarball
}
$actualHash = Get-Sha256 $tarball
if ($actualHash -ne $FfmpegSha256.ToLowerInvariant()) {
    Write-Warning "Cached FFmpeg tarball hash mismatch ($actualHash); downloading it again."
    Remove-Item -Force -LiteralPath $tarball
    Download-File -Url "https://ffmpeg.org/releases/ffmpeg-$FfmpegVersion.tar.xz" -Path $tarball
    $actualHash = Get-Sha256 $tarball
    if ($actualHash -ne $FfmpegSha256.ToLowerInvariant()) {
        throw "FFmpeg tarball SHA-256 mismatch: expected $FfmpegSha256, got $actualHash"
    }
}
Write-Step "FFmpeg $FfmpegVersion tarball verified (SHA-256 $actualHash)"
Download-File -Url "https://ffmpeg.org/releases/ffmpeg-$FfmpegVersion.tar.xz.asc" -Path $ascFile
Download-File -Url 'https://ffmpeg.org/ffmpeg-devel.asc' -Path $keyFile

# PGP signature verification (SHA-256 pin already verified above; GPG adds provenance).
& $bash -lc 'command -v gpg >/dev/null 2>&1'
if ($LASTEXITCODE -eq 0) {
    $gpgLog = Join-Path $cfgDir 'gpg-verify.log'
    $posixGnupg = ConvertTo-MsysPath (Join-Path $Root '.gnupg-verify')
    $posixTarball = ConvertTo-MsysPath $tarball
    $posixAsc = ConvertTo-MsysPath $ascFile
    $posixKey = ConvertTo-MsysPath $keyFile
    $posixGpgLog = ConvertTo-MsysPath $gpgLog
    $gpgCmd = "set -e; export LC_ALL=C; rm -rf '$posixGnupg'; mkdir -p '$posixGnupg'; chmod 700 '$posixGnupg'; export GNUPGHOME='$posixGnupg'; gpg --batch --import '$posixKey' >/dev/null 2>&1; gpg --batch --status-fd 1 --verify '$posixAsc' '$posixTarball' > '$posixGpgLog' 2>&1; grep -q 'VALIDSIG $GpgKeyFingerprint' '$posixGpgLog'; rm -rf '$posixGnupg'"
    & $bash -lc $gpgCmd
    if ($LASTEXITCODE -ne 0) {
        Write-Host (Get-LogTail $gpgLog 20)
        throw "FFmpeg PGP signature verification failed (see $gpgLog)"
    }
    Write-Step "FFmpeg PGP signature verified (key $GpgKeyFingerprint; not web-of-trust certified)"
} else {
    Set-Content -LiteralPath (Join-Path $cfgDir 'gpg-verify.log') -Value 'gpg not available in MSYS2; PGP verification skipped. SHA-256 of tarball was verified.' -Encoding ASCII
    Write-Warning 'gpg not found in MSYS2; skipping PGP signature verification (SHA-256 still pinned).'
}

# ---------------------------------------------------------------- source extraction
if ($Force -and (Test-Path -LiteralPath $srcDir)) {
    Write-Step "Removing old source/build tree $srcDir"
    Remove-Item -Recurse -Force -LiteralPath $srcDir
}
if (-not (Test-Path -LiteralPath (Join-Path $srcDir 'configure'))) {
    Write-Step "Extracting FFmpeg $FfmpegVersion into $srcDir"
    & tar.exe -xf $tarball -C $srcParent
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $srcDir 'configure'))) {
        throw "Failed to extract FFmpeg source tarball (exit $LASTEXITCODE)"
    }
}

# ---------------------------------------------------------------- configure/build
$configureArgs = @(
    "--prefix=$posixRoot/build/install",
    '--arch=x86_64',
    '--target-os=mingw32',
    '--enable-static',
    '--disable-shared',
    '--disable-gpl',
    '--disable-nonfree',
    '--disable-version3',
    '--disable-programs',
    '--enable-ffmpeg',
    '--enable-ffprobe',
    '--disable-doc',
    '--disable-network',
    '--disable-autodetect',
    '--disable-iconv',
    '--disable-zlib',
    '--disable-bzlib',
    '--disable-lzma',
    '--disable-avdevice',
    '--disable-everything',
    '--enable-protocol=file,pipe',
    '--enable-demuxer=ape,ogg',
    '--enable-decoder=ape,opus',
    '--enable-parser=opus',
    '--enable-muxer=pcm_s16le,pcm_f32le,wav',
    '--enable-encoder=pcm_s16le,pcm_f32le',
    '--enable-filter=aresample',
    "--extra-ldflags='-static -Wl,--no-insert-timestamp'"
)
$configureLine = './configure ' + ($configureArgs -join ' ')
$markerFile = Join-Path $cfgDir 'configure.args.txt'
$markerText = $configureLine + [char]10

$needBuild = $true
if (-not $Force -and (Test-Path -LiteralPath $markerFile) -and (Test-Path -LiteralPath (Join-Path $binDir 'ffmpeg.exe')) -and (Test-Path -LiteralPath (Join-Path $binDir 'ffprobe.exe'))) {
    $oldMarker = (Get-Content -LiteralPath $markerFile -Raw)
    if ($oldMarker -ne $null -and $oldMarker.Trim() -eq $configureLine.Trim()) {
        $needBuild = $false
        Write-Step 'Existing sidecar binaries match configure.args.txt; skipping configure/make (use -Force to rebuild).'
    }
}

if ($needBuild) {
    Set-Content -LiteralPath $markerFile -Value $configureLine -Encoding ASCII
    Write-Step "Configuring FFmpeg $FfmpegVersion (LGPL-only, minimal audio decoders)"
    & $bash -lc "cd '$posixSrc' && $configureLine > '$posixCfg/configure.log' 2>&1"
    if ($LASTEXITCODE -ne 0) {
        Write-Host (Get-LogTail (Join-Path $cfgDir 'configure.log') 30)
        throw "FFmpeg configure failed (exit $LASTEXITCODE)"
    }
    Write-Step "Building FFmpeg (make -j$Jobs)"
    & $bash -lc "cd '$posixSrc' && make -j$Jobs > '$posixCfg/build.log' 2>&1"
    if ($LASTEXITCODE -ne 0) {
        Write-Host (Get-LogTail (Join-Path $cfgDir 'build.log') 40)
        throw "FFmpeg make failed (exit $LASTEXITCODE)"
    }
}

# Always relink with V=1 (fast) so relink.log holds the exact gcc link and strip commands,
# and so the preserved build tree is proven to relink after the first build.
Write-Step 'Relinking programs with V=1 to capture the exact link and strip commands'
& $bash -lc "cd '$posixSrc' && rm -f ffmpeg.exe ffprobe.exe ffmpeg_g.exe ffprobe_g.exe && make V=1 ffmpeg.exe ffprobe.exe > '$posixCfg/relink.log' 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Host (Get-LogTail (Join-Path $cfgDir 'relink.log') 30)
    throw "FFmpeg relink failed (exit $LASTEXITCODE)"
}
Write-Step 'Installing binaries, static libraries and headers into the staging prefix'
& $bash -lc "cd '$posixSrc' && make install > '$posixCfg/install.log' 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Host (Get-LogTail (Join-Path $cfgDir 'install.log') 30)
    throw "FFmpeg make install failed (exit $LASTEXITCODE)"
}
foreach ($name in @('ffmpeg.exe', 'ffprobe.exe')) {
    $from = Join-Path $srcDir $name
    if (-not (Test-Path -LiteralPath $from)) { throw "Built binary missing: $from" }
    Copy-Item -Force -LiteralPath $from -Destination (Join-Path $binDir $name)
}
foreach ($name in @('ffmpeg_g.exe', 'ffprobe_g.exe')) {
    $from = Join-Path $srcDir $name
    if (Test-Path -LiteralPath $from) { Copy-Item -Force -LiteralPath $from -Destination (Join-Path $relinkUnstripped $name) }
}

# ---------------------------------------------------------------- compliance copies
Write-Step 'Writing compliance materials'
foreach ($lic in @('LICENSE.md', 'COPYING.LGPLv2.1', 'COPYING.LGPLv3', 'COPYING.GPLv2', 'COPYING.GPLv3')) {
    $licPath = Join-Path $srcDir $lic
    if (Test-Path -LiteralPath $licPath) {
        Copy-Item -Force -LiteralPath $licPath -Destination (Join-Path $licenseDir $lic)
    }
}

Copy-Item -Force -LiteralPath $tarball -Destination (Join-Path $srcParent "ffmpeg-$FfmpegVersion.tar.xz")
Copy-Item -Force -LiteralPath $ascFile -Destination (Join-Path $srcParent "ffmpeg-$FfmpegVersion.tar.xz.asc")
Copy-Item -Force -LiteralPath $keyFile -Destination (Join-Path $srcParent 'ffmpeg-devel.asc')

$sourceInfo = @(
    "FFmpeg $FfmpegVersion corresponding source",
    "Upstream URL: https://ffmpeg.org/releases/ffmpeg-$FfmpegVersion.tar.xz",
    "SHA-256: $FfmpegSha256",
    "Signature URL: https://ffmpeg.org/releases/ffmpeg-$FfmpegVersion.tar.xz.asc",
    "Signing key: https://ffmpeg.org/ffmpeg-devel.asc (fingerprint $GpgKeyFingerprint)",
    "PGP verification log: compliance/config/gpg-verify.log",
    "Full build tree (source, objects, static libraries, generated config): compliance/source/ffmpeg-$FfmpegVersion/",
    "License: GNU LGPL version 2.1 or later (configured with --disable-gpl --disable-nonfree --disable-version3)",
    "Build script (in git repo): scripts/build-ffmpeg-sidecar.ps1"
) -join [char]10

[System.IO.File]::WriteAllText((Join-Path $srcParent 'SOURCE.txt'), $sourceInfo + [char]10, [System.Text.Encoding]::ASCII)

foreach ($rel in @('config.h', 'config.asm', 'config_components.h', 'config_components.asm', 'ffbuild\config.mak', 'ffbuild\config.log')) {
    $p = Join-Path $srcDir $rel
    if (Test-Path -LiteralPath $p) {
        Copy-Item -Force -LiteralPath $p -Destination (Join-Path $cfgDir (Split-Path -Leaf $p))
    }
}
$libSrc = Join-Path $Root 'build\install\lib'
if (-not (Test-Path -LiteralPath $libSrc)) { throw "Installed static libraries not found: $libSrc" }
Copy-Item -Force -Path (Join-Path $libSrc '*.a') -Destination $relinkLibs
$incSrc = Join-Path $Root 'build\install\include'
if (-not (Test-Path -LiteralPath $incSrc)) { throw "Installed headers not found: $incSrc" }
Copy-Item -Force -Path (Join-Path $incSrc '*') -Destination $relinkInclude -Recurse

$relinkLogPath = Join-Path $cfgDir 'relink.log'
$linkLines = @()
$stripLines = @()
if (Test-Path -LiteralPath $relinkLogPath) {
    $linkLines = @(Get-Content -LiteralPath $relinkLogPath | Where-Object { $_ -match '-o\s+(ffmpeg|ffprobe)_g\.exe' })
    $stripLines = @(Get-Content -LiteralPath $relinkLogPath | Where-Object { $_ -match '^strip\s+-o\s+(ffmpeg|ffprobe)\.exe' })
}
if ($linkLines.Count -eq 0) {
    Write-Warning 'No link command lines found in relink.log; see the log manually.'
}
[System.IO.File]::WriteAllText((Join-Path $relinkDir 'ffmpeg-link-command.txt'), (($linkLines -join [char]10) + [char]10), [System.Text.Encoding]::ASCII)
[System.IO.File]::WriteAllText((Join-Path $relinkDir 'ffmpeg-strip-command.txt'), (($stripLines -join [char]10) + [char]10), [System.Text.Encoding]::ASCII)

$relinkLines = @(
    '#!/usr/bin/env bash',
    '# Relink ffmpeg.exe / ffprobe.exe from the preserved FFmpeg 9.1 build tree and static libraries.',
    '# personal-music S2-01 LGPL relinking material (generated by scripts/build-ffmpeg-sidecar.ps1).',
    'set -euo pipefail',
    'SRC="${1:-/d/toolchains/ffmpeg-sidecar/compliance/source/ffmpeg-9.1}"',
    'JOBS="${JOBS:-4}"',
    'export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-0}"',
    'if [ "$#" -gt 0 ]; then shift; fi',
    'cd "$SRC"',
    'echo "Relinking in $SRC with $(command -v gcc)"',
    'if [ "$#" -gt 0 ]; then make -j"$JOBS" V=1 "$@"; else make -j"$JOBS" V=1 ffmpeg.exe ffprobe.exe; fi'
)
[System.IO.File]::WriteAllText((Join-Path $relinkDir 'relink-ffmpeg.sh'), (($relinkLines -join [char]10) + [char]10), [System.Text.Encoding]::ASCII)
& $bash -lc "chmod +x '$(ConvertTo-MsysPath (Join-Path $relinkDir 'relink-ffmpeg.sh'))'" 2>$null

# ---------------------------------------------------------------- introspect binaries
$posixBinDir = ConvertTo-MsysPath $binDir
$inspectCmd = "set -e; cd '$posixRoot'; " +
    "./bin/ffmpeg.exe -hide_banner -version > 'compliance/config/ffmpeg-version.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -buildconf > 'compliance/config/ffmpeg-buildconf.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -L > 'compliance/config/ffmpeg-license.txt' 2>&1 || true; " +
    "./bin/ffmpeg.exe -hide_banner -decoders > 'compliance/config/ffmpeg-decoders.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -encoders > 'compliance/config/ffmpeg-encoders.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -demuxers > 'compliance/config/ffmpeg-demuxers.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -muxers > 'compliance/config/ffmpeg-muxers.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -protocols > 'compliance/config/ffmpeg-protocols.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -filters > 'compliance/config/ffmpeg-filters.txt' 2>&1; " +
    "./bin/ffmpeg.exe -hide_banner -formats > 'compliance/config/ffmpeg-formats.txt' 2>&1; " +
    "./bin/ffprobe.exe -hide_banner -version > 'compliance/config/ffprobe-version.txt' 2>&1; " +
    "objdump -p bin/ffmpeg.exe | grep 'DLL Name' > 'compliance/config/ffmpeg-pe-imports.txt' || true; " +
    "objdump -p bin/ffprobe.exe | grep 'DLL Name' > 'compliance/config/ffprobe-pe-imports.txt' || true; " +
    "pacman -Q mingw-w64-x86_64-gcc mingw-w64-x86_64-binutils mingw-w64-x86_64-nasm mingw-w64-x86_64-winpthreads mingw-w64-x86_64-crt mingw-w64-x86_64-headers make diffutils pkgconf > 'compliance/config/toolchain-versions.txt' 2>&1; " +
    "echo '--- versions ---' >> 'compliance/config/toolchain-versions.txt'; " +
    "gcc --version | head -1 >> 'compliance/config/toolchain-versions.txt'; nasm -v >> 'compliance/config/toolchain-versions.txt'; make --version | head -1 >> 'compliance/config/toolchain-versions.txt'; ld --version | head -1 >> 'compliance/config/toolchain-versions.txt'; uname -a >> 'compliance/config/toolchain-versions.txt'"
& $bash -lc $inspectCmd
if ($LASTEXITCODE -ne 0) { throw "Failed to introspect built binaries (exit $LASTEXITCODE)" }

$versionText = Get-Content -LiteralPath (Join-Path $cfgDir 'ffmpeg-version.txt') -Raw
foreach ($flag in @('--disable-gpl', '--disable-nonfree', '--disable-version3')) {
    if ($versionText -notmatch [regex]::Escape($flag)) { throw "ffmpeg -version does not contain $flag" }
}
$decText = Get-Content -LiteralPath (Join-Path $cfgDir 'ffmpeg-decoders.txt') -Raw
if ($decText -notmatch '(?m)^\s*A\S*\s+ape\s') { throw 'ape decoder missing from ffmpeg -decoders' }
if ($decText -notmatch '(?m)^\s*A\S*\s+opus\s') { throw 'opus decoder missing from ffmpeg -decoders' }
$muxText = Get-Content -LiteralPath (Join-Path $cfgDir 'ffmpeg-muxers.txt') -Raw
foreach ($m in @('f32le', 's16le', 'wav')) {
    if ($muxText -notmatch [regex]::Escape($m)) { throw "muxer/format $m missing from ffmpeg -muxers" }
}
$peText = Get-Content -LiteralPath (Join-Path $cfgDir 'ffmpeg-pe-imports.txt') -Raw
foreach ($bad in @('libgcc', 'libwinpthread', 'libstdc++', 'avcodec', 'avformat', 'avutil', 'swresample', 'swscale', 'avfilter')) {
    if ($peText -match [regex]::Escape($bad)) { throw "ffmpeg.exe imports non-system DLL matching '$bad'; the build is not self-contained." }
}

# ---------------------------------------------------------------- README/manifest/hashes
$ffmpegPath = Join-Path $binDir 'ffmpeg.exe'
$ffprobePath = Join-Path $binDir 'ffprobe.exe'
$ffmpegSha = Get-Sha256 $ffmpegPath
$ffprobeSha = Get-Sha256 $ffprobePath
$ffmpegSize = (Get-Item -LiteralPath $ffmpegPath).Length
$ffprobeSize = (Get-Item -LiteralPath $ffprobePath).Length

$builtUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

$readmeLines = @(
    'personal-music FFmpeg sidecar - compliance materials (S2-01)',
    '================================================================',
    "Generated: $builtUtc",
    '',
    'Component',
    "  FFmpeg $FfmpegVersion (official release tarball from https://ffmpeg.org/releases/ffmpeg-$FfmpegVersion.tar.xz)",
    "  Tarball SHA-256: $FfmpegSha256",
    "  PGP signature: ffmpeg-$FfmpegVersion.tar.xz.asc, key fingerprint $GpgKeyFingerprint (see config/gpg-verify.log)",
    '  License: GNU LGPL version 2.1 or later.',
    '  Configured with --disable-gpl --disable-nonfree --disable-version3; no external libraries.',
    '  Enabled decoders: ape, opus. Demuxers: ape, ogg. Encoders: pcm_s16le, pcm_f32le.',
    '  Enabled runtime output formats: s16le, f32le, wav (muxers pcm_s16le, pcm_f32le, wav).',
    '  Protocols: file, pipe. Parser: opus. Filters: aresample plus configure-selected defaults.',
    '',
    'Binaries (not stored in the git repository)',
    "  bin\ffmpeg.exe   $ffmpegSize bytes   SHA-256 $ffmpegSha",
    "  bin\ffprobe.exe  $ffprobeSize bytes   SHA-256 $ffprobeSha",
    '',
    'Static linking and relinking materials (plan 01 section 6.4)',
    '  ffmpeg.exe and ffprobe.exe statically link the FFmpeg static libraries (libavcodec,',
    '  libavformat, libavutil, libavfilter, libswresample, libswscale) and the GCC runtime.',
    '  The following materials are kept so a recipient can modify FFmpeg and relink the programs:',
    '  1. Full FFmpeg source plus build tree with original object files (.o), static libraries (.a),',
    '     unstripped programs (ffmpeg_g.exe, ffprobe_g.exe) and generated configuration:',
    "     compliance/source/ffmpeg-$FfmpegVersion/",
    '  2. Installed static libraries and headers: compliance/relink/libs/*.a, compliance/relink/include/',
    '  3. Exact gcc link and strip commands captured from make V=1 (the link step creates',
    '     ffmpeg_g.exe / ffprobe_g.exe, which strip turns into ffmpeg.exe / ffprobe.exe):',
    '     compliance/relink/ffmpeg-link-command.txt and compliance/relink/ffmpeg-strip-command.txt',
    '  4. Build configuration and logs: compliance/config/ (configure.args.txt, configure.log,',
    '     config.h, config.asm, config.mak, build.log, relink.log, install.log)',
    '  5. Relink helper: compliance/relink/relink-ffmpeg.sh (run with bash from MSYS2)',
    "  6. Original source archive: compliance/source/ffmpeg-$FfmpegVersion.tar.xz (+ .asc, ffmpeg-devel.asc)",
    '',
    '  Relink with the preserved MSYS2 MINGW64 toolchain:',
    "    cd /d/toolchains/ffmpeg-sidecar/compliance/source/ffmpeg-$FfmpegVersion",
    '    make -j4 ffmpeg.exe ffprobe.exe',
    '  or:',
    '    bash /d/toolchains/ffmpeg-sidecar/compliance/relink/relink-ffmpeg.sh',
    '  After editing FFmpeg sources, run make to rebuild the static libraries and programs.',
    '  The same build can be reproduced from scratch with scripts/build-ffmpeg-sidecar.ps1.',
    '  LDFLAGS include -Wl,--no-insert-timestamp so that repeated relinks are byte-identical.',
    '',
    'License texts',
    '  compliance/licenses/LICENSE.md, COPYING.LGPLv2.1, COPYING.LGPLv3, COPYING.GPLv2, COPYING.GPLv3',
    '  GPL components are not enabled; the GPL license files are included because they are part of',
    '  the upstream source tree.',
    '',
    'Source availability',
    "  Corresponding source is included here (source archive + full build tree) and is also available at",
    "  https://ffmpeg.org/releases/ffmpeg-$FfmpegVersion.tar.xz.",
    '',
    'Note: this material package is intended to support LGPL compliance; final legal review and the',
    'product-facing third-party notices remain with the project owner.'
)
[System.IO.File]::WriteAllText((Join-Path $Root 'compliance\README.md'), (($readmeLines -join [char]10) + [char]10), [System.Text.Encoding]::ASCII)

$manifest = [ordered]@{
    product           = 'personal-music FFmpeg sidecar'
    stage             = 'S2-01 phase 1'
    ffmpeg_version    = $FfmpegVersion
    license           = 'LGPL-2.1-or-later (GPL, nonfree, version3 disabled)'
    configure         = $configureLine
    built_utc         = $builtUtc
    decoders          = @('ape', 'opus')
    demuxers          = @('ape', 'ogg')
    encoders          = @('pcm_s16le', 'pcm_f32le')
    muxers            = @('pcm_s16le (format s16le)', 'pcm_f32le (format f32le)', 'wav')
    protocols         = @('file', 'pipe')
    ffmpeg_exe        = [ordered]@{ path = 'bin/ffmpeg.exe'; bytes = $ffmpegSize; sha256 = $ffmpegSha }
    ffprobe_exe       = [ordered]@{ path = 'bin/ffprobe.exe'; bytes = $ffprobeSize; sha256 = $ffprobeSha }
    relink_materials  = 'compliance/source/ffmpeg-' + $FfmpegVersion + ' (full build tree), compliance/relink (libs, headers, link commands, relink script)'
    compliance_readme = 'compliance/README.md'
    source_archive    = "compliance/source/ffmpeg-$FfmpegVersion.tar.xz (sha256 $FfmpegSha256)"
}
$manifestJson = $manifest | ConvertTo-Json -Depth 6
$manifestJson = $manifestJson.Replace('\u0027', "'")
Set-Content -LiteralPath (Join-Path $Root 'manifest.json') -Value $manifestJson -Encoding ASCII

$hashFiles = @(
    $ffmpegPath,
    $ffprobePath,
    (Join-Path $Root 'manifest.json'),
    (Join-Path $Root 'compliance\README.md'),
    (Join-Path $srcParent "ffmpeg-$FfmpegVersion.tar.xz"),
    (Join-Path $srcParent "ffmpeg-$FfmpegVersion.tar.xz.asc"),
    (Join-Path $srcParent 'ffmpeg-devel.asc'),
    (Join-Path $srcParent 'SOURCE.txt'),
    (Join-Path $relinkDir 'ffmpeg-link-command.txt'),
    (Join-Path $relinkDir 'ffmpeg-strip-command.txt'),
    (Join-Path $relinkDir 'relink-ffmpeg.sh'),
    (Join-Path $relinkUnstripped 'ffmpeg_g.exe'),
    (Join-Path $relinkUnstripped 'ffprobe_g.exe')
)
$hashFiles += @(Get-ChildItem -LiteralPath $cfgDir -File | ForEach-Object { $_.FullName })
$hashFiles += @(Get-ChildItem -LiteralPath $licenseDir -File | ForEach-Object { $_.FullName })
$hashFiles += @(Get-ChildItem -LiteralPath $relinkLibs -File | ForEach-Object { $_.FullName })
$hashFiles = @($hashFiles | Where-Object { Test-Path -LiteralPath $_ } | Sort-Object -Unique)

$sumLines = @()
foreach ($f in $hashFiles) {
    $rel = ($f.Substring($Root.Length) -replace '^[\\/]+', '') -replace '\\', '/'
    $sumLines += ((Get-Sha256 $f) + '  ' + $rel)
}
[System.IO.File]::WriteAllText((Join-Path $Root 'SHA256SUMS.txt'), (($sumLines -join [char]10) + [char]10), [System.Text.Encoding]::ASCII)

Write-Step 'Done'
Write-Host "  ffmpeg.exe   $ffmpegSize bytes  SHA-256 $ffmpegSha"
Write-Host "  ffprobe.exe  $ffprobeSize bytes  SHA-256 $ffprobeSha"
Write-Host "  manifest:    $(Join-Path $Root 'manifest.json')"
Write-Host "  compliance:  $(Join-Path $Root 'compliance')"
Write-Host "  checksums:   $(Join-Path $Root 'SHA256SUMS.txt')"
