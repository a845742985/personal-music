#requires -Version 5.1
<#
.SYNOPSIS
  PC12 real OS process-kill recovery drill orchestrator.
.DESCRIPTION
  Loads scripts/env.ps1, runs each scenario in P:\apps\pc as separate child
  (self-killed at a checkpoint hook) and recover processes, verifies markers,
  exit codes, hashes and recover result JSON, writes reviewable logs/JSON to
  -LogDir and exits 0 only when every scenario passes. The child test file is
  skipped unless PM_KILL_DRILL=1; this script sets it only for its children.
.NOTES
  Work roots default to P:\apps\pc\build\pm-test-tmp\kill-drill-<stamp> and
  are removed on success unless -KeepWorkRoot is given. Logs and evidence
  JSON stay in -LogDir. ASCII-only on purpose for Windows PowerShell 5.1.
#>
[CmdletBinding()]
param(
    [string]$WorkRoot = '',
    [string]$LogDir = 'D:\toolchains\cache\logs',
    [string[]]$Scenarios = @('wb-a', 'wb-b', 'upload-final', 'upload-chunk', 'baseline', 'lock'),
    [int]$TimeoutSeconds = 300,
    [switch]$KeepWorkRoot
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $repoRoot 'scripts\env.ps1')

if (Test-Path -LiteralPath 'P:\apps\pc') {
    $appsPc = 'P:\apps\pc'
} else {
    $appsPc = Join-Path $repoRoot 'apps\pc'
}
$testRel = 'integration_test\kill_recovery_drill_test.dart'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$envNames = @('PM_KILL_DRILL', 'PM_KILL_DRILL_SCENARIO', 'PM_KILL_DRILL_PHASE', 'PM_KILL_DRILL_ROOT')
$savedEnv = @{}
foreach ($name in $envNames) { $savedEnv[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }

if ([string]::IsNullOrWhiteSpace($WorkRoot)) {
    $WorkRoot = Join-Path $appsPc "build\pm-test-tmp\kill-drill-$stamp"
}
$WorkRoot = [IO.Path]::GetFullPath($WorkRoot)

# Log directory: prefer D:\toolchains\cache\logs; fall back to the build temp
# area when it is not writable, and record which path was used.
$logDirSource = 'argument'
try {
    if (-not (Test-Path -LiteralPath $LogDir)) {
        New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
    }
    $probe = Join-Path $LogDir "pc12-kill-write-probe-$PID.tmp"
    Set-Content -LiteralPath $probe -Value 'ok'
    Remove-Item -LiteralPath $probe -Force
} catch {
    $logDirSource = 'fallback (configured LogDir was not writable)'
    $LogDir = Join-Path $appsPc "build\pm-test-tmp\kill-drill-logs-$stamp"
    New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
}
$mainLog = Join-Path $LogDir "pc12-kill-$stamp.log"
$summaryPath = Join-Path $LogDir "pc12-kill-$stamp-summary.json"

function Write-MainLog {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss.fff'), $Message
    Add-Content -LiteralPath $mainLog -Value $line -Encoding UTF8
    Write-Output $line
}

function Assert-UnderDir {
    param([string]$Path, [string]$Parent)
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
    $parentFull = [IO.Path]::GetFullPath($Parent).TrimEnd('\', '/')
    # Require a directory-separator boundary so 'C:\work2' is not treated as
    # being under 'C:\work'. The path may equal the parent itself.
    $prefix = $parentFull + [IO.Path]::DirectorySeparatorChar
    if ($full -ne $parentFull -and -not $full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to touch path outside ${parentFull}: $full"
    }
}

function Read-JsonFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    return ($raw | ConvertFrom-Json)
}

function Get-Sha256Lower {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Invoke-DrillTest {
    param(
        [string]$Name,
        [string]$Scenario,
        [string]$Phase,
        [string]$Root,
        [string]$LogPath,
        [int]$TimeoutMs = ($TimeoutSeconds * 1000)
    )
    $env:PM_KILL_DRILL = '1'
    $env:PM_KILL_DRILL_SCENARIO = $Scenario
    $env:PM_KILL_DRILL_PHASE = $Phase
    $env:PM_KILL_DRILL_ROOT = $Root
    try {
        if (Test-Path -LiteralPath $LogPath) { Remove-Item -LiteralPath $LogPath -Force }
        $cmdLine = '/d /s /c "flutter test ' + $testRel + ' -d windows --no-pub > "' + $LogPath + '" 2>&1"'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $p = Start-Process -FilePath 'cmd.exe' -ArgumentList $cmdLine -WorkingDirectory $appsPc -PassThru -WindowStyle Hidden
        $timedOut = -not $p.WaitForExit($TimeoutMs)
        if ($timedOut) {
            try { & taskkill.exe /PID $p.Id /T /F | Out-Null } catch { }
            try { $p.WaitForExit(10000) | Out-Null } catch { }
        }
        $sw.Stop()
        $code = if ($timedOut) { 124 } else { $p.ExitCode }
        Write-MainLog ("$Name exit=$code elapsed_ms=$($sw.ElapsedMilliseconds) timedOut=$timedOut log=$LogPath")
        return [pscustomobject]@{ ExitCode = $code; TimedOut = $timedOut; ElapsedMs = $sw.ElapsedMilliseconds; LogPath = $LogPath }
    } finally {
        foreach ($name in $envNames) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
    }
}

function Copy-Evidence {
    param([string]$ScenarioDir, [string]$Scenario, [string]$Kind)
    $stateDir = Join-Path $ScenarioDir 'state'
    foreach ($file in @('ready.json', 'seed.json', 'result.json', 'done.json', 'still-alive.json')) {
        $source = Join-Path $stateDir $file
        if (Test-Path -LiteralPath $source) {
            $leaf = [IO.Path]::GetFileNameWithoutExtension($file)
            $dest = Join-Path $LogDir "pc12-kill-$stamp-$Scenario-$Kind-$leaf.json"
            Copy-Item -LiteralPath $source -Destination $dest -Force
        }
    }
}

function Invoke-KillScenario {
    param([string]$Scenario)
    Assert-UnderDir (Join-Path $WorkRoot $Scenario) $WorkRoot
    $scenarioDir = Join-Path $WorkRoot $Scenario
    if (Test-Path -LiteralPath $scenarioDir) { Remove-Item -LiteralPath $scenarioDir -Recurse -Force }
    $stateDir = Join-Path $scenarioDir 'state'
    $result = [ordered]@{
        scenario = $Scenario
        ok = $false
        childExitCode = $null
        recoverExitCode = $null
        failures = @()
        checks = [ordered]@{}
        proof = [ordered]@{}
        workRoot = $scenarioDir
        environment = [ordered]@{}
    }
    $failures = New-Object System.Collections.ArrayList
    $envInfo = [ordered]@{
        host = $env:COMPUTERNAME
        user = $env:USERNAME
        flutterInPath = $env:FLUTTER_ROOT
        appsPc = $appsPc
        workRoot = $scenarioDir
        logDir = $LogDir
        logDirSource = $logDirSource
        startedAtLocal = (Get-Date).ToString('o')
    }
    $result.environment = $envInfo

    $childLog = Join-Path $LogDir "pc12-kill-$stamp-$Scenario-child.log"
    $child = Invoke-DrillTest -Name "$Scenario/child" -Scenario $Scenario -Phase 'child' -Root $scenarioDir -LogPath $childLog
    $result.childExitCode = $child.ExitCode
    if ($child.TimedOut) { [void]$failures.Add('child process timed out (no real self-kill)') }
    if ($child.ExitCode -eq 0) { [void]$failures.Add('child exited 0; expected an OS-terminated process') }
    if ($child.ExitCode -eq 124) { [void]$failures.Add('child exit code 124 (watchdog kill)') }

    $readyPath = Join-Path $stateDir 'ready.json'
    $donePath = Join-Path $stateDir 'done.json'
    $alivePath = Join-Path $stateDir 'still-alive.json'
    $childResultPath = Join-Path $stateDir 'result.json'
    $ready = Read-JsonFile $readyPath
    $seed = Read-JsonFile (Join-Path $stateDir 'seed.json')
    if ($null -eq $ready) { [void]$failures.Add('ready.json missing: checkpoint hook did not run') }
    if ($null -eq $seed) { [void]$failures.Add('seed.json missing') }
    if (Test-Path -LiteralPath $donePath) { [void]$failures.Add('done.json exists: child completed without being killed') }
    if (Test-Path -LiteralPath $alivePath) { [void]$failures.Add('still-alive.json exists: self-kill did not terminate the process') }
    if (Test-Path -LiteralPath $childResultPath) { [void]$failures.Add('child result.json exists: child phase returned instead of dying at the hook') }

    if ($null -eq $ready) {
        Copy-Evidence -ScenarioDir $scenarioDir -Scenario $Scenario -Kind 'child'
        $result.failures = @($failures)
        $result.ok = $false
        return $result
    }

    if ($ready.killAttempted -ne $true) { [void]$failures.Add('ready.json killAttempted is not true') }
    if ($ready.scenario -ne $Scenario) { [void]$failures.Add('ready.json scenario mismatch') }
    if ($ready.pid -eq $PID) { [void]$failures.Add('ready.json pid is the orchestrator pid') }

    # Script-side verification of the post-kill on-disk state.
    if ($Scenario -eq 'wb-a' -or $Scenario -eq 'wb-b') {
        $expectedCheckpoint = if ($Scenario -eq 'wb-a') { 'beforeCommit' } else { 'afterCommit' }
        if ($ready.checkpoint -ne $expectedCheckpoint) { [void]$failures.Add("checkpoint $($ready.checkpoint) != $expectedCheckpoint") }
        $targetSha = Get-Sha256Lower $ready.targetPath
        if ($targetSha -ne $ready.writtenSha256) { [void]$failures.Add('post-kill target file sha256 differs from ready.writtenSha256') }
        $backupSha = Get-Sha256Lower $ready.backupPath
        if ($backupSha -ne $seed.originalFileSha256) { [void]$failures.Add('post-kill backup sha256 differs from original fixture sha256') }
        if (Test-Path -LiteralPath $ready.tempPath) { [void]$failures.Add('post-kill temp file still exists') }
        $result.proof = [ordered]@{
            checkpoint = $ready.checkpoint
            jobId = $ready.jobId
            pid = $ready.pid
            writtenSha256 = $ready.writtenSha256
            postKillTargetSha256 = $targetSha
            originalSha256 = $seed.originalFileSha256
            postKillBackupSha256 = $backupSha
            postKillBackupExists = $true
            postKillTempExists = $false
            killApi = $ready.killApi
        }
    } elseif ($Scenario -eq 'upload-final') {
        if ($ready.checkpoint -ne 'beforeIngest') { [void]$failures.Add('checkpoint is not beforeIngest') }
        $targetSha = Get-Sha256Lower $ready.targetPath
        if ($targetSha -ne $seed.upload.sha256) { [void]$failures.Add('post-kill final upload file sha256 differs from declared sha256') }
        $partFile = Join-Path (Split-Path -Parent $ready.targetPath) (".personal-music-incoming\" + $ready.taskId + '.part')
        if (Test-Path -LiteralPath $partFile) { [void]$failures.Add('post-kill .part file still exists after rename') }
        $result.proof = [ordered]@{
            checkpoint = $ready.checkpoint
            taskId = $ready.taskId
            pid = $ready.pid
            targetRelPath = $ready.targetRelPath
            postKillTargetSha256 = $targetSha
            declaredSha256 = $seed.upload.sha256
            partFileExists = $false
            killApi = $ready.killApi
        }
    } elseif ($Scenario -eq 'upload-chunk') {
        if ($ready.checkpoint -ne 'beforeChunkOffsetUpdate') { [void]$failures.Add('checkpoint is not beforeChunkOffsetUpdate') }
        $partPath = $ready.partPath
        $partSha = Get-Sha256Lower $partPath
        $partLen = if (Test-Path -LiteralPath $partPath) { (Get-Item -LiteralPath $partPath).Length } else { -1 }
        if ($partLen -ne $seed.upload.chunkLength) { [void]$failures.Add('post-kill .part length differs from chunk length') }
        if ($partSha -ne $seed.upload.chunkSha256) { [void]$failures.Add('post-kill .part sha256 differs from chunk sha256') }
        $result.proof = [ordered]@{
            checkpoint = $ready.checkpoint
            taskId = $ready.taskId
            pid = $ready.pid
            chunkLength = $seed.upload.chunkLength
            postKillPartSize = $partLen
            postKillPartSha256 = $partSha
            chunkSha256 = $seed.upload.chunkSha256
            offsetInHookSnapshot = $ready.offsetBytesInTask
            killApi = $ready.killApi
        }
    }

    # Recovery in a fresh process.
    $recoverLog = Join-Path $LogDir "pc12-kill-$stamp-$Scenario-recover.log"
    $recover = Invoke-DrillTest -Name "$Scenario/recover" -Scenario $Scenario -Phase 'recover' -Root $scenarioDir -LogPath $recoverLog
    $result.recoverExitCode = $recover.ExitCode
    if ($recover.TimedOut) { [void]$failures.Add('recover process timed out') }
    if ($recover.ExitCode -ne 0) { [void]$failures.Add("recover process exited $($recover.ExitCode)") }
    $res = Read-JsonFile (Join-Path $stateDir 'result.json')
    if ($null -eq $res) {
        [void]$failures.Add('recover result.json missing')
    } else {
        $result.checks = [ordered]@{ total = $res.checks.total; passed = $res.checks.passed; failed = $res.checks.failed; entries = $res.checks.entries }
        if ($res.ok -ne $true) { [void]$failures.Add('recover result.json ok=false') }
        foreach ($f in @($res.failures)) { if ($f) { [void]$failures.Add("check failed: $f") } }
        if ($null -ne $res.evidence.preRecovery) { $result.proof.preRecovery = $res.evidence.preRecovery }
        if ($null -ne $res.evidence.firstRecovery) { $result.proof.firstRecovery = $res.evidence.firstRecovery }
        if ($null -ne $res.evidence.secondRecover) { $result.proof.secondRecover = $res.evidence.secondRecover }
        if ($null -ne $res.evidence.replay) { $result.proof.replay = $res.evidence.replay }
        if ($null -ne $res.evidence.v3Apply) { $result.proof.v3Apply = $res.evidence.v3Apply }
        if ($null -ne $res.evidence.resumeCompletion) { $result.proof.resumeCompletion = $res.evidence.resumeCompletion }
        $preJobs = @($res.evidence.preRecovery.db.tag_write_jobs)
        $preTasks = @($res.evidence.preRecovery.db.upload_tasks)
        if ($preJobs.Count -gt 0) {
            $preJob = $preJobs[0]
            $preTrack = @($res.evidence.preRecovery.db.tracks | Where-Object { $_.id -eq $preJob.track_id })[0]
            $postJob = @($res.evidence.firstRecovery.db.tag_write_jobs)[0]
            $postTrack = @($res.evidence.firstRecovery.db.tracks | Where-Object { $_.id -eq $preJob.track_id })[0]
            $secondTrack = @($res.evidence.secondRecover.db.tracks | Where-Object { $_.id -eq $preJob.track_id })[0]
            $result.proof.summary = [ordered]@{
                checkpoint = $ready.checkpoint
                preJobState = $preJob.state
                preTrackVersion = $preTrack.metadata_version
                preTrackTitle = $preTrack.title
                preTrackContentSha256 = $preTrack.content_sha256
                postJobState = $postJob.state
                postJobRecovered = $postJob.recovered
                postTrackVersion = $postTrack.metadata_version
                postTrackTitle = $postTrack.title
                secondRecoverTrackVersion = $secondTrack.metadata_version
                replayReplayed = $res.evidence.replay.replayed
                replayVersion = $res.evidence.replay.version
                v3Version = $res.evidence.v3Apply.version
            }
        } elseif ($preTasks.Count -gt 0) {
            $completionDb = if ($null -ne $res.evidence.resumeCompletion) { $res.evidence.resumeCompletion.db } else { $res.evidence.firstRecovery.db }
            $postTask = @($completionDb.upload_tasks)[0]
            $postTrack = @($completionDb.tracks)[0]
            $result.proof.summary = [ordered]@{
                checkpoint = $ready.checkpoint
                preTaskState = $preTasks[0].state
                preTaskOffsetBytes = $preTasks[0].offset_bytes
                postTaskState = $postTask.state
                postTaskRecovered = $postTask.recovered
                postResultTrackId = $postTask.result_track_id
                postTrackVersion = $postTrack.metadata_version
                postTrackContentSha256 = $postTrack.content_sha256
                postTrackRelativePath = $postTrack.relative_path
            }
        }
    }
    Copy-Evidence -ScenarioDir $scenarioDir -Scenario $Scenario -Kind 'kill'
    $result.failures = @($failures)
    $result.ok = ($failures.Count -eq 0)
    return $result
}

function Invoke-SingleProcessScenario {
    param([string]$Scenario, [string]$Phase = 'run', [string]$Kind = 'run')
    Assert-UnderDir (Join-Path $WorkRoot $Scenario) $WorkRoot
    $scenarioDir = Join-Path $WorkRoot $Scenario
    if (Test-Path -LiteralPath $scenarioDir) { Remove-Item -LiteralPath $scenarioDir -Recurse -Force }
    $stateDir = Join-Path $scenarioDir 'state'
    $result = [ordered]@{
        scenario = $Scenario
        ok = $false
        exitCode = $null
        failures = @()
        checks = [ordered]@{}
        proof = [ordered]@{}
        workRoot = $scenarioDir
    }
    $failures = New-Object System.Collections.ArrayList
    $log = Join-Path $LogDir "pc12-kill-$stamp-$Scenario-$Phase.log"
    $run = Invoke-DrillTest -Name "$Scenario/$Phase" -Scenario $Scenario -Phase $Phase -Root $scenarioDir -LogPath $log
    $result.exitCode = $run.ExitCode
    if ($run.TimedOut) { [void]$failures.Add('process timed out') }
    if ($run.ExitCode -ne 0) { [void]$failures.Add("process exited $($run.ExitCode)") }
    $res = Read-JsonFile (Join-Path $stateDir 'result.json')
    if ($null -eq $res) {
        [void]$failures.Add('result.json missing')
    } else {
        $result.checks = [ordered]@{ total = $res.checks.total; passed = $res.checks.passed; failed = $res.checks.failed; entries = $res.checks.entries }
        if ($res.ok -ne $true) { [void]$failures.Add('result.json ok=false') }
        foreach ($f in @($res.failures)) { if ($f) { [void]$failures.Add("check failed: $f") } }
        if ($Scenario -eq 'baseline') {
            $wb = $res.evidence.baselineWb
            $up = $res.evidence.baselineUpload
            $wbTrack = @($wb.recover2Db.tracks | Where-Object { $_.relative_path -eq 'wb_mp3.mp3' })[0]
            $wbJob = @($wb.recover2Db.tag_write_jobs)[0]
            $upTask = @($up.recover2Db.upload_tasks)[0]
            $upTrack = @($up.recover2Db.tracks | Where-Object { $_.relative_path -eq $up.targetRelPath })[0]
            $result.proof = [ordered]@{
                wbVersionAfterTwoRecovers = $wbTrack.metadata_version
                wbTitleAfterTwoRecovers = $wbTrack.title
                wbJobState = $wbJob.state
                wbJobCount = @($wb.recover2Db.tag_write_jobs).Count
                wbRecover2Files = @($wb.libraryFiles.PSObject.Properties).Count
                uploadTaskState = $upTask.state
                uploadTrackVersion = $upTrack.metadata_version
                uploadTrackContentSha256 = $upTrack.content_sha256
                uploadTargetRelPath = $up.targetRelPath
                uploadTargetSha256 = $upTask.sha256
                uploadTrackCount = @($up.recover2Db.tracks).Count
            }
        } elseif ($Scenario -eq 'lock') {
            $result.proof = [ordered]@{
                exclusiveLockErrorCode = $res.evidence.exclusiveLock.errorCode
                exclusiveLockErrorMessage = $res.evidence.exclusiveLock.errorMessage
                readOnlyErrorCode = $res.evidence.readOnlyAttribute.errorCode
                readOnlyErrorMessage = $res.evidence.readOnlyAttribute.errorMessage
                postReleaseTargetTrackVersion = @($res.evidence.afterRelease.postDb.tracks | Where-Object { $_.relative_path -eq 'wb_mp3.mp3' })[0].metadata_version
                postReleaseTargetTrackTitle = @($res.evidence.afterRelease.postDb.tracks | Where-Object { $_.relative_path -eq 'wb_mp3.mp3' })[0].title
                postReleaseTargetTrackContentSha256 = @($res.evidence.afterRelease.postDb.tracks | Where-Object { $_.relative_path -eq 'wb_mp3.mp3' })[0].content_sha256
                postReleaseCompletedJobs = @($res.evidence.afterRelease.postDb.tag_write_jobs | Where-Object { $_.state -eq 'completed' }).Count
                postReleaseFailedJobs = @($res.evidence.afterRelease.postDb.tag_write_jobs | Where-Object { $_.state -eq 'failed' }).Count
                postReleaseJobStates = @($res.evidence.afterRelease.postDb.tag_write_jobs | ForEach-Object { $_.state })
            }
        }
    }
    Copy-Evidence -ScenarioDir $scenarioDir -Scenario $Scenario -Kind $Kind
    $result.failures = @($failures)
    $result.ok = ($failures.Count -eq 0)
    return $result
}

$summary = [ordered]@{
    tool = 'pc-kill-recovery-drill'
    stamp = $stamp
    startedAtLocal = (Get-Date).ToString('o')
    appsPc = $appsPc
    workRoot = $WorkRoot
    logDir = $LogDir
    logDirSource = $logDirSource
    flutterVersion = (& flutter --version 2>$null | Select-Object -First 1)
    scenarios = @()
    cleanup = [ordered]@{}
    ok = $false
}
Write-MainLog "PC12 kill-recovery drill stamp=$stamp appsPc=$appsPc workRoot=$WorkRoot logDir=$LogDir ($logDirSource)"

$allOk = $true
try {
    foreach ($scenario in $Scenarios) {
        $scenario = $scenario.Trim()
        if ($scenario -eq '') { continue }
        Write-MainLog "=== scenario $scenario ==="
        switch ($scenario) {
            'wb-a' { $r = Invoke-KillScenario -Scenario 'wb-a' }
            'wb-b' { $r = Invoke-KillScenario -Scenario 'wb-b' }
            'upload-final' { $r = Invoke-KillScenario -Scenario 'upload-final' }
            'upload-chunk' { $r = Invoke-KillScenario -Scenario 'upload-chunk' }
            'baseline' { $r = Invoke-SingleProcessScenario -Scenario 'baseline' -Phase 'run' -Kind 'run' }
            'lock' { $r = Invoke-SingleProcessScenario -Scenario 'lock' -Phase 'run' -Kind 'run' }
            default { throw "Unknown scenario: $scenario" }
        }
        if ($r.scenario -ne 'baseline' -and $r.scenario -ne 'lock') {
            $proofSummary = $r.proof.summary
            if ($null -ne $proofSummary) {
                Write-MainLog ("$scenario proof: checkpoint=$($proofSummary.checkpoint) preJobState=$($proofSummary.preJobState) preTaskState=$($proofSummary.preTaskState) preTrackVersion=$($proofSummary.preTrackVersion) preTaskOffsetBytes=$($proofSummary.preTaskOffsetBytes) postJobState=$($proofSummary.postJobState) postTaskState=$($proofSummary.postTaskState) postTrackVersion=$($proofSummary.postTrackVersion) postTaskRecovered=$($proofSummary.postTaskRecovered) postResultTrackId=$($proofSummary.postResultTrackId) secondRecoverTrackVersion=$($proofSummary.secondRecoverTrackVersion) replayReplayed=$($proofSummary.replayReplayed) v3Version=$($proofSummary.v3Version)")
            }
        } else {
            Write-MainLog ("$scenario proof: " + (($r.proof.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' '))
        }
        Write-MainLog ("$scenario result: ok=$($r.ok) checks=$($r.checks.passed)/$($r.checks.total) failures=$(@($r.failures) -join '; ')")
        $summary.scenarios += $r
        if (-not $r.ok) { $allOk = $false }
    }
} finally {
    foreach ($name in $envNames) {
        if ($null -eq $savedEnv[$name]) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
        else { Set-Item "Env:$name" -Value $savedEnv[$name] }
    }
}

$summary.ok = $allOk
$summary.finishedAtLocal = (Get-Date).ToString('o')
if ($allOk -and -not $KeepWorkRoot) {
    try {
        Assert-UnderDir $WorkRoot (Join-Path $appsPc 'build\pm-test-tmp')
        if (Test-Path -LiteralPath $WorkRoot) { Remove-Item -LiteralPath $WorkRoot -Recurse -Force }
        $summary.cleanup = [ordered]@{ removed = $true; workRoot = $WorkRoot }
        Write-MainLog "work root removed: $WorkRoot"
    } catch {
        $summary.cleanup = [ordered]@{ removed = $false; workRoot = $WorkRoot; error = "$($_.Exception.Message)" }
        Write-MainLog "work root cleanup failed: $($_.Exception.Message)"
    }
} else {
    $summary.cleanup = [ordered]@{ removed = $false; workRoot = $WorkRoot; reason = if ($allOk) { 'KeepWorkRoot' } else { 'scenario failure; kept for diagnosis' } }
}
$summary | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath $summaryPath -Encoding UTF8
Write-MainLog "summary: $summaryPath"
Write-MainLog "result: $(if ($allOk) { 'PASS' } else { 'FAIL' })"
if ($allOk) { exit 0 } else { exit 1 }
