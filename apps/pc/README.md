# personal-music · Windows 桌面壳（apps/pc，S0 占位）

本目录只有 `flutter create --platforms=windows` 生成的最小 Flutter Windows 工程和占位首页，
供后续 S0-04 接入 Rust 解码/WASAPI 输出使用。

**状态：仅创建工程壳并通过 `flutter pub get` 与 `flutter analyze`；未构建、未运行、未验证。**

## 为什么没有构建

- 本机没有 MSVC / Visual Studio（`flutter doctor -v`：Visual Studio - develop for Windows apps 为红色，
  “Visual Studio not installed”），无法编译 Windows runner。
- 本轮没有把 Windows 产物记为完成；`lib/main.dart` 中的占位文案也明确写了“S0-04 尚未接线、Windows 构建未执行”。

## 当前内容

- `lib/main.dart`：单页占位，只显示项目名与“未接线/未构建/未验证”说明，不含任何播放、曲库或 PC-Android 连接逻辑。
- `windows/`：Flutter 生成的 Windows runner 工程文件（未编译）。
- `pubspec.yaml`：仅依赖 Flutter 与 `material_ui`；尚未加入 Rust/FRB 依赖。

## 版本与环境

- Flutter 3.50.4（stable，rev fd84ba6db8）/ Dart 3.14.4；
- 已执行 `flutter pub get`（exit 0）与 `flutter analyze --no-pub`（exit 0，No issues found）；
- 构建缓存：`PUB_CACHE=D:\toolchains\cache\pub`（按 lead 要求放 D 盘）。

## 后续接线（S0-04，非本轮范围）

1. 安装 Visual Studio 2022 的“使用 C++ 的桌面开发”工作负载（需管理员权限，本轮不具备）；
2. 接入 `native/rust_core` 的 Rust 音频探针（FRB/Dart FFI 或最小平台通道）；
3. 安装/验证后再执行：

```powershell
Set-Location apps/pc
flutter pub get
flutter analyze --no-pub
flutter build windows --debug
```

4. 真实音频、采样率切换与 30 分钟稳定性仍以 S0-04 的实测记录为准，不能由本壳的构建代替。
