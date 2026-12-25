#Requires -Version 5.1
# Dev-only local test library generator for S1 scanning/identity verification.
# Uses Windows stock audio + dev FFmpeg; generated content lives in D cache, never committed.
[CmdletBinding()]
param(
    [string]$OutDir = 'D:\toolchains\cache\pc-test-library\library',
    [string]$ExpectedCsv = 'D:\toolchains\cache\pc-test-library\expected.csv',
    [int]$Count = 120
)
$ErrorActionPreference = 'Stop'
$ff = 'D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe'
$sources = @(
    'C:\Windows\Media\chimes.wav',
    'C:\Windows\Media\Windows Foreground.wav',
    'C:\Windows\Media\Windows Ringout.wav',
    'C:\Windows\Media\Alarm01.wav'
)
if (-not (Test-Path -LiteralPath $ff)) { throw 'dev FFmpeg missing' }
foreach ($s in $sources) { if (-not (Test-Path -LiteralPath $s)) { throw ('source missing: ' + $s) } }
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OutDir) | Out-Null
$cover = Join-Path (Split-Path -Parent $OutDir) 'cover.jpg'
if (-not (Test-Path -LiteralPath $cover)) {
    & $ff -hide_banner -loglevel error -y -f lavfi -i 'color=c=0x2f6b5f:s=256x256' -frames:v 1 -q:v 4 $cover
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $cover)) { throw ('cover generation failed: ' + $cover) }
}
if (Test-Path -LiteralPath $OutDir) { Remove-Item -LiteralPath $OutDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$folders = @('Album A', 'Album B', '中文专辑', 'Deep\Level 2')
$rows = @()
for ($i = 0; $i -lt $Count; $i++) {
    $n = $i + 1
    $src = $sources[$i % $sources.Count]
    $folder = $folders[$i % $folders.Count]
    $dir = Join-Path $OutDir $folder
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $ext = @('mp3', 'flac', 'wav')[$i % 3]
    if ($i -eq 0) { $ext = 'MP3' }
    $title = if (($i % 2) -eq 0) { '曲目 ' + $n } else { 'Track ' + $n }
    $artist = if (($i % 2) -eq 0) { '测试艺人' } else { 'Test Artist' }
    $album = if (($i % 3) -eq 0) { '中文专辑' } else { 'PC Test Album' }
    $albumArtist = 'Test Compilation'
    $year = (2019 + ($i % 5)).ToString()
    $genre = if (($i % 2) -eq 0) { '测试' } else { 'Testing' }
    $track = ('{0}/{1}' -f $n, $Count)
    $fileName = ('{0:000} - {1}.{2}' -f $n, $title, $ext)
    $outFile = Join-Path $dir $fileName
    $common = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $src)
    if ($ext -ieq 'wav') {
        $args2 = $common + @('-c:a', 'pcm_s16le', '-write_id3v2', '1', '-metadata', ('title=' + $title), '-metadata', ('artist=' + $artist), '-metadata', ('album=' + $album), '-metadata', ('album_artist=' + $albumArtist), '-metadata', ('date=' + $year), '-metadata', ('genre=' + $genre), '-metadata', ('track=' + $track), '-metadata', 'disc=1/1', $outFile)
    } elseif ($ext -ieq 'mp3') {
        $args2 = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $src, '-i', $cover, '-map', '0:a', '-map', '1:v', '-c:a', 'libmp3lame', '-b:a', '96k', '-c:v', 'mjpeg', '-disposition:v', 'attached_pic', '-id3v2_version', '3', '-metadata', ('title=' + $title), '-metadata', ('artist=' + $artist), '-metadata', ('album=' + $album), '-metadata', ('album_artist=' + $albumArtist), '-metadata', ('date=' + $year), '-metadata', ('genre=' + $genre), '-metadata', ('track=' + $track), '-metadata', 'disc=1/1', $outFile)
    } else {
        $args2 = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $src, '-i', $cover, '-map', '0:a', '-map', '1:v', '-c:a', 'flac', '-c:v', 'mjpeg', '-disposition:v', 'attached_pic', '-metadata', ('title=' + $title), '-metadata', ('artist=' + $artist), '-metadata', ('album=' + $album), '-metadata', ('album_artist=' + $albumArtist), '-metadata', ('date=' + $year), '-metadata', ('genre=' + $genre), '-metadata', ('track=' + $track), '-metadata', 'disc=1/1', $outFile)
    }
    & $ff @args2 2>$null
    if ($LASTEXITCODE -ne 0) { throw ('ffmpeg failed for ' + $outFile) }
    $rel = (Join-Path $folder $fileName).Replace('\', '/')
    $rows += [pscustomobject]@{ relative_path = $rel; title = $title; artist = $artist; album = $album; album_artist = $albumArtist; year = $year; genre = $genre; track = $track; format = $ext.ToLowerInvariant() }
    if (($n % 20) -eq 0) { Write-Output ('generated ' + $n + '/' + $Count) }
}
# Unsupported / unrelated / corrupt additions for scanner edge cases.
Set-Content -LiteralPath (Join-Path $OutDir 'notes.txt') -Value 'not audio' -Encoding ASCII
Copy-Item -LiteralPath $cover -Destination (Join-Path $OutDir 'cover.jpg') -Force
$firstWav = Get-ChildItem -LiteralPath $OutDir -Recurse -Filter '*.wav' | Select-Object -First 1
if ($firstWav) { Copy-Item -LiteralPath $firstWav.FullName -Destination (Join-Path $OutDir 'mislabelled.ogg') -Force }
Set-Content -LiteralPath (Join-Path $OutDir 'corrupt.mp3') -Value 'this is not an audio file' -Encoding ASCII
$rows | Export-Csv -LiteralPath $ExpectedCsv -NoTypeInformation -Encoding UTF8
Write-Output ('DONE valid=' + $rows.Count + ' out=' + $OutDir + ' expected=' + $ExpectedCsv)
