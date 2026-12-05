# R01：按机制重构 + 通用落点瞄准（给 Sol）

> 背景：连弩营做完后，`unit.gd` 里有 83 处、`arena.gd` 43 处、`hud.gd` 16 处 `shield_spear` / `crossbow` 判断，还多了一批 `crossbow_*.gd`。照这样每加一个兵种就多一堆文件和分支，27 个兵种做完代码会烂掉。
> 本任务把现有两个兵种（盾矛卫、连弩营）改成“兵种 = 数据，机制 = 可复用系统”，并在新结构上实现连弩营 `1`【悬匣倾箭】的指定落点。
> 必读：`godot/ARCHITECTURE.md`（架构约束）、`specs/U104_crossbow.md`（已更新：第 3、8、9 节）。

## 0. 总原则

- **行为不变**：除了第 6 节的悬匣倾箭改动和第 9 节的性能判定，盾矛卫和连弩营的一切数值、手感、验证结果都不变。盾矛卫 46 条 `VALIDATED` 一条不少、数字完全一致。
- **按机制命名**：重构后不再有任何以兵种命名的系统文件（`crossbow_*.gd` 全部消失）。兵种名只允许出现在：兵种数据文件、模型资源路径、测试用例文件名、`run_*.bat`。
- **通用代码里没有兵种判断**：`unit.gd`、`arena.gd`、`hud.gd`、`formation.gd`、`riding.gd`、`regiment_fx.gd` 里不再出现 `shield_spear` / `crossbow` / `wall_guard` / `commander` 这类兵种键的判断。差异全部来自数据字段。
- 新文件放进子目录：`scripts/data/`、`scripts/systems/`、`scripts/regiments/`、`scripts/skills/`、`scripts/poses/`、`scripts/tests/`。本任务没碰到的现有文件（各种 `*_replay.gd`、`control_*.gd`、`mount_*.gd` 等）原地不动。
- 移动 `.gd` 时把同名 `.gd.uid` 一起移动，并更新所有 `preload` / `.tscn` 引用。

## 1. 兵种数据 `scripts/data/units.gd`

一个只含常量数据的脚本，替代 `arena.gd` 里的 `REGIMENTS` 和 `unit.gd` 里的 `SHOT_GUARD`、`SOURCES` 里的兵种属性。

- `UNITS`：每种单位模型的属性（盾矛卫、连弩营、`wall_guard`、`commander`、`hero` 等现有单位都要有）：模型资源、HP、近战格挡、挡箭格挡、是否持盾（`shield`）、武器姿势原型（`archetype`：`spear_shield` / `crossbow` / 现有其他单位用的原型）、走 / 跑速度等现在散在 `unit.gd` 里按 key 判断的东西。
- `REGIMENTS`：每个兵团：显示名、单位键、人数、移速、阵型列表、行为脚本（按战斗方式：`melee` / `ranged`）、普攻参数（远程：每轮支数、间隔、装填、射程、扇区、投射物种类、备弹、弹尽后的近战；近战：沿用盾矛卫现有参数）、技能列表 `[{slot, name, mechanic: 技能脚本, params: {...}}]`。所有技能数值都写在 `params` 里。
- `PROJECTILES`：投射物种类数据（见第 2 节）。

## 2. 投射物 `scripts/systems/projectiles.gd`

由 `crossbow_projectiles.gd` 改成通用系统（删除原文件）。

- 种类数据：`speed`（水平速度）、`gravity`（0 = 平射）、`height_mode`（正常 / 贴地 0.4 m）、`block`（`shield` = 正面盾可挡 / `low` = 绕过站立盾、被下蹲盾挡 / `none`）、`on_hit`（命中效果列表，见下）。
- 支持抛射：给定落点时按水平速度解出初速，飞行中受重力；箭的朝向跟随速度方向（抛射时带俯仰）。碰地（y ≤ 0）或飞满射程结束。
- 命中效果做成**可复用的小效果**，由数据组合，不按兵种写：
  - `burst_stagger`：同一轮连射中命中同一个暴露目标 N 支 → 某级硬直（连弩普攻：N=2，弱硬直）。
  - `hit_threshold`：窗口内 N 次未被挡命中 → 某级硬直 + 状态（悬匣倾箭：1 s 内 3 支 → 普通硬直 + `slowed` 35% 1.5 s，同一目标 2 s 内只触发一次）。
  - `apply_status`：施加状态（钉足：`pinned` 3.5 s）。
  - `interrupt_sprint`：目标在冲刺时附加某级硬直并打断（钉足：弱硬直）。
