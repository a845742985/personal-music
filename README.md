# personal-music

Windows 桌面端 + Android App 的本地优先音乐库/播放器：PC 管理本地曲库并作为唯一数据源，Android 通过自己的局域网连接 PC，播放远程曲库、管理歌单、播放本机音乐并从 PC 写回标签。项目无账号、无云同步、无项目服务器、无遥测。

> 当前阶段：**S0 骨架与声音（进行中）**。仓库尚无正式发布物；任何未完成的能力都以[开发记录](docs/开发记录/README.md)为准，不把原型或编译通过当作真实验收。

## 文档入口

- [开发计划 v2.0](docs/开发计划/README.md)：范围、架构、切片与验收。
- [开发记录](docs/开发记录/README.md)：逐次开发进度、角色分工、判定与证据索引。
- [S0 证据索引](docs/evidence/S0.md)：命令、环境、日志与未验证项。
- [PRD 交互原型 v0.2](PRD/README.md)：静态原型，不是生产实现。

## 当前技术路线

- Windows：Flutter UI + Dart/shelf 本地服务 + Rust 音频核心（Symphonia、cpal、FRB）。
- Android：Flutter UI + Kotlin `MediaSessionService` + Media3 ExoPlayer；播放状态以原生服务为唯一真源。
- 共享：纯 Dart 契约/领域规则、DSP 规格与测试向量；不共享 PC 数据库 schema。

## 开发约束（摘要）

- 先有能听的 PC，再做手机远程、写入与发布；每个切片必须有真实证据。
- 不提交密钥、Token、证书、个人曲库或大体积构建产物。
- 测试只用复制/合成音频，不修改真实曲库。
- 未实测的设备、平台或版本缺口必须在开发记录中写明，不得写成通过。

## 许可证

MIT，版权人暂记为 `a845742985`。详见 [LICENSE](LICENSE)。
