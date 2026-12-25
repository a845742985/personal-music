#Requires -Version 5.1
#Requires -RunAsAdministrator
# Install Visual Studio 2022 Build Tools (Desktop development with C++) to D: for Flutter Windows.
# ASCII-only on purpose: Windows PowerShell 5.1 mis-decodes UTF-8 without BOM when comments contain Chinese.
[CmdletBinding()]
param(
    [string]$VsInstallPath = 'D:\toolchains\vs2022-buildtools',
    [string]$Bootstrapper = 'D:\toolchains\downloads\vs_BuildTools.exe',
    [string]$LogPath = 'D:\toolchains\cache\logs\vs-buildtools-install.log',
    [string]$BootstrapperUrl = 'https://download.microsoft.com/download/8a6bab7a-9b95-4f2e-a959-007365cb3d37/4d08b177-c0d6-4be8-bb36-12e202b63a4b/vs_BuildTools.exe',
    [string]$ExpectedSha256 = 'DE480153078779146CADDA957CF99C535A54FAF6EC23BD7BD8B419DE8C55B929'
)
$ErrorActionPreference = 'Stop'
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This installer must run from an elevated (administrator) PowerShell.'
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $LogPath), (Split-Path -Parent $Bootstrapper), $VsInstallPath | Out-Null
function Write-Step([string]$Message) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    Write-Output $Message
}
Write-Step 'PC toolchain install requested. VS Build Tools 2022 -> VCTools workload + recommended components.'
if (-not (Test-Path -LiteralPath $Bootstrapper)) {
    Write-Step ('Downloading bootstrapper from ' + $BootstrapperUrl)
    Invoke-WebRequest -Uri $BootstrapperUrl -OutFile $Bootstrapper -UseBasicParsing
}
$actual = (Get-FileHash -LiteralPath $Bootstrapper -Algorithm SHA256).Hash
if ($actual -ne $ExpectedSha256) { throw ('Bootstrapper SHA-256 mismatch: ' + $actual) }
Write-Step ('Bootstrapper SHA-256 verified: ' + $actual)
$vsArgs = @(
    '--quiet', '--wait', '--norestart',
    '--installPath', $VsInstallPath,
    '--add', 'Microsoft.VisualStudio.Workload.VCTools',
    '--add', 'Microsoft.VisualStudio.Component.VC.CMake.Project',
    '--includeRecommended'
)
Write-Step ('Running installer: ' + $Bootstrapper + ' ' + ($vsArgs -join ' '))
$p = Start-Process -FilePath $Bootstrapper -ArgumentList $vsArgs -Wait -PassThru
Write-Step ('VS Build Tools installer exit code: ' + $p.ExitCode)
$vswhere = @(
    'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe',
    (Join-Path $VsInstallPath 'Installer\vswhere.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($vswhere) {
    $install = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>&1
    Write-Step ('vswhere=' + $vswhere)
    Write-Step ('VCTools install path: ' + ($install -join ' '))
} else {
    Write-Step 'WARNING: vswhere.exe was not found after installation.'
}
if ($p.ExitCode -eq 3010) {
    Write-Step 'DONE_WITH_REBOOT_REQUIRED: Windows requested a reboot (exit 3010); try flutter doctor first.'
    exit 0
}
if ($p.ExitCode -ne 0) {
    Write-Step ('FAILED: installer exit code ' + $p.ExitCode)
    exit $p.ExitCode
}
Write-Step 'DONE: Visual Studio Build Tools installed. Run flutter doctor -v next.'
exit 0