- 事件：`hit_events`（位置、目标、是否被挡、种类、时间）、`expire_events`（位置、种类、时间，飞满射程 / 落地都要发），各保留 1 s。
- 对象池、空间格子、MultiMesh 绘制沿用现有实现；不新增节点 / 每箭对象分配。

## 3. 状态 `scripts/systems/statuses.gd`

单位身上的限时状态统一接口：`apply(name, duration, params := {})`、`has(name)`、`until(name)`、`param(name, key)`、`clear()`，加一个通用的窗口计数 `count_in_window(name, window)`（给 `hit_threshold` 用）。

- 替换 `unit.gd` 里的 `pinned_until`、`sweep_slow_until`、`sweep_stagger_at`、`sweep_hits` 等专用字段。
- 移动逻辑通用地读状态：`slowed` → 速度乘系数；`pinned` → 不能跑 / 冲刺 / 起速冲锋、最高步行速度（作用在步兵和骑马单位上，和现在一致）。

## 4. 落点瞄准 `scripts/systems/ground_target.gd`

所有“指定落点”技能共用（以后火箭火墙、吹筒瘴泡、子母弹都用它）。

- `begin(skill_slot, params)`：`params` 含 `shape`（`circle` / `rect` / `cone`，三种都要实现落点计算和“点是否在区内”判定）、尺寸、`min_range`、`max_range`、`timeout`。
- 每帧：落点 = 屏幕准星射线与地面交点，按兵团中心做距离收拢；`heading` = 兵团中心 → 落点的水平方向。
- 左键确认、右键 / Esc / 再按同一技能键取消、超时取消；按其他兵团指令键（`2`、`X`、`C`、`V`、`F1–F3`）先取消瞄准再执行该指令。
- **输入截获和 X 放阵型共用一份代码**：把现在 formation 里“截获左键、不触发武将攻击、取消后恢复格挡”这套逻辑抽成通用的（例如 `scripts/systems/input_capture.gd`），X 放阵型和 ground_target 都调用它。X 放阵型的验证结果必须不变。
- 对外只读：`active`、`skill_slot`、`point`、`heading`、`shape`、`size`、`clamped`、`age`。**不画任何东西**（地面落点圈由 Claude 做在 `regiment_fx.gd` 里）。

## 5. 兵团行为与技能

- `scripts/regiments/melee_regiment.gd`（原 `regiment.gd` 里的阵列近战部分）、`scripts/regiments/ranged_regiment.gd`（原 `crossbow_regiment.gd`，改成读普攻参数的通用远程齐射兵团；弓、铳、火箭以后都用它）。共同基类保留 `regiment_behavior.gd`（可移到 `scripts/regiments/`）。
- 去掉 `regiment_behavior.gd` 里把所有兵种阶段塞在一起的大枚举 `Mode`。兵团对外暴露 `skill_id`（当前在放的技能，空 = 无）、`phase`（技能自己的阶段名，StringName）、`phase_age`。
- 技能一种机制一个脚本，参数来自数据：
  - `scripts/skills/brace.gd`（拒马）、`scripts/skills/shield_advance.gd`（盾矛推进）——从盾矛卫代码里搬出来，行为不变。
  - `scripts/skills/zone_volley.gd`（悬匣倾箭：向落点区倾泻；`needs_target` 返回 ground_target 参数）。
  - `scripts/skills/low_volley.gd`（钉足连绊：跪姿贴地齐射）。
  - 统一接口：`can_start() -> String`（空 = 可以，否则返回原因给 HUD）、`target_params() -> Dictionary`（空 = 不需要瞄准）、`start(target := {})`、`step(delta)`、`cooldown_left()`、`status_text()`。
