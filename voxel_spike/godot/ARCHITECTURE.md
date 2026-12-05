# 《砾垣》Godot 代码架构约束

> 目标：27 个兵种、54 个技能做完以后，代码量随「机制」增长，而不是随「兵种」增长。
> 加一个新兵种 = 加一条数据 + 一个模型；只有出现**全新机制**时才写新代码，而且新代码要写成别的兵种也能用的系统。

## 1. 三条铁律

1. **不按兵种分文件，按机制分文件。** 不允许出现 `crossbow_xxx.gd`、`shield_spear_xxx.gd` 这种以兵种命名的系统文件。文件名描述机制：`projectiles.gd`、`ground_target.gd`、`ranged_regiment.gd`。
2. **通用代码里不出现兵种判断。** `unit.gd`、`arena.gd`、`hud.gd`、特效脚本里不许写 `if unit.crossbow`、`if key == "shield_spear"`。差异通过数据字段（武器原型、状态名、投射物种类）表达。
3. **兵种是数据。** 兵种的数值、阵型、普攻、技能参数都写在兵种注册表里；技能代码只读参数，不写死数值。

## 2. 分层

| 层 | 内容 | 例子 |
|---|---|---|
| 数据 | 单位 / 兵团 / 投射物注册表：模型、人数、属性、武器原型、阵型列表、普攻参数、技能（机制脚本 + 参数）、投射物特效参数 | `scripts/data/units.gd`（`UNITS` / `REGIMENTS` / `PROJECTILES`） |
| 系统（与兵种无关） | 投射物、状态效果、技能落点瞄准、输入截获、阵型、受控 | `scripts/systems/projectiles.gd`、`statuses.gd`、`ground_target.gd`、`input_capture.gd` |
| 兵团行为（按战斗方式） | 近战阵列、远程齐射；以后骑兵冲锋、器械 | `scripts/regiments/melee_regiment.gd`、`ranged_regiment.gd`（基类 `scripts/regiment_behavior.gd`）。远程普射按独立数流错峰并软分散目标 |
| 技能机制 | 一个文件一种可复用机制，参数来自数据 | `scripts/skills/fan_volley.gd`（扇面扫射）、`low_volley.gd`（贴地齐射）、`brace.gd`、`shield_advance.gd`，接口 `regiment_skill.gd` |
| 姿势 | 按武器原型，`unit.gd` 只查表 | `scripts/poses/spear_shield_pose.gd`、`crossbow_pose.gd` |
| 表现 | 按事件 / 状态 / 形状画特效，不按兵种；画具共用 | `scripts/fx/ink_canvas.gd`（几何条带与体素块画布）、`fx/regiment_fx.gd`（阵型箭头、技能落点圈、拒马 / 推进）、`fx/combat_fx.gd`（拖尾、命中、挡箭、插箭、状态标记） |
| 验证 | 一套共用测试工具 + 按兵种的测试用例 | `scripts/tests/harness.gd`、`cases_*.gd`、`showcase.gd`（展示步骤写在 `REGIMENTS[*].showcase`） |

## 3. 关键通用系统

- **投射物 `projectiles`**：所有会飞的东西（弩箭、弓箭、火箭、标枪、铳弹、炮弹）。种类是数据：速度、弧度（重力）、飞行高度、挡箭规则（`shield` 正面盾可挡 / `low` 贴地绕过站立盾、只被下蹲盾挡 / `none` 不可挡）、穿透数、命中后附加的状态。发出 `hit` / `expire` 事件（位置、目标、是否被挡、种类）。
- **挡箭受击反馈** 用 `PROJECTILES[*].on_block` 配置回盾延迟，由 `Unit.react_to_projectile_block()` 结算并发出 `shot_block_reacted`，`combat_fx` 绘制格挡 / 破盾特效，`overhead_bars` 读取单位状态绘制挡箭盾条。连弩普通弹 `normal` 也声明 `on_block`。
- **状态效果 `statuses`**：单位身上的限时状态用统一接口：`apply(name, duration, params)`、`has(name)`、`until(name)`。减速、钉足（禁跑）、命中计数阈值（N 秒内 M 次 → 触发受控）都用它。特效按状态名画标记。周期伤害调用 `apply_periodic_damage()`，首跳等一个间隔，到期刻仍结算。状态刷新保留跳相位和较高单跳伤害。独立减速来源由 `apply_min_speed_factor()` 合并，读取当前最低速度倍率。
- **技能瞄准 `ground_target`**：圆、矩形、扇形、曲线路径和 `unit_lock` 读取尺寸与射程配置。可旋转矩形相对团心到准星的方向按住连续积分，曲线路径连续调整弯度。单位锁定按准星最近敌兵吸附，携带连锁候选供 HUD 和特效预览，空点维持瞄准。生产数据用 `FUSE_PRIME_FILTER` 同时配置焦油引信的预演过滤和确认过滤。
- **持续地面危险区 `ground_hazards`**：弹体真实触地后按施放快照建立区域。用运动前后的脚点做线段扫掠并独立记录命中、受惊间隔。通过有界区域池与生命周期事件同步表现。`spawn_hazard.contact_status` 在有效接触并造成正伤害后，为仍存活的敌方单位添加限时状态。
- **标签伤害与链式迸溅**：`Unit.apply_tagged_damage()` 对分量应用标签倍率，再统一取整。范围接触和迸溅可读阵型倍率。投射物共享施放几何、源和接收者记录，延时迸溅由物理帧推进并发布事件。
- **远程普射排程**：满员名册按固定分层取个人装填系数，均值为 1。装填基准量化到物理 tick，射速查询仍以数据为准。下一截止从已排定的绝对截止累计，短暂阻塞不改变相位，超期只跳槽。
- **武器姿势原型**：`unit.gd` 里的姿势按武器原型分（`spear_shield`、`crossbow`，以后 `bow`、`sword_shield`、`polearm`、`two_hand`），同一原型的兵种共用。单位只带一个 `archetype` 字段。
- **兵团状态**：兵团当前在放哪个技能、处于哪个阶段，用通用的 `skill_id + phase + phase_age` 表示，不把所有兵种的阶段塞进一个大枚举。

| 技能机制 | 文件 | 共用行为 |
|---|---|---|
| 锁定连射 | `scripts/skills/locked_volley.gd` | 继承定区齐射时序，确认时冻结弹种，按距离排序射手、逐波抛射追踪目标 |

## 4. 新兵种检查清单

- [ ] 只在注册表里加了一条数据 + `units/<key>.py` 模型？
- [ ] 若有新机制：是否写成了别的兵种也能用的系统 / 技能机制？文件名是不是机制名？
- [ ] 通用文件里有没有新增兵种判断？（应为 0）
- [ ] 测试用例是否复用了共用测试工具？
- [ ] 新投射物 / 状态 / 落点形状的特效是否只加了数据（`PROJECTILES[*].fx`）或在共用特效模块里按类型加了一种画法？

> 旧的 `*_replay.gd`、`control_*.gd`、`mount_*.gd` 等还在 `scripts/` 根目录，碰到时再顺手归位。
