# v0.2 全量验收证据（2026-12-24，最终）

- 运行：`cd PRD/qa && pnpm test:v02`（headless）
- 结果：**67 条用例，67 通过 / 0 失败 / 0 跳过**，耗时 105.0 秒（约 1 分 45 秒）。
- 环境：Microsoft Edge 159.0.4402.55、playwright-core 1.66.1、Node v24.15.0、视口 1440x900。
- 需求覆盖（PC 9 项 + App 6 项，各需求用例全部通过）：PC1 5/5、PC2 8/8、PC3 6/6、PC4 2/2、PC5 4/4、PC6 3/3、PC7 5/5、PC8 6/6、PC9 4/4、App1 8/8、App2 4/4、App3 7/7、App4 2/2、App5 4/4、App6 6/6。
- 原 2 条骨架用例已补齐为真实断言：`pc3-follow-suspend`（wheel 暂停跟随 → 下一首不改变 scrollTop → 定位恢复且焦点留在按钮）、`pc9-upload-dir-old-tasks`（在传任务保留 `destinationDir=D:\Music\Uploads`，新任务使用 `E:\MusicUploads\QA`）；另新增 `app5-mixed-queue-save`（混源队列 7 首中跳过 1 首本机曲、保存 6 首电脑曲）。
- 真实产品 bug：`pc6-now-playing-add-to-playlist` 初次运行时打开选择器会整页 `renderPC` 重建 `.np-overlay`（已由交互工程师修复，当前通过）。当前全量 0 失败。
- 观察项收尾：QA 曾记录“曲目自动播完切歌会让原本聚焦的控件失焦为 body”。主会话复核后已在 main.js 的 tick() 自动切歌路径保存/恢复当前焦点（实测聚焦 #pc-search 自动切歌后焦点仍在搜索框、滚动不变），并补充 App 播放模式单选组方向键（Arrow/Home/End）支持；上述改动已在最终全量回归后保留，67/67 通过。
- 用户反馈修订：专业 EQ 的输出设备/响度归一化改为上下两行，并在 1440×900 与 1641×850 首屏完整显示；沉浸播放页播放模式按钮宽度自适应，背景包住图标与文字；修订后重新全量回归，仍为 67/67、0 失败、0 跳过。
- 文件：`report.json`（逐用例结果/检查点/截图/诊断）、`run.log`（完整控制台输出）；测试截图在 `../../v02/screenshots/`（27 张）；主会话整理的 30 张关键截图在 `../../../screenshots/v0.2/`；验收计划与覆盖矩阵在 `../../v02/PLAN.md`。