- 原 `Callable(self, definition.skills[i])` 按方法名调用的做法删掉，改为按数据实例化技能脚本。

## 6. 悬匣倾箭指定落点

按 `specs/U104_crossbow.md` 第 3 节（已更新）实现：瞄准流程、落点区 8 × 3 m、收拢 4–20 m、确认后转向、抛射弧、落点分布、取消不扣东西、超时 8 s、上身跟落点转。

## 7. 姿势按武器原型

- 把 `unit.gd` 里盾矛和连弩的姿势代码搬到 `scripts/poses/spear_shield_pose.gd`、`scripts/poses/crossbow_pose.gd`，`unit.gd` 只通过 `archetype` 查表调用对应姿势脚本（这一张表是唯一允许出现原型名的地方）。
- 连弩新增：扫射时弩身随抛射角上抬（上抬角 = 当前这一支的出手仰角）。姿势离地 / 不穿身体的自动检测保留。
- 姿势里读到的“技能阶段”通过单位上的通用字段传入（例如 `pose_phase`、`pose_phase_age`、`aim_yaw`、`aim_pitch`），不让姿势脚本直接认识兵团或技能。

## 8. HUD 文本

`hud.gd` 里兵团状态那几行改成通用的：显示名、人数、阵型、（远程才有的）备弹、每个技能的 `status_text()`；瞄准中提示“左键确认落点 · 右键 / Esc 取消”。只改文本拼接，样式、位置、字体一律不动。

## 9. 测试

- `scripts/tests/harness.gd`：从 `crossbow_validate.gd` 里抽出通用工具（`_check`、清理单位、设阵型槽位、性能测量、输出 JSON）。
- `scripts/tests/cases_crossbow.gd`：连弩营用例（原 `crossbow_validate.gd` 的全部检查 + `U104_crossbow.md` 第 9 节第 6 条新增项 + 第 10 条新性能判定）。
- `scripts/tests/showcase.gd`：通用展示脚本，读兵团键运行对应的展示步骤（步骤列表写在用例文件或数据里）；连弩营展示加入：瞄准中、确认后倾泻进落点区。
- 新增 `VALIDATED` 检查（连弩命令里）：
  1. `architecture_no_unit_branches`：脚本自检，扫描第 0 节列出的通用文件，兵种键判断次数 = 0（把 grep 规则写进检查，列出扫描到的文件和计数）。
  2. `ground_target_shapes`：圆 / 矩形 / 扇形三种形状的“点是否在区内”判定和距离收拢（不依赖连弩）。
  3. `statuses`：apply / has / until / 过期 / 窗口计数。
- 两条验证命令都退出码 0；盾矛卫 46 条内容不变（和重构前逐行 diff，给出 diff 结果）。

## 10. 允许 / 禁止

- 已授权：在 `voxel_spike/godot/scripts/` 内新建、移动、删除、重写脚本；改 `arena.gd`、`unit.gd`、`formation.gd`、`riding.gd`、`regiment.gd`、`regiment_behavior.gd`、各 `*_validate.gd` / `*_replay.gd` 里的引用路径；改 `run_*.bat`；改 `hud.gd` 的文本拼接。
- `regiment_fx.gd`：只允许把对 `host.shield_regiment`、`unit.shield_spear` 的引用换成数据字段 / 通用判断（例如“当前技能是 brace”“单位持盾”），不许改任何视觉参数和绘制代码。
- 禁止改：`units/*.py`、`voxkit.py`、`gear.py`、`tools/export_units.py`、`tools/reimport_units.sh`、`assets/*.glb`、`skill_fx.gd`、`shaders/skill_*.gdshader`、`fx_lab.gd`、`overhead_bars.gd`、`guard_hud.gd`、arena 里的 `ALLY_SPACING` / `contact_distance` / 武将与友军不碰撞那几行 / `hud.attach_world` 挂接。
- 不做任何特效样式（落点圈、弹道拖尾、命中火花都是 Claude 的）。
