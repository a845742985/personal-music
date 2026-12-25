# 本地 S0 开发环境（仅当前会话/脚本；不等同于所有者的标准工具链）
# 用法（本机执行策略为 RemoteSigned，必须 Bypass）：
#   powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; flutter --version"
$env:FLUTTER_ROOT = 'D:\toolchains\flutter\flutter'
$env:JAVA_HOME = 'D:\toolchains\jdk17\jdk-17.0.21.1+2'
$env:ANDROID_HOME = 'D:\toolchains\android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:RUSTUP_HOME = 'D:\toolchains\rust\rustup'
$env:CARGO_HOME = 'D:\toolchains\rust\cargo'
# 构建缓存放 D 盘，避免占用 E/C 盘
$env:GRADLE_USER_HOME = 'D:\toolchains\cache\gradle'
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
$env:CARGO_TARGET_DIR = 'D:\toolchains\cache\cargo-target'
$env:ANDROID_USER_HOME = 'D:\toolchains\android-user'
$env:Path = "D:\toolchains\cache\msys2-dlltool\root\mingw64\bin;$env:FLUTTER_ROOT\bin;D:\toolchains\dart-sdk\dart-sdk\bin;D:\toolchains\rust\cargo\bin;$env:JAVA_HOME\bin;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:ANDROID_HOME\platform-tools;D:\nodeJs;D:\git\Git\cmd;$env:Path"
# 本机没有 MSVC/MinGW GCC；Rust GNU 目标用 sysroot 自带 rust-lld 与 import libs 做探针链接。
$sysroot = (& rustc --print sysroot).Trim()
$lldBin = "$sysroot\lib\rustlib\x86_64-pc-windows-gnu\bin"
$env:Path = "$lldBin;$env:Path"
$env:RUSTFLAGS = "-C linker=$lldBin\rust-lld.exe"
# 仅用于生成合成测试夹具的旧版 FFmpeg，不是产品 sidecar，不得打包或作为运行时依赖。
$env:PM_DEV_FFMPEG = 'D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe'
Write-Output 'personal-music S0 env loaded (Flutter/Dart/JDK/Android/Rust GNU+rust-lld; no MSVC).'
