# pm_domain

personal-music 的纯 Dart 播放队列与四模式状态机（S1-03）。不依赖 Flutter，无 I/O、无持久化、无第三方运行时依赖；只使用 `dart:collection` 与 `dart:math`。dev 依赖仅 `lints`、`test`。

## 公共 API（`package:pm_domain/pm_domain.dart`）

- `lib/src/playback_mode.dart`：`PlaybackMode { sequential, repeatAll, repeatOne, shuffle }`，含 `wireName`、`label`、`description`、`tryFromWireName`、`fromWireName`（非法抛 `ArgumentError`）。
- `lib/src/queue_move.dart`：`QueueMoveKind { moved, replayed, stopped, blocked }`、`QueueMove`、`QueueEditResult`（值相等、`toString`）。
- `lib/src/queue_state_machine.dart`：`QueueStateMachine`：
  - `QueueStateMachine({mode = sequential, random})`（空队列）
  - `QueueStateMachine.restored({trackIds, currentIndex, mode, random})`
  - getters：`trackIds`、`currentIndex`、`currentTrackId`、`mode`、`shuffleHistory`、`isEmpty`、`canClear`
  - 结构/编辑：`startQueue`、`playAt`、`setMode`、`removeAt`、`move`、`clearKeepingCurrent`
  - 流转：`nextAuto`、`nextManual`、`previousManual`、`canNext`、`canPrevious`
- `label`/`description` 文案逐字对应 PRD §5.7。

## 状态与不变量

- `trackIds` **永远**是用户队列顺序；随机只改变播放排列，不重排队列，也不改队列顺序。
- `shuffleHistory`：非 shuffle 模式恒为空；shuffle 且非空时非空、元素互异、均在范围内，且**最后一项恒等于 `currentIndex`**。空队列恒为空。
- `trackIds` / `shuffleHistory` getter 返回**实时不可修改视图**（`UnmodifiableListView`）：外部修改抛 `UnsupportedError`，状态变化后同一视图可见最新值。
- 队列空：`currentIndex == -1`、`currentTrackId == null`、`isEmpty == true`、`canClear == false`。
- 队列非空：`0 <= currentIndex < trackIds.length`，`canClear == (length > 1)`。
- 所有会进入 `shuffle` 的入口（`setMode`、`startQueue`、`playAt`、`restored`）都把 history 重建为 `[currentIndex]`（空队列 `[]`）；任何已生效的队列编辑在 shuffle 下都把 history 重置为 `[currentIndex]`（清空到 0 项为 `[]`）。旧随机历史不会跨这些入口保留。
- 已在 shuffle 且再次 `setMode(shuffle)` 是 no-op（保留当前轮次），依据原型 `setPlayMode` 同模式直接返回的行为。

## 流转规则

| 模式 | 自动播完当前曲 | 手动下一首 | 手动上一首 |
| --- | --- | --- | --- |
| sequential | 到末尾 `stopped`（保留当前，不回绕） | 到末尾 `blocked` | 到开头 `blocked` |
| repeatAll | 到末尾回到开头；仅当前可播则 `replayed`；全不可播 `stopped` | 到末尾回到开头；无其他可播 `blocked` | 到开头回到末尾；无其他可播 `blocked` |
| repeatOne | 当前可播则 `replayed`（不换 index）；当前不可播则 `stopped` | 按列表循环切歌 | 按列表循环切歌 |
| shuffle | 未访问可播项中随机选下一首；一轮完重洗继续；仅当前可播则 `replayed`；全不可播 `stopped` | 同左；一轮完也重洗；无其他可播 `blocked` | 只沿 `shuffleHistory` 回退；无可用历史 `blocked` |

