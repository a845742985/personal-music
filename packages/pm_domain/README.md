# pm_domain

personal-music 的纯 Dart 共享域包：播放队列与四模式状态机（S1-03），以及双端共享的 M1 EQ DSP 规格 v1 与黄金向量（S2-02）。不依赖 Flutter，无 I/O、无持久化、无第三方运行时依赖；库代码只使用 `dart:collection` 与 `dart:math`。dev 依赖为 `crypto`（仅生成器与测试校验 manifest 的 SHA-256）、`lints`、`test`。

## 公共 API（`package:pm_domain/pm_domain.dart`）

### 播放队列与模式（S1-03）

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

## EQ DSP 规格 v1（S2-02，已冻结）

`lib/src/dsp/eq_dsp.dart` 是 M1 均衡器的 Dart 单一真源，JSON 规格与黄金向量位于 `testdata/dsp/v1/`。Rust（PC 播放，已实现）与 Kotlin（App AudioProcessor，S3 计划）按同一份规格与向量独立实现；当前 `specVersion = 1`，本包与夹具共同冻结该版本（2026-12-25）。

### 范围

- **包含**：10 段 RBJ peaking 图形 EQ（共享 Q）、preamp/headroom（自动或手动）、8 个内置预设、旁通/`dspActive` 纯函数。
- **不包含（M2+）**：参数 EQ、夜听（DRC + 低架低音补偿）、响度/ReplayGain、立体声宽度、淡入淡出/gapless、三档界面、自定义预设。
- **与 archive v1.3 §4.9 的差异**：archive 把「简单模式三音色」列入 M1；本次冻结的 v1 范围按主会话裁定移除该三音色，只有 10 段图形 EQ + preamp + 8 预设 + bypass。`spec.json` 的 `scope.excludes` 已显式记录。archive 的 8 个预设数值（含平直）全部沿用，夜听留 M2。
- **预设文案**：`pop`–`bass` 的 `name`/`tagline` 取自原型 `PRD/assets/data.js`；`flat` 的 name「平直」取自 v1 预设表，tagline「原汁原味，不做修饰」为本规格新增。

### API（全部从 `package:pm_domain/pm_domain.dart` 导出）

```dart
const int eqSpecVersion = 1;
const int eqBandCount = 10;
const List<double> eqBandFrequencies = [31.25, 62.5, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const double eqBandQ = 1.414;
const double eqMinBandGainDb = -12, eqMaxBandGainDb = 12, eqBandGainStepDb = 0.5;
const double eqMinPreampDb = -24, eqMaxPreampDb = 12, eqPreampStepDb = 0.5;
const double eqNyquistSkipRatio = 0.49;

class EqPreset {
  final String id, name, tagline;
  final List<double> bandGains; // 10 个，按频点升序
  final double preampDb;
  Map<String, Object?> toJson();
}
const List<EqPreset> eqPresets; // 8 个，见下表
EqPreset? eqPresetById(String id);
double eqAutoPreampDb(List<double> bandGains);

class EqSettings {
  EqSettings({
    bool enabled = true,
    required List<double> bandGains,
    double preampDb = 0.0,
    bool preampAuto = false,
    String? presetId,
  });
  factory EqSettings.flat({bool enabled = true});
  factory EqSettings.fromPreset(EqPreset pres, {bool enabled = true});
  final bool enabled;
  final List<double> bandGains; // unmodifiable，10 个
  final double preampDb;
  final bool preampAuto;
  final String? presetId;
  bool get bypass;
  bool get dspActive; // !bypass
  EqSettings withEnabled(bool value);
  EqSettings withPreset(String id);
  EqSettings withBandGain(int index, double value);
  EqSettings withPreampDb(double value);
  EqSettings withPreampAuto();
  EqSettings reset();
  Map<String, Object?> toJson();
  static EqSettings? tryFromJson(Object? json); // 非法返回 null
}

class EqBandCoefficients {
  final double b0, b1, b2, a1, a2; // a0 归一为 1
  static const EqBandCoefficients identity; // {b0:1, b1:0, b2:0, a1:0, a2:0}
  Map<String, Object?> toJson();
}
List<EqBandCoefficients> eqBandCoefficients(EqSettings settings, int sampleRate);
List<double> eqProcessSamples(EqSettings settings, int sampleRate, List<double> input, {int channels = 1});
```

