# Local S0 dev environment. Only for this machine/probe; NOT the production MSVC toolchain.
# Windows PowerShell 5.1 requires execution policy bypass:
#   powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; flutter --version"
$env:FLUTTER_ROOT = 'D:\toolchains\flutter\flutter'
$env:JAVA_HOME = 'D:\toolchains\jdk17\jdk-17.0.21.1+2'
$env:ANDROID_HOME = 'D:\toolchains\android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:RUSTUP_HOME = 'D:\toolchains\rust\rustup'
$env:CARGO_HOME = 'D:\toolchains\rust\cargo'
# Build caches live on D:, never in the E: workspace.
$env:GRADLE_USER_HOME = 'D:\toolchains\cache\gradle'
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
$env:CARGO_TARGET_DIR = 'D:\toolchains\cache\cargo-target'
$env:ANDROID_USER_HOME = 'D:\toolchains\android-user'
# MSYS2 binutils (as.exe/dlltool.exe) is required by windows-link raw-dylib on GNU.
$binutils = 'D:\toolchains\cache\msys2-dlltool\root\mingw64\bin'
$env:Path = "$binutils;$env:FLUTTER_ROOT\bin;D:\toolchains\dart-sdk\dart-sdk\bin;D:\toolchains\rust\cargo\bin;$env:JAVA_HOME\bin;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:ANDROID_HOME\platform-tools;D:\nodeJs;D:\git\Git\cmd;$env:Path"
# The GNU target ships rust-lld and import libs; point both config fallback and RUSTFLAGS at it.
$sysroot = (& rustc --print sysroot).Trim()
$lldBin = "$sysroot\lib\rustlib\x86_64-pc-windows-gnu\bin"
$env:Path = "$lldBin;$env:Path"
$env:RUSTFLAGS = "-C linker=$lldBin\rust-lld.exe"
# Dev-only FFmpeg for synthetic fixture encoding; NOT a product sidecar and never shipped.
$env:PM_DEV_FFMPEG = 'D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe'
Write-Output 'personal-music S0 env loaded (Flutter/Dart/JDK/Android/Rust GNU+rust-lld; no MSVC).'
