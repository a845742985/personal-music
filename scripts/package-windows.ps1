#Requires -Version 5.1
# Windows release packaging for personal-music (S5-03). ASCII-only for Windows
# PowerShell 5.1. Produces:
#   <OutputDir>\personal-music-<Version>-windows-x64-setup.exe
#   <OutputDir>\SHA256SUMS.txt
# The asset name matches packages/pm_update release_asset.dart
# (releaseAssetNameFor(windowsX64, SemVer)).
#
# Prerequisites: scripts/env.ps1 toolchain, scripts/installer/personal-music.iss,
# Inno Setup 7.1.1 at D:\toolchains\inno-setup\ISCC.exe (override -IsccPath) and
# the pinned FFmpeg sidecar package at D:\toolchains\ffmpeg-sidecar (override
# -FfmpegSidecarDir). By default the installer is NOT code-signed.
#
# Release metadata is passed to the build as PM_VERSION/PM_BUILD/
# PM_RELEASE_BUILD=true dart-defines and as Flutter --build-name/--build-number
# (which drives the Windows version resource through FLUTTER_VERSION). The
# package checks apps/pc/pubspec.yaml, docs/release/sbom.cdx.json and the built
# personal_music_pc.exe version resource against -Version/-Build.

[CmdletBinding()]
param(
    [string]$Version = '',
    [int]$Build = -1,
    [string]$OutputDir = '',
    [switch]$SkipBuild,
    [switch]$SkipInstallerCompile,
    [switch]$Sign,
    [string]$SignToolName = '',
    [string]$SignToolCommand = '',
    [string]$Compression = 'lzma2/max',
    [string]$IsccPath = 'D:\toolchains\inno-setup\ISCC.exe',
    [string]$FfmpegSidecarDir = 'D:\toolchains\ffmpeg-sidecar',
    [string]$WorkRoot = 'D:\toolchains\cache\pm-package',
    [string]$RunnerDir = '',
    [switch]$RequireTag,
    [switch]$AllowDirty,
    [switch]$Force,
    [switch]$KeepWorkDir
)

$ErrorActionPreference = 'Stop'
$script:RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$script:PinnedFfmpegSha256 = '88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee'
$script:PinnedFfprobeSha256 = '263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d'
$script:WorkDir = $null
$script:WorkRootUsed = $null
$script:PackagingSucceeded = $false

function Write-Step {
    param([string]$Message)
    Write-Host ('[package-windows] ' + $Message)
}

function Get-LowerSha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-File {
    param(
        [string]$Path,
        [string]$Label
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw ('Missing required file (' + $Label + '): ' + $Path)
    }
    if ((Get-Item -LiteralPath $Path).Length -le 0) {
        throw ('Required file is empty (' + $Label + '): ' + $Path)
    }
}

function Assert-LicenseTextsBundle {
    param(
        [string]$BundleDir,
        [object]$Sbom
    )
    if (-not (Test-Path -LiteralPath $BundleDir -PathType Container)) {
        throw ('docs/release/license-texts/ (A5 per-component license texts) not found. Run scripts/generate-release-compliance.py --strict (release scope) first.')
    }
    $manifestPath = Join-Path $BundleDir 'manifest.json'
    Assert-File $manifestPath 'license-texts manifest.json'
    $manifest = $null
    try {
        $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        throw ('license-texts manifest.json is not valid JSON: ' + $_.Exception.Message)
    }
    if ([string]$manifest.schemaVersion -ne '1.0') {
        throw ('Unsupported license-texts manifest schemaVersion: ' + [string]$manifest.schemaVersion)
    }
    if ([string]$manifest.scope.mode -ne 'pc-release') {
        throw ('license-texts manifest scope.mode is not pc-release: ' + [string]$manifest.scope.mode)
    }
    if ([string]$manifest.sbom.serialNumber -ne [string]$Sbom.serialNumber) {
        throw ('license-texts manifest was generated for a different SBOM serialNumber. Regenerate docs/release before packaging.')
    }
    $sbomComponents = @($Sbom.components)
    $manifestComponents = @($manifest.components)
    if ($manifestComponents.Count -ne $sbomComponents.Count) {
        throw ('license-texts component count (' + $manifestComponents.Count + ') does not match SBOM components (' + $sbomComponents.Count + ').')
    }
    $sbomByRef = @{}
    foreach ($component in $sbomComponents) {
        $ref = [string]$component.'bom-ref'
        if (-not $ref) { throw 'SBOM component is missing bom-ref.' }
        if ($sbomByRef.ContainsKey($ref)) { throw ('Duplicate SBOM bom-ref: ' + $ref) }
        $sbomByRef[$ref] = $component
    }
    $bundleRoot = [IO.Path]::GetFullPath($BundleDir).TrimEnd('\')
    $seenRefs = @{}
    $listedFiles = @{}
    $totalFiles = 0
    $totalBytes = [long]0
    $fallbackCount = 0
    $nestedFiles = 0
    $nestedComponents = 0
    foreach ($entry in $manifestComponents) {
        $ref = [string]$entry.bomRef
        if (-not $ref -or -not $sbomByRef.ContainsKey($ref)) {
            throw ('license-texts manifest component is not in the SBOM: ' + $ref)
        }
        if ($seenRefs.ContainsKey($ref)) { throw ('Duplicate license-texts component: ' + $ref) }
        $seenRefs[$ref] = $true
        $sbomComponent = $sbomByRef[$ref]
        $label = [string]$entry.name + '@' + [string]$entry.version
        if ([string]$sbomComponent.name -ne [string]$entry.name -or [string]$sbomComponent.version -ne [string]$entry.version) {
            throw ('license-texts manifest name/version does not match SBOM for ' + $ref)
        }
        if ([string]$entry.licenseStatus -ne 'RESOLVED') {
            throw ('license-texts component is not RESOLVED: ' + $label)
        }
        $files = @($entry.files)
        if ($files.Count -eq 0) {
            throw ('license-texts package is empty: ' + $label)
        }
        $hasLicense = $false
        $hasNested = $false
        foreach ($file in $files) {
            $rel = [string]$file.path
            if (-not $rel -or $rel.StartsWith('/') -or $rel.StartsWith('\') -or ($rel.Length -ge 2 -and $rel.Substring(1, 1) -eq ':')) {
                throw ('Unsafe license-texts file path: ' + $rel)
            }
            foreach ($segment in ($rel -split '[\\/]')) {
                if ($segment -eq '' -or $segment -eq '.' -or $segment -eq '..') {
                    throw ('Unsafe license-texts file path segment: ' + $rel)
                }
            }
            $relativeWindows = $rel.Replace('/', '\')
            $key = $relativeWindows.ToLowerInvariant()
            if ($listedFiles.ContainsKey($key)) {
                throw ('Duplicate license-texts file path in manifest: ' + $rel)
            }
            $listedFiles[$key] = $file
            $fullPath = Join-Path $BundleDir $relativeWindows
            if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
                throw ('license-texts file is missing: ' + $rel)
            }
            $actualLength = (Get-Item -LiteralPath $fullPath).Length
            if ($actualLength -le 0) {
                throw ('license-texts file is empty: ' + $rel)
            }
            if ([long]$file.bytes -ne $actualLength) {
                throw ('license-texts byte size mismatch for ' + $rel + ': manifest ' + [string]$file.bytes + ', disk ' + $actualLength)
            }
            $actualHash = Get-LowerSha256 $fullPath
            if ($actualHash -ne ([string]$file.sha256).ToLowerInvariant()) {
                throw ('license-texts SHA-256 mismatch for ' + $rel)
            }
            if ([string]$file.role -eq 'license') { $hasLicense = $true }
            if ([bool]$file.nested) {
                $hasNested = $true
                $nestedFiles++
            }
            $totalFiles++
            $totalBytes += $actualLength
        }
        if (-not $hasLicense) {
            throw ('license-texts package has no license-role file: ' + $label)
        }
        if ($hasNested) { $nestedComponents++ }
        if ([bool]$entry.fallback) { $fallbackCount++ }
    }
    if ($seenRefs.Count -ne $sbomByRef.Count) {
        throw ('license-texts manifest does not cover every SBOM component (manifest ' + $seenRefs.Count + ', SBOM ' + $sbomByRef.Count + ').')
    }
    foreach ($diskFile in @(Get-ChildItem -LiteralPath $BundleDir -Recurse -File -Force)) {
        $relative = $diskFile.FullName.Substring($bundleRoot.Length + 1)
        if ($relative -ieq 'manifest.json') { continue }
        if (-not $listedFiles.ContainsKey($relative.ToLowerInvariant())) {
            throw ('Unlisted file in license-texts: ' + $relative)
        }
    }
    $totals = $manifest.totals
    if ([int]$totals.components -ne $manifestComponents.Count -or [int]$totals.files -ne $totalFiles -or [long]$totals.bytes -ne $totalBytes -or [int]$totals.fallbackComponents -ne $fallbackCount -or [int]$totals.nestedFiles -ne $nestedFiles -or [int]$totals.nestedComponents -ne $nestedComponents -or [int]$totals.missingComponents -ne 0) {
        throw ('license-texts manifest totals do not match validated content (components=' + $manifestComponents.Count + ', files=' + $totalFiles + ', bytes=' + $totalBytes + ', nestedFiles=' + $nestedFiles + ', nestedComponents=' + $nestedComponents + ', fallback=' + $fallbackCount + ').')
    }
    return [pscustomobject]@{
        Components = $manifestComponents.Count
        Files = $totalFiles
        Bytes = $totalBytes
        NestedFiles = $nestedFiles
        NestedComponents = $nestedComponents
        FallbackComponents = $fallbackCount
        ManifestSha256 = (Get-LowerSha256 $manifestPath)
    }
}


function Resolve-FromRepo {
    param([string]$Path)
    if ([IO.Path]::IsPathRooted($Path)) {
        return [IO.Path]::GetFullPath($Path)
    }
    return [IO.Path]::GetFullPath((Join-Path $script:RepoRoot $Path))
}

function Invoke-Robocopy {
    param(
        [string]$Source,
        [string]$Destination,
        [string[]]$ExtraArgs = @()
    )
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    }
    $roboArgs = @($Source, $Destination, '/E', '/R:2', '/W:1', '/NFL', '/NDL', '/NJH', '/NJS', '/NP')
    if (@($ExtraArgs).Count -gt 0) {
        $roboArgs += $ExtraArgs
    }
    & robocopy.exe @roboArgs | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw ('robocopy failed with exit code ' + $LASTEXITCODE + ': ' + $Source + ' -> ' + $Destination)
    }
}