### 取值域与规则

| 项 | 规则 |
| --- | --- |
| 频点 | 31.25 / 62.5 / 125 / 250 / 500 / 1000 / 2000 / 4000 / 8000 / 16000 Hz，索引 0..9 |
| Q | 全部频段共享 1.414；RBJ peaking（constant 0 dB peak gain） |
| 频段增益 | −12.0…+12.0 dB，步长 0.5，默认 0 |
| preamp | −24.0…+12.0 dB，步长 0.5，默认 0 |
| 自动 preamp | `preampDb = -max(0, max(bandGains))`；空列表/全非正为 `0.0`（`eqAutoPreampDb`） |
| 旁通 | `bypass = !enabled || (preampDb == 0 && 10 段全为 0)`；与 `presetId` 无关；`dspActive = !bypass`；preamp 非 0 即 active |
| 数值精度 | 系数与参考处理用 IEEE-754 binary64（Dart `double`） |
| 处理顺序 | input → preamp（线性 `10^(preampDb/20)`）→ band 0..9 按频点升序串联 → output |
| Nyquist guard | `frequencyHz >= 0.49 * sampleRate` 的频段系数为恒等 `{b0:1,b1:0,b2:0,a1:0,a2:0}`，处理时跳过；32 kHz 时 16 kHz 段被跳过 |
| 0 dB 频段 | 系数数组仍输出 RBJ 结果（不是恒等）；处理时跳过该段 |
| 参考实现 | Direct Form I：`y[n] = b0*x[n] + b1*x[n-1] + b2*x[n-2] - a1*y[n-1] - a2*y[n-2]`；每声道独立状态、初始 0；每声道每段状态独立 |
| 旁通输出 | `bypass` 时返回输入的逐位拷贝（不共享 list，不修改输入） |
| 参数校验 | `EqSettings` 非法（非有限、非 10 段、越界、不在 0.5 步长、未知 presetId）抛 `ArgumentError`；`withBandGain` 越界 index 抛 `RangeError`（属 `ArgumentError`）；`sampleRate <= 0`、`channels <= 0`、`input.length % channels != 0` 抛 `ArgumentError`（先校验参数，再判旁通） |

补充约定：

- `flat()` ≡ `fromPreset(flat)`：`enabled: true`、全 0 增益、`preampDb: 0`、`preampAuto: true`、`presetId: 'flat'`；`flat(enabled: false)` 仅关闭开关。
- `fromPreset(pres)`：复制 `bandGains`，`preampDb = pres.preampDb`，`preampAuto = true`，`presetId = pres.id`；`enabled` 默认 `true`。
- 构造函数：`presetId` 只允许 `null` 或已知 id（未知抛 `ArgumentError`）；`preampAuto == true` 时仍先校验传入的 `preampDb`（范围/步长），随后规范化为 `eqAutoPreampDb(bandGains)`。因此 `preampAuto == true` 的状态恒有 `preampDb == eqAutoPreampDb(bandGains)`。
- `withEnabled`：只改开关，保留其余字段。
- `withPreset(id)`：载入预设（bands/preamp/preampAuto=true/presetId=id），保留 `enabled`；未知 id 抛 `ArgumentError`。
- `withBandGain(index, value)`：清 `presetId`；`preampAuto == true` 时按新 bands 重算 preamp，手动 preamp 原样保留。
- `withPreampDb(value)`：`preampAuto = false`、`presetId = null`。
- `withPreampAuto()`：重算 preamp、`preampAuto = true`，**保留** `presetId`。
- `reset()`：等价 `EqSettings.flat()`（会把 `enabled` 恢复为 `true`、`presetId` 恢复为 `'flat'`）。
- `==` / `hashCode`：逐字段值相等（`bandGains` 逐元素）；`-0.0` 在构造与解析时归一为 `0.0`。

### JSON 与校验

`EqSettings.toJson()` 键顺序固定：`specVersion`（int 1）、`enabled`、`bandGains`（10 个 double）、`preampDb`、`preampAuto`、`presetId`。`EqPreset.toJson()`：`id`、`name`、`tagline`、`bandGains`、`preampDb`。`EqBandCoefficients.toJson()`：`b0`、`b1`、`b2`、`a1`、`a2`。

`EqSettings.tryFromJson(Object?)` 对任何非法文档返回 `null`：