- 空队列：`nextAuto` → `stopped`；`nextManual`/`previousManual` → `blocked`；不抛异常，不调用 `isPlayable`。
- 手动切歌在任何模式下都**不会**把当前项算作目标：除当前外没有可播项时（即使当前可播）一律 `blocked`，状态不变。
- `blocked` / `stopped` 都不改变 index、队列、history；`replayed` 也不改变 index 与 history，仅表示当前曲从头重播（由宿主重置进度/保持播放）。
- shuffle 轮次：从「未访问且非当前且可播」的 index 中均匀抽取（`Random.nextInt`）；候选耗尽时重开一轮，从「除当前外所有可播」中均匀抽取，`fromIndex` 为刚播完曲、新首必≠刚播完曲（队列>1 时自然成立）。新轮 history 置为 `[刚播完的 currentIndex, 新首]`：刚播完曲是新轮第 1 个已访问槽位，因此新轮首曲处「手动上一首」可退回刚播完曲；再往前没有历史。一轮内任何 index 不重复。
- shuffle 手动下一首也走「未访问优先；耗尽后重开一轮」；手动上一首永不访问未访问项。
- 退出 shuffle 只清空 history、保留队列与 index，随后按当前 index 套用新模式；重复进入 shuffle 重新以当前曲为排列首项。

## 不可播放与 `skipped`

- 流转中遇到 `isPlayable == false` 的位置会被跳过；`QueueMove.skipped` 报告**本次流转中被判定为不可播的位置数**（0..队列长度；`repeatOne` 自动重播恒为 0）。
- 顺序扫描（sequential 双向、repeatAll 双向、repeatOne 手动按列表循环）按实际扫过的位置计数：找到首个可播目标时，计数为目标之前被跨过的不可播项；到边界仍无目标时，计数为扫描经过的全部不可播项。
- repeatAll / shuffle 的自动流转在候选耗尽时会检查当前项能否重播：仅当前可播 → `replayed`，`skipped` = 其他不可播项数（N-1）；全队不可播 → `stopped`，`skipped` = N（N-1 个其他项 + 当前项）。手动在这些情况下不检查当前项，`blocked` 且 `skipped` = N-1。
- sequential 只扫描当前项之后（下一首）或之前（上一首）的位置，不检查当前项：全队不可播且当前在中间时，下一首方向 `skipped` 为末尾不可播数、上一首方向为开头不可播数。
- shuffle 下一首：当前轮从「未访问（不含当前）」集合中排除的不可播位置计入 `skipped`；候选耗尽重开一轮时，从「除当前外」集合中排除的不可播位置计入新一轮 `skipped`。因此同一不可播曲在轮内每次「下一首」都可能被再次报告（本轮从未访问它）。
- shuffle 上一首：沿 history 逆向逐个检查，被跨过的不可播历史项计入 `skipped`；`blocked` 时也报告检查过的不可播项数，但 **history 与 index 不变**（原型会弹出失败的历史项，本实现不弹出，保持不变量「history 末项=当前项」且 blocked 无副作用）。
- `canNext` / `canPrevious` 与手动结果一致：`true` 当且仅当对应手动调用返回 `moved`；不修改任何状态，不消耗随机数（shuffle 下先调用 `canNext` 不改变后续随机序列）。

## 队列编辑与 `QueueEditResult`

- 非法/越界 index（`removeAt`、`move`）或不可清空（`clearKeepingCurrent` 且长度 ≤ 1）返回 `applied: false`，其余三个 flag 均为 `false`，**状态完全不变**（不抛异常，history 也不重置）。
- `removeAt(index)`（移除当前且有剩余）：新 index = `min(index, newLength - 1)`，`currentChanged: true`、`positionReset: true`、`becameEmpty: false`。
- `removeAt(index)`（移除非当前）：保持当前曲目（按元素/位置，不按 id 查找），index 在前方移除时减 1；`currentChanged/positionReset/becameEmpty` 全 `false`。
- `removeAt` 移除最后一项：队列空、index = -1、history = []、`applied: true`、`currentChanged/positionReset/becameEmpty` 全 `true`。
- `move(fromIndex, toIndex)`：`toIndex` 是「先移除后插入」的最终下标（0..length-1）；保留当前**元素**及其 id，即使移动的是当前项也只改其 index，`currentChanged: false`、`positionReset: false`、`becameEmpty: false`；`fromIndex == toIndex` 是合法 no-op，返回 `applied: true`，仍会按「任何编辑」重置 shuffle history。
- `clearKeepingCurrent()`：仅长度 > 1 时生效；队列变为仅含当前曲（每个 id 只保留一份）且 index = 0；`currentChanged/positionReset/becameEmpty` 全 `false`；长度 ≤ 1 时返回 `applied: false` 且 history 不变。
- 重复 trackId 全程允许，remove/move 按 index/元素处理；不按 id 反查当前项。
- 已生效的编辑在 shuffle 模式下把 history 重置为 `[currentIndex]`（清空到 0 项为 `[]`）；其他模式 history 恒为空。

