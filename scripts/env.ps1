# Local PC-first dev environment for this machine (Flutter + MSVC + FRB).
# Windows PowerShell 5.1 requires execution policy bypass. Example:
#   powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; flutter --version"
# ASCII-only on purpose: PS 5.1 mis-decodes UTF-8 without BOM in comments containing Chinese.
[CmdletBinding()]
param()
$env:FLUTTER_ROOT = 'D:\toolchains\flutter\flutter'
$env:JAVA_HOME = 'D:\toolchains\jdk17\jdk-17.0.21.1+2'
$env:ANDROID_HOME = 'D:\toolchains\android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:RUSTUP_HOME = 'D:\toolchains\rust\rustup'
$env:CARGO_HOME = 'D:\toolchains\rust\cargo'
# Build caches live on D:, never in the E: workspace.
$env:GRADLE_USER_HOME = 'D:\toolchains\cache\gradle'
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
$env:CARGO_TARGET_DIR = 'D:\toolchains\cache\cargo-target-msvc'
$env:ANDROID_USER_HOME = 'D:\toolchains\android-user'
# Short ASCII Cargokit cargo target dir; avoids MSVC cl D8050 on long Chinese build paths.
$env:PM_CARGOKIT_TARGET_DIR = 'D:\pc-cargokit'
# PC product toolchain: VS 2022 Build Tools installed under D: (on 2026-12-25).
$vs = 'D:\toolchains\vs2022-buildtools'
$cmake = Join-Path $vs 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin'
$ninja = Join-Path $vs 'Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja'
$frb = 'D:\toolchains\flutter_rust_bridge_codegen\v2.13.0'
$sqlite = 'D:\toolchains\cache\sqlite3'
$env:Path = "$env:FLUTTER_ROOT\bin;D:\toolchains\dart-sdk\dart-sdk\bin;D:\toolchains\rust\cargo\bin;$frb;$sqlite;$cmake;$ninja;$env:JAVA_HOME\bin;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:ANDROID_HOME\platform-tools;D:\nodeJs;D:\git\Git\cmd;$env:Path"
# MSVC is the product toolchain. Never leak GNU linker flags into MSVC/cargokit builds.
Remove-Item Env:RUSTFLAGS -ErrorAction SilentlyContinue
$env:RUSTUP_TOOLCHAIN = 'stable-x86_64-pc-windows-msvc'
# Dev-only FFmpeg for synthetic fixture encoding; NOT a product sidecar and never shipped.
$env:PM_DEV_FFMPEG = 'D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe'
# Dev-only FFmpeg sidecar override used by Rust tests, pm-audio and pc-build.ps1
# (which copies and pinned-verifies this package into the Windows build output).
# PM_FFMPEG_SIDECAR skips pinned SHA-256 verification by design, so product
# builds/installers must not inherit it; bundled ffmpeg/ is verified at runtime.
if ([string]::IsNullOrWhiteSpace($env:PM_FFMPEG_SIDECAR)) {
    $env:PM_FFMPEG_SIDECAR = 'D:\toolchains\ffmpeg-sidecar\bin'
}
Write-Output 'personal-music PC env loaded (Rust MSVC, VS Build Tools/CMake/Ninja, FRB 2.13.0).'