- 顶层必须是 JSON object；`specVersion` 必须是整数 `1`（`1.0`、`'1'`、`2` 均非法）；`enabled`/`preampAuto` 必须是 `bool`；`presetId` 必须为 `null` 或字符串。
- 必填 `specVersion`、`enabled`、`bandGains`、`preampDb`、`preampAuto`；`presetId` 可缺省（按 `null` 解析）。
- `bandGains` 必须是恰好 10 个有限数字，范围/0.5 步长与构造函数相同；`preampDb` 必须是有限数字且在范围内/0.5 步长上（`preampAuto == true` 时也校验）。JSON 整数与浮点数字均接受并转为 `double`。
- 未知 `presetId` 不导致整份文档失败：归一为 `null`，其余字段照常校验；`preampAuto == true` 时 `preampDb` 规范化为 `eqAutoPreampDb(bandGains)`；`preampAuto == false` 时保留显式 preamp（即使 `presetId` 是已知 id）。

### 预设 v1（8 个，按 `eqPresets` 顺序）

| id | 名称 | tagline | 31.25 | 62.5 | 125 | 250 | 500 | 1k | 2k | 4k | 8k | 16k | preampDb |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| flat | 平直 | 原汁原味，不做修饰 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| pop | 流行 | 人声明亮，节奏有弹性 | +2.0 | +2.5 | +1.5 | +0.5 | 0 | +0.5 | +1.0 | +2.0 | +2.5 | +1.5 | −2.5 |
| rock | 摇滚 | 更有冲击的鼓与吉他 | +3.0 | +2.5 | +1.0 | 0 | −1.0 | 0 | +1.5 | +2.5 | +3.0 | +2.5 | −3.0 |
| classical | 古典 | 保持厅堂的层次与空气感 | 0 | +0.5 | 0 | −0.5 | −0.5 | 0 | +0.5 | +1.0 | +1.5 | +1.0 | −1.5 |
| jazz | 爵士 | 低音松弛，铜管不刺耳 | +1.5 | +1.0 | +0.5 | 0 | −0.5 | 0 | +0.5 | +1.0 | +1.5 | +1.5 | −1.5 |
| electronic | 电子 | 两端打开，低频有力 | +3.0 | +3.0 | +2.0 | +0.5 | −1.0 | −0.5 | +1.0 | +2.5 | +3.0 | +2.0 | −3.0 |
| vocal | 人声 | 中频靠前，听清每个字 | −1.0 | −1.0 | 0 | +1.5 | +2.5 | +2.5 | +1.5 | +0.5 | 0 | 0 | −2.5 |
| bass | 低音增强 | 给耳机一点下潜 | +5.0 | +4.5 | +3.5 | +1.5 | 0 | 0 | 0 | 0 | 0 | 0 | −5.0 |

所有预设的 `preampDb` 均满足 `eqAutoPreampDb(bandGains)`；夜听（night）不属于 v1。

### 黄金向量 v1（`testdata/dsp/v1/`）

| 文件 | 内容 |
| --- | --- |
| `spec.json` | 规格：范围、bands/Q、取值域、auto preamp、bypass、处理顺序、系数公式、差分方程、Nyquist/0 dB 跳过规则、tolerances、versioning；机器可读且与 Dart 常量一致 |
| `presets.json` | `specVersion` + 8 个预设（`EqPreset.toJson()` 形态） |
| `vectors.json` | `specVersion`、`tolerances`、19 个 case：`{id, sampleRate, settings, input[64], expectedBypass, coefficients[10×{b0,b1,b2,a1,a2}], expected[64]}`，全部单声道 64 帧 |
| `manifest.json` | `{specVersion: 1, files: {spec.json, presets.json, vectors.json}}`，值为对应文件字节的小写 hex SHA-256 |

当前 manifest 哈希（2026-12-25 冻结）：

| 文件 | SHA-256 |
| --- | --- |
| `spec.json` | `cc10cc6239c4d7781971bdaa806b84d87094e866075bc49d6b0f41ff1086177c` |
| `presets.json` | `b543c405e6d5f4d459c456e283ab85e44b3667aeb5c3aaa317a1b312580bca06` |
| `vectors.json` | `2f2be23b83d066761c9f7cae75749b99afca7351b46625e7b47c2ca4a693bf2b` |

19 个 case（顺序固定）：

