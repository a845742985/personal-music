#Requires -Version 5.1
# Non-admin launcher: shows the Windows UAC prompt, then runs install-pc-toolchain.ps1 elevated.
# ASCII-only on purpose for Windows PowerShell 5.1.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$install = Join-Path $PSScriptRoot 'install-pc-toolchain.ps1'
if (-not (Test-Path -LiteralPath $install)) { throw ('Installer script not found: ' + $install) }
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    & $install
    exit $LASTEXITCODE
}
Write-Output 'Requesting UAC elevation. Click Yes in the Windows prompt to install Visual Studio Build Tools.'
$argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $install + '"'
try {
    $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine -PassThru -Wait
    Write-Output ('Elevated installer process exited with code ' + $p.ExitCode)
    exit $p.ExitCode
} catch {
    Write-Output ('UAC elevation was cancelled or failed: ' + $_.Exception.Message)
    exit 1223
}