function Assert-ReleaseRunner {
    param(
        [string]$Runner,
        [string]$ReleaseVersion,
        [int]$ReleaseBuild,
        [string]$SidecarRoot
    )
    $exePath = Join-Path $Runner 'personal_music_pc.exe'
    Assert-File $exePath 'Release runner executable'
    Assert-File (Join-Path $Runner 'flutter_windows.dll') 'Flutter Windows runtime DLL'
    Assert-File (Join-Path $Runner 'data\icudtl.dat') 'Flutter ICU data'
    Assert-File (Join-Path $Runner 'data\app.so') 'Flutter AOT snapshot (data\app.so)'

    $assetsDir = Join-Path $Runner 'data\flutter_assets'
    if (-not (Test-Path -LiteralPath $assetsDir -PathType Container)) {
        throw ('Release runner is missing data\flutter_assets: ' + $assetsDir)
    }
    if (-not (Get-ChildItem -LiteralPath $assetsDir -Recurse -File | Select-Object -First 1)) {
        throw ('Release runner data\flutter_assets is empty: ' + $assetsDir)
    }
    if (Test-Path -LiteralPath (Join-Path $assetsDir 'kernel_blob.bin')) {
        throw 'Runner output contains data\flutter_assets\kernel_blob.bin (a debug/JIT build marker). Refusing to package a non-Release build.'
    }

    $parts = $ReleaseVersion.Split('.')
    $expectedQuad = $parts[0] + '.' + $parts[1] + '.' + $parts[2] + '.' + $ReleaseBuild
    $versionInfo = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($exePath)
    $fileQuad = '' + $versionInfo.FileMajorPart + '.' + $versionInfo.FileMinorPart + '.' + $versionInfo.FileBuildPart + '.' + $versionInfo.FilePrivatePart
    if ($fileQuad -ne $expectedQuad) {
        throw ('Windows file version mismatch: personal_music_pc.exe reports ' + $fileQuad + ', expected ' + $expectedQuad + '. Rebuild the Release app with matching version metadata (see docs/release/WINDOWS_PACKAGING.md).')
    }
    $productQuad = '' + $versionInfo.ProductMajorPart + '.' + $versionInfo.ProductMinorPart + '.' + $versionInfo.ProductBuildPart + '.' + $versionInfo.ProductPrivatePart
    if ($productQuad -ne $expectedQuad) {
        throw ('Windows product version mismatch: personal_music_pc.exe reports ' + $productQuad + ', expected ' + $expectedQuad + '.')
    }
    Write-Step ('Runner exe product/file version: ' + $fileQuad + ' (string: ' + $versionInfo.FileVersion + ')')

    $ffmpegDir = Join-Path $Runner 'ffmpeg'
    $expectedFiles = @(
        @{ Name = 'ffmpeg.exe'; Source = (Join-Path $SidecarRoot 'bin\ffmpeg.exe') },
        @{ Name = 'ffprobe.exe'; Source = (Join-Path $SidecarRoot 'bin\ffprobe.exe') },
        @{ Name = 'manifest.json'; Source = (Join-Path $SidecarRoot 'manifest.json') },
        @{ Name = 'SHA256SUMS.txt'; Source = (Join-Path $SidecarRoot 'SHA256SUMS.txt') }
    )
    foreach ($item in $expectedFiles) {
        $copy = Join-Path $ffmpegDir $item.Name
        Assert-File $copy ('bundled runner ffmpeg\' + $item.Name)
        if ((Get-LowerSha256 $copy) -ne (Get-LowerSha256 $item.Source)) {
            throw ('Bundled runner ffmpeg\' + $item.Name + ' does not match the verified FFmpeg sidecar package. Rebuild with scripts\pc-build.ps1.')
        }
    }
    $copiedFfmpegHash = Get-LowerSha256 (Join-Path $ffmpegDir 'ffmpeg.exe')
    $copiedFfprobeHash = Get-LowerSha256 (Join-Path $ffmpegDir 'ffprobe.exe')
    if ($copiedFfmpegHash -ne $script:PinnedFfmpegSha256 -or $copiedFfprobeHash -ne $script:PinnedFfprobeSha256) {
        throw 'Bundled runner ffmpeg\ffmpeg.exe or ffprobe.exe does not match the pinned SHA-256 values.'
    }
}

try {
    # ------------------------------------------------------------------
    # 1. Parameters, version identity, repository state
    # ------------------------------------------------------------------
    if ([string]::IsNullOrWhiteSpace($Version)) {
        throw 'Version is required: pass -Version X.Y.Z (numeric stable SemVer, for example 1.2.3; no leading v, prerelease or dev suffix). This script has no default development version.'
    }
    $Version = $Version.Trim()
    if ($Version -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
        throw ('Invalid -Version ''' + $Version + ''': expected X.Y.Z with numeric major/minor/patch and no leading zero, v prefix, prerelease or dev suffix.')
    }
    $versionParts = $Version.Split('.')
    foreach ($part in $versionParts) {
        if ($part.Length -gt 5 -or [int]$part -gt 65535) {
            throw ('Version component exceeds the Windows 16-bit version resource limit (65535): ' + $Version)
        }
    }
    if ($Compression -notmatch '^(none|zip(/[1-9])?|bzip(/[1-9])?|lzma(/(fast|normal|max|ultra|ultra64))?|lzma2(/(fast|normal|max|ultra|ultra64))?)$') {
        throw ('Unsupported -Compression value: ' + $Compression)
    }
    if ($Sign) {
        if ($SkipInstallerCompile) {
            throw '-Sign cannot be combined with -SkipInstallerCompile.'
        }
        if ([string]::IsNullOrWhiteSpace($SignToolName) -or [string]::IsNullOrWhiteSpace($SignToolCommand)) {
            throw '-Sign requires -SignToolName and -SignToolCommand (Inno Setup SignTool definition; the command must contain the $f placeholder). No certificate is configured by default.'
        }
        if ($SignToolName -notmatch '^[A-Za-z0-9_.-]+$') {
            throw ('Invalid -SignToolName: ' + $SignToolName + ' (letters, digits, underscore, dot and hyphen only).')
        }
        if ($SignToolCommand -notmatch '\$f') {
            throw '-SignToolCommand must contain the $f placeholder replaced by Inno Setup with the quoted file to sign.'
        }
    } elseif ($SignToolName -or $SignToolCommand) {
        throw '-SignToolName/-SignToolCommand require -Sign (unsigned builds are the default).'
    }

    $repo = $script:RepoRoot
    Write-Step ('Repository: ' + $repo)
    Assert-File (Join-Path $repo 'apps\pc\pubspec.yaml') 'PC app pubspec'
    $issPath = Join-Path $repo 'scripts\installer\personal-music.iss'
    Assert-File $issPath 'Inno Setup script'
    $outputDir = if ($OutputDir) { Resolve-FromRepo $OutputDir } else { Join-Path $repo 'dist' }
    $outputBaseName = 'personal-music-' + $Version + '-windows-x64-setup'
    $assetName = $outputBaseName + '.exe'
    $targetSetup = Join-Path $outputDir $assetName
    $sumsPath = Join-Path $outputDir 'SHA256SUMS.txt'

    if (-not $SkipInstallerCompile) {
        $isccResolved = Resolve-FromRepo $IsccPath
        Assert-File $isccResolved 'Inno Setup compiler (ISCC.exe)'
    }
    if (Test-Path -LiteralPath $targetSetup) {
        if (-not $Force) {
            throw ('Output already exists: ' + $targetSetup + '. Refusing to overwrite a release asset without -Force.')
        }
    }

    # Git identity / clean worktree check (release packaging must be reproducible).
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $headText = & git -C $repo rev-parse HEAD 2>&1
    $headExit = $LASTEXITCODE
    $statusRaw = & git -C $repo -c core.quotepath=false status --porcelain --untracked-files=normal 2>&1
    $statusExit = $LASTEXITCODE
    $ErrorActionPreference = $oldEap
    if ($headExit -ne 0) {
        throw ('Not a git worktree or git rev-parse failed: ' + ((@($headText) | ForEach-Object { [string]$_ }) -join ' '))
    }
    $head = ((@($headText) | ForEach-Object { [string]$_ }) -join ' ').Trim()
    if ($statusExit -ne 0) {
        throw ('git status failed: ' + ((@($statusRaw) | ForEach-Object { [string]$_ }) -join ' '))
    }
    $outputRel = $null
    $repoWithSep = $repo.TrimEnd('\') + '\'
    if ($outputDir.StartsWith($repoWithSep, [StringComparison]::OrdinalIgnoreCase)) {
        $outputRel = $outputDir.Substring($repoWithSep.Length).Replace('\', '/').TrimEnd('/')
    }
    $dirtyLines = @()
    foreach ($raw in @($statusRaw)) {
        $text = [string]$raw
        if ([string]::IsNullOrWhiteSpace($text)) { continue }
        if ($outputRel) {
            $statusPath = $text
            if ($statusPath.Length -ge 4) { $statusPath = $statusPath.Substring(3).Trim() }
            $statusPath = $statusPath.Trim('"')
            if ($statusPath -eq $outputRel -or $statusPath.StartsWith($outputRel + '/', [StringComparison]::OrdinalIgnoreCase)) { continue }
        }
        $dirtyLines += $text
    }
    if ($dirtyLines.Count -gt 0) {
        if (-not $AllowDirty) {
            throw ('Working tree is not clean (' + $dirtyLines.Count + ' entries). Commit/stash changes, or pass -AllowDirty only for non-release smoke tests. First entries: ' + [Environment]::NewLine + ((@($dirtyLines) | Select-Object -First 15) -join [Environment]::NewLine))
        }
        Write-Warning ('Working tree is dirty (' + $dirtyLines.Count + ' entries); -AllowDirty is set. Do NOT publish this build as a release.')
    } else {
        Write-Step 'Working tree is clean.'
    }
    Write-Step ('Git HEAD: ' + $head)
    if ($RequireTag) {
        $tagName = 'v' + $Version
        $tagCommit = $null
        $ErrorActionPreference = 'Continue'
        $tagText = & git -C $repo rev-parse -q --verify ('refs/tags/' + $tagName + '^{commit}') 2>$null
        $tagExit = $LASTEXITCODE
        $ErrorActionPreference = $oldEap
        if ($tagExit -eq 0) { $tagCommit = ((@($tagText) | ForEach-Object { [string]$_ }) -join ' ').Trim() }
        if (-not $tagCommit) {
            throw ('-RequireTag: tag ' + $tagName + ' does not exist. Create the stable vX.Y.Z tag first.')
        }
        if ($tagCommit -ne $head) {
            throw ('-RequireTag: tag ' + $tagName + ' points to ' + $tagCommit + ', not HEAD ' + $head + '. Package from the tagged commit.')
        }
        Write-Step ('Tag ' + $tagName + ' matches HEAD.')
    }

    $pubspecText = Get-Content -LiteralPath (Join-Path $repo 'apps\pc\pubspec.yaml') -Raw -Encoding UTF8
    $pubspecMatch = [regex]::Match($pubspecText, '(?m)^version:\s*([^\s#]+)')
    if (-not $pubspecMatch.Success) {
        throw 'apps/pc/pubspec.yaml has no top-level version line.'
    }
    $pubVersion = $pubspecMatch.Groups[1].Value.Trim()
    $pubMatch = [regex]::Match($pubVersion, '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\+([0-9]+)$')
    if (-not $pubMatch.Success) {
        throw ('apps/pc/pubspec.yaml version ''' + $pubVersion + ''' must be X.Y.Z+N (stable numeric SemVer plus numeric build) for release packaging.')
    }
    if ($pubMatch.Groups[1].Value -ne $versionParts[0] -or $pubMatch.Groups[2].Value -ne $versionParts[1] -or $pubMatch.Groups[3].Value -ne $versionParts[2]) {
        throw ('apps/pc/pubspec.yaml version ''' + $pubVersion + ''' does not match -Version ' + $Version + '. Update the app version before packaging.')
    }
    $pubBuildText = $pubMatch.Groups[4].Value
    if ($pubBuildText.Length -gt 5 -or [int]$pubBuildText -gt 65535) {
        throw ('apps/pc/pubspec.yaml build number exceeds 65535: ' + $pubVersion)
    }
    $pubBuild = [int]$pubBuildText
    if ($PSBoundParameters.ContainsKey('Build')) {
        if ($Build -lt 0 -or $Build -gt 65535) {
            throw '-Build must be an integer between 0 and 65535.'
        }
        if ($Build -ne $pubBuild) {
            throw ('-Build ' + $Build + ' does not match apps/pc/pubspec.yaml build number ' + $pubBuild + ' (' + $pubVersion + '). Keep them identical or omit -Build to use the pubspec build number.')
        }
    } else {
        $Build = $pubBuild
    }
    $buildLabel = [string]$Build
    $versionQuad = $versionParts[0] + '.' + $versionParts[1] + '.' + $versionParts[2] + '.' + $buildLabel
    $expectedVersionText = $Version + '+' + $buildLabel
    Write-Step ('Release identity: v' + $Version + ' build ' + $buildLabel + ' (quad ' + $versionQuad + ', asset ' + $assetName + ')')

    # ------------------------------------------------------------------
    # 2. Release compliance inputs (LICENSE, notices, legal, SBOM)
    # ------------------------------------------------------------------
    $releaseDir = Join-Path $repo 'docs\release'
    $licensePath = Join-Path $repo 'LICENSE'
    $readmePath = Join-Path $repo 'README.md'
    $noticesPath = Join-Path $releaseDir 'THIRD_PARTY_NOTICES.md'
    $sbomPath = Join-Path $releaseDir 'sbom.cdx.json'
    Assert-File $licensePath 'repository LICENSE'
    Assert-File $readmePath 'repository README.md'
    Assert-File $noticesPath 'THIRD_PARTY_NOTICES.md'
    Assert-File $sbomPath 'SBOM (CycloneDX)'
    $legalNames = @('learning.md', 'disclaimer.md', 'privacy.md', 'licenses.md')
    foreach ($legalName in $legalNames) {
        Assert-File (Join-Path $releaseDir ('legal\' + $legalName)) ('legal/' + $legalName)
    }
    if ((Get-Content -LiteralPath $licensePath -Raw -Encoding UTF8) -notmatch 'MIT License') {
        throw 'LICENSE does not look like the expected MIT license text.'
    }
    $noticesText = Get-Content -LiteralPath $noticesPath -Raw -Encoding UTF8
    if ($noticesText -notmatch 'FFmpeg') {
        throw 'THIRD_PARTY_NOTICES.md has no FFmpeg section; regenerate release compliance materials first.'
    }
    $sbom = $null
    try {
        $sbom = Get-Content -LiteralPath $sbomPath -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        throw ('docs/release/sbom.cdx.json is not valid JSON: ' + $_.Exception.Message)
    }
    if ([string]$sbom.bomFormat -ne 'CycloneDX' -or [string]$sbom.specVersion -ne '1.5') {
        throw ('SBOM must be CycloneDX 1.5 (got ' + $sbom.bomFormat + ' ' + $sbom.specVersion + ').')
    }
    $sbomRoot = $sbom.metadata.component
    if ([string]$sbomRoot.name -ne 'personal-music') {
        throw ('SBOM metadata.component.name is not personal-music: ' + $sbomRoot.name)
    }
    $sbomVersion = [string]$sbomRoot.version
    if ($sbomVersion -ne $expectedVersionText) {
        throw ('SBOM root version ''' + $sbomVersion + ''' does not match release ' + $expectedVersionText + '. Bump apps/pc/pubspec.yaml and regenerate docs/release with scripts/generate-release-compliance.py --strict before packaging.')
    }
    Write-Step ('SBOM root version matches: ' + $sbomVersion)
    $licenseTextsDir = Join-Path $releaseDir 'license-texts'
    $licenseTexts = Assert-LicenseTextsBundle -BundleDir $licenseTextsDir -Sbom $sbom
    Write-Step ('license-texts verified: ' + $licenseTexts.Components + ' components, ' + $licenseTexts.Files + ' files, ' + $licenseTexts.Bytes + ' bytes, nestedFiles ' + $licenseTexts.NestedFiles + ', fallbackComponents ' + $licenseTexts.FallbackComponents + ', manifest sha256 ' + $licenseTexts.ManifestSha256)
    Write-Warning 'Known S5-02/S5-03 blocker: the current notices/SBOM do not cover Android Gradle/Maven dependencies or the Android Media3 FFmpeg extension. Do not publish a dual-platform release until that is closed.'

    # ------------------------------------------------------------------
    # 3. FFmpeg sidecar package verification (pinned binaries + full materials)
    # ------------------------------------------------------------------
    $sidecarInput = Resolve-FromRepo $FfmpegSidecarDir
    if (-not (Test-Path -LiteralPath $sidecarInput)) {
        throw ('FFmpeg sidecar package not found: ' + $sidecarInput + '. Expected the package root (manifest.json, SHA256SUMS.txt, bin\, compliance\).')
    }
    if (Test-Path -LiteralPath $sidecarInput -PathType Leaf) {
        if ((Split-Path -Leaf $sidecarInput) -ine 'ffmpeg.exe') {
            throw ('-FfmpegSidecarDir must be the sidecar package root or bin\ffmpeg.exe; got file: ' + $sidecarInput)
        }
        $sidecarInput = Split-Path -Parent $sidecarInput
    }
    if ((Split-Path -Leaf $sidecarInput) -ieq 'bin' -and -not (Test-Path -LiteralPath (Join-Path $sidecarInput 'manifest.json'))) {
        $sidecarInput = Split-Path -Parent $sidecarInput
    }
    $sidecarRoot = $sidecarInput
    $sidecarManifestPath = Join-Path $sidecarRoot 'manifest.json'
    $sidecarSumsPath = Join-Path $sidecarRoot 'SHA256SUMS.txt'
    $sidecarCompliance = Join-Path $sidecarRoot 'compliance'
    $sidecarBin = Join-Path $sidecarRoot 'bin'
    Assert-File $sidecarManifestPath 'FFmpeg sidecar manifest.json'
    Assert-File $sidecarSumsPath 'FFmpeg sidecar SHA256SUMS.txt'
    Assert-File (Join-Path $sidecarBin 'ffmpeg.exe') 'FFmpeg sidecar bin\ffmpeg.exe'
    Assert-File (Join-Path $sidecarBin 'ffprobe.exe') 'FFmpeg sidecar bin\ffprobe.exe'
    if (-not (Test-Path -LiteralPath $sidecarCompliance -PathType Container)) {
        throw ('FFmpeg sidecar compliance directory not found: ' + $sidecarCompliance)
    }
    $ffManifest = Get-Content -LiteralPath $sidecarManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $ffVersion = [string]$ffManifest.ffmpeg_version
    if ($ffVersion -notmatch '^[0-9]+(\.[0-9]+)+$') {
        throw ('FFmpeg manifest has an invalid ffmpeg_version: ' + $ffVersion)
    }
    if ([string]$ffManifest.license -notmatch 'LGPL') {
        throw ('FFmpeg manifest license is not LGPL: ' + $ffManifest.license)
    }
    $ffConfigure = [string]$ffManifest.configure
    foreach ($flag in @('--disable-gpl', '--disable-nonfree', '--disable-version3')) {
        if ($ffConfigure -notmatch [regex]::Escape($flag)) {
            throw ('FFmpeg manifest configure is missing required LGPL-only flag ' + $flag)
        }
    }
    $ffmpegHash = Get-LowerSha256 (Join-Path $sidecarBin 'ffmpeg.exe')
    $ffprobeHash = Get-LowerSha256 (Join-Path $sidecarBin 'ffprobe.exe')
    if ($ffmpegHash -ne $script:PinnedFfmpegSha256) {
        throw ('FFmpeg sidecar ffmpeg.exe SHA-256 mismatch: expected ' + $script:PinnedFfmpegSha256 + ', got ' + $ffmpegHash)
    }
    if ($ffprobeHash -ne $script:PinnedFfprobeSha256) {
        throw ('FFmpeg sidecar ffprobe.exe SHA-256 mismatch: expected ' + $script:PinnedFfprobeSha256 + ', got ' + $ffprobeHash)
    }
    if ([string]$ffManifest.ffmpeg_exe.sha256 -ine $script:PinnedFfmpegSha256 -or [string]$ffManifest.ffprobe_exe.sha256 -ine $script:PinnedFfprobeSha256) {
        throw 'FFmpeg sidecar manifest.json hashes do not match the pinned ffmpeg.exe/ffprobe.exe values.'
    }
    if ([long]$ffManifest.ffmpeg_exe.bytes -ne (Get-Item -LiteralPath (Join-Path $sidecarBin 'ffmpeg.exe')).Length -or [long]$ffManifest.ffprobe_exe.bytes -ne (Get-Item -LiteralPath (Join-Path $sidecarBin 'ffprobe.exe')).Length) {
        throw 'FFmpeg sidecar manifest.json byte sizes do not match the actual binaries.'
    }
    $ffVersionFile = Get-Content -LiteralPath (Join-Path $sidecarCompliance 'config\ffmpeg-version.txt') -Raw -Encoding UTF8
    if ($ffVersionFile -notmatch ('ffmpeg version ' + [regex]::Escape($ffVersion))) {
        throw ('FFmpeg compliance config/ffmpeg-version.txt does not report ffmpeg version ' + $ffVersion)
    }
    $requiredFF = @(
        (Join-Path $sidecarCompliance 'README.md'),
        (Join-Path $sidecarCompliance 'licenses\LICENSE.md'),
        (Join-Path $sidecarCompliance 'licenses\COPYING.LGPLv2.1'),
        (Join-Path $sidecarCompliance 'config\configure.args.txt'),
        (Join-Path $sidecarCompliance 'config\config.h'),
        (Join-Path $sidecarCompliance 'config\ffmpeg-version.txt'),
        (Join-Path $sidecarCompliance ('source\ffmpeg-' + $ffVersion + '\configure')),
        (Join-Path $sidecarCompliance ('source\ffmpeg-' + $ffVersion + '.tar.xz')),
        (Join-Path $sidecarCompliance 'relink\relink-ffmpeg.sh'),
        (Join-Path $sidecarCompliance 'relink\ffmpeg-link-command.txt'),
        (Join-Path $sidecarCompliance 'relink\ffmpeg-strip-command.txt')
    )
    foreach ($requiredPath in $requiredFF) {
        Assert-File $requiredPath 'FFmpeg compliance material'
    }
    foreach ($libName in @('libavcodec.a', 'libavfilter.a', 'libavformat.a', 'libavutil.a', 'libswresample.a', 'libswscale.a')) {
        Assert-File (Join-Path $sidecarCompliance ('relink\libs\' + $libName)) 'FFmpeg relink static library'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $sidecarCompliance 'relink\include') -PathType Container)) {
        throw 'FFmpeg compliance relink\include directory is missing.'
    }
    if (-not (Get-ChildItem -LiteralPath (Join-Path $sidecarCompliance 'relink\include') -Recurse -Filter '*.h' -File | Select-Object -First 1)) {
        throw 'FFmpeg compliance relink\include has no headers.'
    }
    if (-not (Get-ChildItem -LiteralPath (Join-Path $sidecarCompliance ('source\ffmpeg-' + $ffVersion)) -Recurse -Filter '*.o' -File | Select-Object -First 1)) {
        throw ('FFmpeg compliance source\ffmpeg-' + $ffVersion + ' has no object files (.o).')
    }
    $checksumCount = 0
    foreach ($rawLine in (Get-Content -LiteralPath $sidecarSumsPath -Encoding ASCII)) {
        $line = ([string]$rawLine).TrimEnd()
        if ($line.Length -eq 0) { continue }
        $sumMatch = [regex]::Match($line, '^([0-9a-fA-F]{64})\s{2}(.+)$')
        if (-not $sumMatch.Success) {
            throw ('Malformed FFmpeg sidecar SHA256SUMS.txt line: ' + $line)
        }
        $expectedHash = $sumMatch.Groups[1].Value.ToLowerInvariant()
        $relPath = $sumMatch.Groups[2].Value.Trim()
        if ([IO.Path]::IsPathRooted($relPath) -or $relPath -match '(^|[\\/])\.\.([\\/]|$)') {
            throw ('Unsafe path in FFmpeg sidecar SHA256SUMS.txt: ' + $relPath)
        }
        $fullPath = Join-Path $sidecarRoot ($relPath.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            throw ('FFmpeg sidecar SHA256SUMS.txt references a missing file: ' + $relPath)
        }
        $actualHash = Get-LowerSha256 $fullPath
        if ($actualHash -ne $expectedHash) {
            throw ('FFmpeg sidecar checksum mismatch for ' + $relPath + ': expected ' + $expectedHash + ', got ' + $actualHash)
        }
        $checksumCount++
    }
    if ($checksumCount -lt 10) {
        throw ('FFmpeg sidecar SHA256SUMS.txt looks incomplete (' + $checksumCount + ' entries).')
    }
    Write-Step ('FFmpeg ' + $ffVersion + ' sidecar verified: pinned binaries, LGPL-only configure, ' + $checksumCount + ' SHA256SUMS entries, relink/source/config materials present.')

    # ------------------------------------------------------------------
    # 4. Release build (or reuse a prebuilt runner with -SkipBuild)
    # ------------------------------------------------------------------
    if (-not $SkipBuild) {
        $pcBuildScript = Join-Path $repo 'scripts\pc-build.ps1'
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $oldSidecarEnv = [Environment]::GetEnvironmentVariable('PM_FFMPEG_SIDECAR', 'Process')
        try {
            [Environment]::SetEnvironmentVariable('PM_FFMPEG_SIDECAR', $sidecarBin, 'Process')
            Write-Step ('Running Release build: scripts\pc-build.ps1 -Release -PmVersion ' + $Version + ' -PmBuild ' + $buildLabel)
            & $psExe -NoProfile -ExecutionPolicy Bypass -File $pcBuildScript -Release -PmVersion $Version -PmBuild $buildLabel
            $buildExit = $LASTEXITCODE
        } finally {
            [Environment]::SetEnvironmentVariable('PM_FFMPEG_SIDECAR', $oldSidecarEnv, 'Process')
        }
        if ($buildExit -ne 0) {
            throw ('Release build failed with exit code ' + $buildExit + '.')
        }
        Write-Step 'Release build succeeded.'
    } else {
        Write-Warning '-SkipBuild is set: packaging an existing runner directory. Use only after a reproducible Release build from the same source tree; never for a release from an unknown build.'
    }
    $runner = if ($RunnerDir) { Resolve-FromRepo $RunnerDir } else { Join-Path $repo 'apps\pc\build\windows\x64\runner\Release' }
    if (-not (Test-Path -LiteralPath $runner -PathType Container)) {
        throw ('Runner output directory not found: ' + $runner + '. Build first (do not pass -SkipBuild) or pass -RunnerDir.')
    }
    Assert-ReleaseRunner -Runner $runner -ReleaseVersion $Version -ReleaseBuild $Build -SidecarRoot $sidecarRoot
    Write-Step ('Runner output verified: ' + $runner)

    # ------------------------------------------------------------------
    # 5. Assemble and verify the staging tree
    # ------------------------------------------------------------------
    $workRootResolved = Resolve-FromRepo $WorkRoot
    if (-not (Test-Path -LiteralPath $workRootResolved -PathType Container)) {
        New-Item -ItemType Directory -Path $workRootResolved -Force | Out-Null
    }
    $script:WorkRootUsed = $workRootResolved
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $script:WorkDir = Join-Path $workRootResolved ('pm-' + $Version + '-b' + $buildLabel + '-' + $stamp + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $script:WorkDir -Force | Out-Null
    $staging = Join-Path $script:WorkDir 'staging'
    $setupOutDir = Join-Path $script:WorkDir 'setup-out'
    New-Item -ItemType Directory -Path $staging -Force | Out-Null
    New-Item -ItemType Directory -Path $setupOutDir -Force | Out-Null
    Write-Step ('Work directory: ' + $script:WorkDir)

    # Product files from the Release runner (no PDBs, import libs, or test caches).
    Invoke-Robocopy -Source $runner -Destination $staging -ExtraArgs @('/XF', '*.pdb', '*.lib', '*.exp', '*.ilk', '*.iobj', '*.ipdb')
    foreach ($cacheDir in @('.dart_tool', 'pm-test-tmp', '__pycache__')) {
        $hits = @(Get-ChildItem -LiteralPath $staging -Recurse -Directory -Filter $cacheDir -ErrorAction SilentlyContinue)
        foreach ($hit in $hits) {
            Remove-Item -LiteralPath $hit.FullName -Recurse -Force
        }
    }
    foreach ($pattern in @('*.pdb', '*.lib', '*.exp', '*.ilk', '*.iobj', '*.ipdb')) {
        $leftovers = @(Get-ChildItem -LiteralPath $staging -Recurse -File -Filter $pattern -ErrorAction SilentlyContinue)
        if ($leftovers.Count -gt 0) {
            throw ('Staging still contains excluded build artifacts (' + $pattern + '): ' + $leftovers[0].FullName)
        }
    }

    # Root legal/compliance documents and SBOM.
    Copy-Item -LiteralPath $licensePath -Destination (Join-Path $staging 'LICENSE') -Force
    Copy-Item -LiteralPath $readmePath -Destination (Join-Path $staging 'README.md') -Force
    Copy-Item -LiteralPath $noticesPath -Destination (Join-Path $staging 'THIRD_PARTY_NOTICES.md') -Force
    Copy-Item -LiteralPath $sbomPath -Destination (Join-Path $staging 'sbom.cdx.json') -Force
    $stagingLicenses = Join-Path $staging 'licenses'
    New-Item -ItemType Directory -Path $stagingLicenses -Force | Out-Null
    foreach ($legalName in $legalNames) {
        Copy-Item -LiteralPath (Join-Path $releaseDir ('legal\' + $legalName)) -Destination (Join-Path $stagingLicenses $legalName) -Force
    }
    Invoke-Robocopy -Source $licenseTextsDir -Destination (Join-Path $stagingLicenses 'third-party-texts')

    # Full FFmpeg sidecar compliance package (source, relink materials, config, licenses).
    # Kept self-contained so SHA256SUMS.txt / compliance/README.md relative paths remain valid.
    $stagingFfmpegLicense = Join-Path $stagingLicenses 'ffmpeg'
    Invoke-Robocopy -Source (Join-Path $sidecarRoot 'compliance') -Destination (Join-Path $stagingFfmpegLicense 'compliance')
    Invoke-Robocopy -Source $sidecarBin -Destination (Join-Path $stagingFfmpegLicense 'bin')
    Copy-Item -LiteralPath $sidecarManifestPath -Destination (Join-Path $stagingFfmpegLicense 'manifest.json') -Force
    Copy-Item -LiteralPath $sidecarSumsPath -Destination (Join-Path $stagingFfmpegLicense 'SHA256SUMS.txt') -Force

    $noteLines = @(
        ('personal-music ' + $Version + ' (build ' + $buildLabel + ') - Windows x64'),
        '============================================================',
        '',
        'INSTALLER STATUS: NOT CODE-SIGNED',
        'This installer is not digitally signed. Windows SmartScreen may show',
        '"Windows protected your PC" or an unknown-publisher warning. Before',
        'running it, verify the SHA-256 of the setup file against the',
        'SHA256SUMS.txt published next to the installer and on the GitHub',
        'Release. Do not bypass the warning for files from other sources.',
        '',
        'INSTALL LOCATION AND RIGHTS',
        'Default: %LOCALAPPDATA%\Programs\personal-music (per-user install).',
        'No administrator rights are requested. Start Menu shortcut is created;',
        'the desktop shortcut is an optional, unchecked task. No file',
        'associations are registered and no background service is installed.',
        '',
        'UPGRADE',
        'A newer installer with the same AppId installs over this directory and',
        'reuses the previous install path. Close the app before installing;',
        'Setup asks running instances to close. Obsolete files from an older',
        'version may remain; user data is kept.',
        '',
        'USER DATA IS NOT REMOVED BY THE INSTALLER OR UNINSTALLER',
        'The following are outside the installation directory and are kept:',
        '- %LOCALAPPDATA%\personal-music (library.sqlite, covers, preferences,',
        '  update-check state)',
        '- your music library folders, upload destination files, and tag',
        '  write-back backups/temporary files',
        'Uninstall removes the installed application files, shortcuts and',
        'uninstaller only. Back up your library and metadata before major',
        'changes.',
        '',
        'LICENSES AND FFMPEG (LGPL) MATERIALS',
        'See LICENSE (MIT), THIRD_PARTY_NOTICES.md, sbom.cdx.json and the',
        'licenses\ folder. Per-component license texts are installed under',
        'licenses\third-party-texts\ (see manifest.json there; verified against',
        'the release SBOM before packaging).',
        'FFmpeg 9.1 is shipped as separate ffmpeg.exe and',
        'ffprobe.exe executables under ffmpeg\; the LGPL-2.1-or-later source',
        'archive/build tree, relink static libraries/headers/scripts, configure',
        'and license texts are installed under licenses\ffmpeg\.',
        '',
        'UPDATES',
        'Update checks only query the fixed GitHub Releases API; this app never',
        'downloads or installs updates by itself. Download new installers from',
        'the fixed project Releases page and verify SHA256SUMS.txt.'
    )
    $noteText = ($noteLines -join [Environment]::NewLine) + [Environment]::NewLine
    [IO.File]::WriteAllText((Join-Path $stagingLicenses 'install-notes.txt'), $noteText, [Text.Encoding]::ASCII)

    $stagedRequired = @(
        'LICENSE', 'README.md', 'THIRD_PARTY_NOTICES.md', 'sbom.cdx.json',
        'licenses\install-notes.txt', 'licenses\learning.md', 'licenses\disclaimer.md',
        'licenses\privacy.md', 'licenses\licenses.md',
        'licenses\third-party-texts\manifest.json',
        ('licenses\third-party-texts\ffmpeg\ffmpeg@' + $ffVersion + '\COPYING.LGPLv2.1'),
        'ffmpeg\ffmpeg.exe', 'ffmpeg\ffprobe.exe', 'ffmpeg\manifest.json', 'ffmpeg\SHA256SUMS.txt',
        'licenses\ffmpeg\manifest.json', 'licenses\ffmpeg\SHA256SUMS.txt',
        'licenses\ffmpeg\bin\ffmpeg.exe', 'licenses\ffmpeg\bin\ffprobe.exe',
        'licenses\ffmpeg\compliance\README.md',
        'licenses\ffmpeg\compliance\licenses\LICENSE.md',
        'licenses\ffmpeg\compliance\config\configure.args.txt',
        'licenses\ffmpeg\compliance\relink\relink-ffmpeg.sh',
        ('licenses\ffmpeg\compliance\source\ffmpeg-' + $ffVersion + '\configure'),
        ('licenses\ffmpeg\compliance\source\ffmpeg-' + $ffVersion + '.tar.xz')
    )
    foreach ($rel in $stagedRequired) {
        Assert-File (Join-Path $staging $rel) ('staged ' + $rel)
    }
    $stagedCompliancePairs = @(
        @{ Staged = 'sbom.cdx.json'; Source = $sbomPath; Label = 'sbom.cdx.json' },
        @{ Staged = 'THIRD_PARTY_NOTICES.md'; Source = $noticesPath; Label = 'THIRD_PARTY_NOTICES.md' },
        @{ Staged = 'licenses\third-party-texts\manifest.json'; Source = (Join-Path $licenseTextsDir 'manifest.json'); Label = 'license-texts manifest.json' }
    )
    foreach ($pair in $stagedCompliancePairs) {
        $stagedPath = Join-Path $staging $pair.Staged
        $stagedHash = Get-LowerSha256 $stagedPath
        $sourceHash = Get-LowerSha256 $pair.Source
        if ($stagedHash -ne $sourceHash) {
            throw ('Staged ' + $pair.Label + ' does not match the release source file (staged ' + $stagedHash + ', source ' + $sourceHash + ').')
        }
        Write-Step ('Staged release-scope compliance copy verified: ' + $pair.Staged + ' sha256 ' + $stagedHash)
    }
    $stagedLicenseTextDir = Join-Path $stagingLicenses 'third-party-texts'
    $stagedLicenseTextFiles = @(Get-ChildItem -LiteralPath $stagedLicenseTextDir -Recurse -File -Force)
    if ($stagedLicenseTextFiles.Count -ne ($licenseTexts.Files + 1)) {
        throw ('Staged license-texts file count (' + $stagedLicenseTextFiles.Count + ') does not match manifest files + manifest (' + ($licenseTexts.Files + 1) + ').')
    }
    Write-Step ('Staged license-texts tree verified: ' + $licenseTexts.Files + ' component files + manifest.json')
    $stagingFiles = @(Get-ChildItem -LiteralPath $staging -Recurse -File -Force)
    $pdbFiles = @($stagingFiles | Where-Object { $_.Extension -ieq '.pdb' })
    if ($pdbFiles.Count -gt 0) {
        throw ('Staging contains .pdb files (must be excluded): ' + $pdbFiles[0].FullName)
    }
    $stagingBytes = ($stagingFiles | Measure-Object -Property Length -Sum).Sum
    Write-Step ('Staging verified: ' + $stagingFiles.Count + ' files, ' + [math]::Round(($stagingBytes / 1MB), 1) + ' MB -> ' + $staging)
    if ($SkipInstallerCompile) {
        Write-Step 'Skipping Inno Setup compile (-SkipInstallerCompile). Staged tree retained for inspection; no installer or SHA256SUMS was produced.'
        Write-Host ('  Staging: ' + $staging)
        $script:PackagingSucceeded = $true
        exit 0
    }

    # ------------------------------------------------------------------
    # 6. Compile the Inno Setup installer
    # ------------------------------------------------------------------
    $iscc = $isccResolved
    $ErrorActionPreference = 'Continue'
    $isccVersionText = & $iscc --version 2>&1
    $verExit = $LASTEXITCODE
    $ErrorActionPreference = $oldEap
    if ($verExit -ne 0) {
        throw ('Inno Setup ISCC.exe --version failed with exit code ' + $verExit + '.')
    }
    $isccVersion = ((@($isccVersionText) | ForEach-Object { [string]$_ }) -join ' ').Trim()
    Write-Step ('Inno Setup compiler version: ' + $isccVersion)

    $isccArgs = @(
        '--quiet',
        ('--define=AppVersion=' + $Version),
        ('--define=BuildNumber=' + $buildLabel),
        ('--define=VersionQuad=' + $versionQuad),
        ('--define=StagingDir=' + $staging),
        ('--define=OutputDir=' + $setupOutDir),
        ('--define=OutputBaseName=' + $outputBaseName),
        ('--define=Compression=' + $Compression)
    )
    if ($Sign) {
        $isccArgs += ('--define=SignToolName=' + $SignToolName)
        $isccArgs += ('--signtool=' + $SignToolName + '=' + $SignToolCommand)
    }
    $isccArgs += $issPath

    Write-Step ('Compiling installer with Inno Setup ' + $isccVersion + ' (compression ' + $Compression + ', signing=' + [string]$Sign + ')...')
    $ErrorActionPreference = 'Continue'
    $isccRaw = & $iscc @isccArgs 2>&1
    $isccExit = $LASTEXITCODE
    $ErrorActionPreference = $oldEap
    $isccOutput = ((@($isccRaw) | ForEach-Object { [string]$_ }) -join [Environment]::NewLine)
    $isccLog = Join-Path $script:WorkDir 'iscc.log'
    [IO.File]::WriteAllText($isccLog, $isccOutput, [Text.Encoding]::UTF8)
    if ($isccExit -ne 0) {
        $tailLines = @($isccOutput -split '\r?\n' | Select-Object -Last 30)
        throw ('Inno Setup compile failed with exit code ' + $isccExit + '. Last output:' + [Environment]::NewLine + ($tailLines -join [Environment]::NewLine))
    }
    $compiledSetup = Join-Path $setupOutDir ($outputBaseName + '.exe')
    if (-not (Test-Path -LiteralPath $compiledSetup -PathType Leaf)) {
        throw ('ISCC reported success but the setup file was not found: ' + $compiledSetup)
    }
    Assert-File $compiledSetup 'compiled installer'
    $setupInfo = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($compiledSetup)
    $installerQuad = '' + $setupInfo.FileMajorPart + '.' + $setupInfo.FileMinorPart + '.' + $setupInfo.FileBuildPart + '.' + $setupInfo.FilePrivatePart
    if ($installerQuad -ne $versionQuad) {
        throw ('Compiled installer version resource mismatch: ' + $installerQuad + ', expected ' + $versionQuad + '.')
    }
    $installerProductQuad = '' + $setupInfo.ProductMajorPart + '.' + $setupInfo.ProductMinorPart + '.' + $setupInfo.ProductBuildPart + '.' + $setupInfo.ProductPrivatePart
    if ($installerProductQuad -ne $versionQuad) {
        throw ('Compiled installer product version resource mismatch: ' + $installerProductQuad + ', expected ' + $versionQuad + '.')
    }
    $signatureStatus = 'NotSigned'
    $signatureSubject = ''
    if ($Sign) {
        $sig = Get-AuthenticodeSignature -LiteralPath $compiledSetup
        if ($sig.Status -ne 'Valid') {
            throw ('-Sign was requested but the compiled installer signature is ' + $sig.Status + ': ' + $sig.StatusMessage)
        }
        $signatureStatus = [string]$sig.Status
        if ($sig.SignerCertificate) { $signatureSubject = [string]$sig.SignerCertificate.Subject }
    }

    $setupHash = Get-LowerSha256 $compiledSetup
    $setupSize = (Get-Item -LiteralPath $compiledSetup).Length
    Write-Step ('Installer compiled: ' + $compiledSetup + ' (' + $setupSize + ' bytes, SHA-256 ' + $setupHash + ')')

    # ------------------------------------------------------------------
    # 7. Publish to OutputDir with SHA256SUMS.txt
    # ------------------------------------------------------------------
    if (-not (Test-Path -LiteralPath $outputDir -PathType Container)) {
        New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
    }
    if ((Test-Path -LiteralPath $targetSetup) -and -not $Force) {
        throw ('Output already exists: ' + $targetSetup + '. Refusing to overwrite without -Force.')
    }
    if (Test-Path -LiteralPath $sumsPath -PathType Leaf) {
        Write-Warning ('Overwriting existing ' + $sumsPath + '. This script writes only the Windows installer entry; generate/merge the final dual-platform Release SHA256SUMS.txt at release time.')
    }
    $published = $false
    try {
        Copy-Item -LiteralPath $compiledSetup -Destination $targetSetup -Force
        $published = $true
        if ((Get-LowerSha256 $targetSetup) -ne $setupHash) {
            throw 'Published installer hash does not match the compiled installer.'
        }
        $sumText = $setupHash + '  ' + $assetName + [char]10
        [IO.File]::WriteAllText($sumsPath, $sumText, [Text.Encoding]::ASCII)
    } catch {
        if ($published -and (Test-Path -LiteralPath $targetSetup -PathType Leaf)) {
            Remove-Item -LiteralPath $targetSetup -Force -ErrorAction SilentlyContinue
        }
        throw
    }

    Write-Host ''
    Write-Step 'DONE'
    Write-Host ('  Installer : ' + $targetSetup)
    Write-Host ('  Size      : ' + $setupSize + ' bytes')
    Write-Host ('  SHA-256   : ' + $setupHash)
    Write-Host ('  Checksums : ' + $sumsPath)
    Write-Host ('  Version   : ' + $Version + ' build ' + $buildLabel + ' (file/product version ' + $versionQuad + ')')
    if ($Sign) {
        Write-Host ('  Signature : Valid (' + $signatureSubject + ')')
    } else {
        Write-Host '  Signature : NONE (unsigned; Windows SmartScreen will warn; disclose in download notes)'
    }
    if ($KeepWorkDir) {
        Write-Host ('  Work dir  : ' + $script:WorkDir + ' (kept)')
    } else {
        Write-Host '  Work dir  : removed on exit (pass -KeepWorkDir to keep staging and logs)'
    }
    Write-Warning ('SHA256SUMS.txt lists only ' + $assetName + '. A stable dual-platform Release must publish SHA256SUMS.txt covering the Windows installer and the Android APK (and any other published assets).')
    Write-Warning 'Before publishing: ensure the unsigned disclosure and SHA-256 verification instructions are in the download notes/README (S5-03 C-05), and confirm all S5-02/S5-03 release gates.'
    $script:PackagingSucceeded = $true
    exit 0
}
catch {
    Write-Host ''
    Write-Host ('[package-windows] ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    if ($_.ScriptStackTrace) {
        Write-Host ('[package-windows] ' + $_.ScriptStackTrace)
    }
    exit 1
}
finally {
    if ($script:WorkDir -and (Test-Path -LiteralPath $script:WorkDir)) {
        $keep = $KeepWorkDir -or ($SkipInstallerCompile -and $script:PackagingSucceeded)
        if ($keep) {
            Write-Host ('[package-windows] Work directory kept: ' + $script:WorkDir)
        } else {
            $resolvedWork = [IO.Path]::GetFullPath($script:WorkDir)
            $resolvedRoot = [IO.Path]::GetFullPath($script:WorkRootUsed)
            $rootWithSep = $resolvedRoot.TrimEnd('\') + '\'
            if ($resolvedWork.StartsWith($rootWithSep, [StringComparison]::OrdinalIgnoreCase)) {
                try {
                    Remove-Item -LiteralPath $resolvedWork -Recurse -Force
                    Write-Host ('[package-windows] Work directory cleaned: ' + $resolvedWork)
                } catch {
                    Write-Warning ('Could not remove work directory ' + $resolvedWork + ': ' + $_.Exception.Message)
                }
            } else {
                Write-Warning ('Refusing to remove a work directory outside ' + $resolvedRoot + ': ' + $resolvedWork)
            }
        }
    }
}