| # | id | 采样率 | 设置 / 输入 |
| ---: | --- | ---: | --- |
| 1 | `bypass_disabled_44100` | 44100 | `flat(enabled: false)`；multi |
| 2 | `bypass_flat_44100` | 44100 | `flat()`（enabled）；multi |
| 3 | `bypass_disabled_nonflat_48000` | 48000 | `pop` 但 disabled；multi（系数仍按 pop 计算） |
| 4 | `pop_44100` | 44100 | pop；multi |
| 5 | `pop_48000` | 48000 | pop；multi |
| 6 | `rock_48000` | 48000 | rock；multi |
| 7 | `classical_48000` | 48000 | classical；multi |
| 8 | `jazz_48000` | 48000 | jazz；multi |
| 9 | `electronic_48000` | 48000 | electronic；multi |
| 10 | `vocal_48000` | 48000 | vocal；multi |
| 11 | `bass_48000` | 48000 | bass；impulse |
| 12 | `pop_96000` | 96000 | pop；multi |
| 13 | `preamp_only_48000` | 48000 | flat 增益、手动 preamp −6 dB、`preampAuto=false`、`presetId=null`；multi |
| 14 | `single_1k_boost_44100` | 44100 | 仅 band 5 +6 dB，`preampAuto=true` → preamp −6、`presetId=null`；multi（含 1 kHz） |
| 15 | `single_1k_boost_manual_48000` | 48000 | 仅 band 5 +6 dB，`preampAuto=false`、`preampDb=0`、`presetId=null`；1 kHz 正弦（幅度 0.2，64 帧）→ 峰值约 0.371（> 输入 0.2） |
| 16 | `all_boost_44100` | 44100 | 全 +12，auto preamp −12；multi |
| 17 | `all_cut_48000` | 48000 | 全 −12，auto preamp 0；multi |
| 18 | `low_rate_32000_guard` | 32000 | 全 +3，auto preamp −3；band 9 (16 kHz) 系数=恒等且跳过；multi |
| 19 | `extremes_48000` | 48000 | +12/−12 交替，auto preamp −12；impulse |


输入生成规则（确定性，全部 64 帧、单声道）：

- `multi`：`x[n] = 0.06·sin(2π·62.5·n/fs) + 0.08·sin(2π·100·n/fs) + 0.08·sin(2π·1000·n/fs) + 0.06·sin(2π·8000·n/fs)`，理论峰值 0.28。
- `impulse`：[0.5, 0.25, 0, 0, …]（第 0 帧 0.5、第 1 帧 0.25、其余 0）。
- `1 kHz sine`（仅 `single_1k_boost_manual_48000`）：`0.2·sin(2π·1000·n/48000)`。

比对规则（与 `spec.json`/`vectors.json` 一致）：

- 系数：`coefficientRelative = 1e-6`；`expected != 0` 时 `|actual − expected| <= 1e-6 × |expected|`；`expected == 0` 时 `actual` 必须精确为 0（恒等频段/零系数）。
- 输出：`outputAbsolute = 1e-4`；`max_i |actual[i] − expected[i]| <= 1e-4`。
- 旁通：`expectedBypass == true` 的 case 必须与 `input` 逐位一致（含 `-0.0` 符号位）。
- 期望值已提交到仓库；测试只读取 `testdata/dsp/v1`，**不得在测试运行时重生成**。`tool/generate_eq_vectors.dart` 仅在评审通过的规格变更时运行（届时必须升 `specVersion` 并保留旧向量）。

### 快速命令

在仓库根目录（PowerShell 5.1；先 `. .\scripts\env.ps1` 或保证 `dart` 在 PATH 中，`PUB_CACHE=D:\toolchains\cache\pub`）：

```powershell
Set-Location packages\pm_domain
dart pub get --offline
# 仅评审通过的规格变更才运行；日常测试不要运行：
# dart run tool\generate_eq_vectors.dart
dart format lib test tool
dart format --output=none --set-exit-if-changed lib test tool
dart analyze
dart test -r compact
```

### 局限与实现说明