## 入参校验

- `startQueue`：空列表要求 `startIndex == -1`；非空要求 `0..length-1`，否则抛 `ArgumentError`（校验失败不改变现有状态）。入参 list 先复制，传入自身的 `trackIds` 视图也安全。
- `playAt`：空队列或越界 index 抛 `ArgumentError`。
- `restored`：空列表要求 `currentIndex == -1`；非空要求 `0..length-1`，否则抛 `ArgumentError`；list 防御性复制。
- `QueueMove` / `QueueEditResult` 字段语义：`fromIndex` 为调用前 index（空队列 -1）；`moved`/`replayed` 时 `toIndex`、`trackId` 为新当前项；`stopped`/`blocked` 时二者为 `null`。

## 与任务描述的取舍（无冲突项）

1. **随机新轮 history**：任务未规定轮次切换后的 history 形态。采用原型 `main.js` 的做法 `[刚播完曲, 新首]`（而非 `[新首]`），保证新轮首曲可「上一首」回到刚播完曲，且「手动下一首走未访问项」仍成立（刚播完曲已在新轮 history 中）。
2. **blocked 不弹出 history**：原型在上一首候选全不可播时会弹出历史项；本实现为保持「blocked 无副作用」与 history 末项=当前项，不修改 history。
3. **编辑非法 index 返回 applied:false 而非抛异常**：依据 `QueueEditResult.applied` 与任务「任何编辑...」；`startQueue/playAt/restored` 的校验才是抛 `ArgumentError`。
4. **move(from == to) 返回 applied:true** 并按任务重置 shuffle history；若宿主不希望在 no-op 时重置，应在调用前过滤。
5. **replayed 不限于 repeatOne**：repeatAll/shuffle 自动在「除当前外无其他可播曲，但当前可播」时也返回 `replayed`（不换 index），对应 PRD 单曲队列提示「列表循环、单曲循环与随机播放会继续播放这首歌」。
6. **`skipped` 在轮内可重复计数**：见上「不可播放与 skipped」，这是无状态轮次模型下的明确取舍。
7. **再次 `setMode(shuffle)` 为 no-op**：不重置进行中的随机轮次（与原型一致）；只有非 shuffle→shuffle 才重置。

## 本地验证

在仓库根目录（PowerShell 5.1）：

```powershell
. .\scripts\env.ps1
Set-Location packages\pm_domain
dart pub get --offline
dart format lib test
dart format --output=none --set-exit-if-changed lib test
dart analyze
dart test -r expanded
```

2026-12-25 在 Windows + Dart 3.14.4 上实测：`dart analyze` 无问题，`dart test -r expanded` 共 111 个测试全部通过，format 检查 0 变更。无 git 提交。

## 范围

- 只实现内存状态机与单元测试；无 Flutter/UI、无音频引擎、无持久化/文件/网络/数据库；不涉及「上一首 >3 秒复位」旧规则（PRD 已移除）。
- 随机排列、模式切换与队列编辑不写盘；重启恢复由宿主传入 `restored` 参数并只重建 `[currentIndex]` 的 history。