- **f64 参考，f32 平台容差**：本包用 binary64 给出系数与参考输出；Rust/Kotlin 生产处理器用 f32，按 1e-6（系数相对）/1e-4（输出绝对）容差比对；旁通逐位一致。除旁通外不承诺跨实现逐位相同。
- **Nyquist guard**：`f >= 0.49·fs` 的频段系数恒等且处理时跳过（如 32 kHz 下 16 kHz 段、8 kHz 下 4k/8k/16k 段）。
- **0 dB 频段**：处理时跳过，但向量/系数 API 仍输出 RBJ 系数；两种实现的输出差异必须落在 1e-4 内。
- **无重采样/格式转换**：`sampleRate` 是当前 PCM 流（重采样后）的实际采样率；采样率变化时系数按公式重算。
- **无状态纯函数**：每次 `eqProcessSamples` 从零状态开始；不做 seek/切歌/切预设的滤波器状态清零或淡入淡出（由宿主的播放引擎负责）。
- **无输出级处理**：不做限幅、归一化、dither、自动增益或饱和；极端设置下输出幅度可超过 1.0，输出级饱和不在本规格内。
- **仅 M1**：不含简单三音色、参数 EQ、夜听、响度/ReplayGain、立体声宽度、淡入淡出/gapless；不含自定义预设、持久化、UI、offload 控制（宿主用 `dspActive` 决定禁用 audio offload）。
- **JSON 严格**：文档必须符合上述键与类型；未知 `presetId` 归一为 `null` 而不是整份拒绝；构造函数对未知 `presetId` 抛 `ArgumentError`。步长校验是精确的 0.5 倍数检查（无 epsilon）。
- **向量仅单声道**：多声道独立状态由 Dart 单元测试覆盖，不在 JSON 向量内。预设的 `name`/`tagline` 仅为展示元数据，不参与 DSP。
- **与 archive v1.3 §4.9.1 向量格式的偏离**：本 v1 使用 JSON 内联 64 帧单声道 f64 数组（无 WAV 文件输入/输出、无立体声/静音向量；非 pop 预设仅 48 kHz，pop 另覆盖 44.1/96 kHz），不同于 archive 草案的 WAV/多采样率/立体声向量；这是 S2-02 冻结时的有意简化，格式以本目录 `spec.json`/`vectors.json` 为准，已在 S2-02 证据登记为范围限制。

## 本地验证

在仓库根目录（PowerShell 5.1）：

```powershell
. .\scripts\env.ps1
Set-Location packages\pm_domain
dart pub get --offline
dart format lib test tool
dart format --output=none --set-exit-if-changed lib test tool
dart analyze
dart test -r expanded
```

2026-12-25 在 Windows + Dart 3.14.4 上实测（S2-02 后）：`dart pub get --offline` 通过（`crypto 3.0.8` 进入 dev 依赖，`pubspec.lock` 更新）；`dart format --output=none --set-exit-if-changed lib test tool` 0 变更；`dart analyze` 无问题；`dart test -r compact` 共 **281** 个测试全部通过（原有 111 + EQ 新增 170：fixtures 23、settings 81、dsp 45、vectors 21）。无 git 提交。

## 范围

- 只实现内存状态机、EQ DSP 规格/参考实现、黄金向量与单元测试；无 Flutter/UI、无音频引擎、无持久化/文件 I/O（库代码）、无网络/数据库；不涉及「上一首 >3 秒复位」旧规则（PRD 已移除）。
- 随机排列、模式切换与队列编辑不写盘；重启恢复由宿主传入 `restored` 参数并只重建 `[currentIndex]` 的 history。
- EQ 规格是纯函数库：宿主负责调用 `eqBandCoefficients`/`eqProcessSamples` 或按 `testdata/dsp/v1` 独立实现；持久化、预设选择与 offload 开关由宿主应用负责。

## lead 集成状态（2026-12-25，S2-02）

- Rust 侧已按本规格/黄金向量独立实现（`native/rust_core/src/dsp.rs` + RenderState/AudioEngine/FRB），Rust 84 tests、Dart 281 tests 均通过；PC UI（设置→音效）与 `state.eq` 持久化/引擎应用已由 lead 接入，见 [S2-02 证据](../../docs/evidence/2026-12-25-pc-eq-s2-02.md) 与 [apps/pc README](../../apps/pc/README.md)。
- 本轮未实现 App 侧 EQ（S3）；共享规格/预设/向量已冻结，供后续 Kotlin AudioProcessor 消费。S1-07（真实用户曲库 1 天/远端 CI）仍未关闭，不因本包/PC EQ 通过而视为 S1 完成。