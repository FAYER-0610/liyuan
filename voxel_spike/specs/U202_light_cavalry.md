# U202 牧民轻骑：实现规格（给 Sol）

> 设计来源：`docs/04_units/02_units_beimo.md` 第 2 节、`docs/05_formations_and_tactics/00_formations_catalog.md`、`docs/05_formations_and_tactics/03_tactical_skill_targeting.md`。  
> 架构铁律：严格遵守 `voxel_spike/godot/ARCHITECTURE.md`（按机制不按兵种、通用代码 0 兵种判断、兵种全部数据驱动）。  
> 美术资产已完成并导入：
> - 骑手：`units/light_cav.py` → `godot/assets/light_cav.glb`（标准部件 `footA/footB/body/armA/armB/head/face_*/weapon`，附带 `head_tie` 挂 `head`、`tassel` 挂 `weapon`，`weapon_tip = Vector3(0.0, 0.137, 0.575)`）
> - 坐骑：`units/steppe_pony.py` → `godot/assets/steppe_pony.glb` + `godot/assets/steppe_pony.json`（完全兼容 `horse.gd` 部件与挂点协议：`body/head/mane/tail/legFL/legFR/legBL/legBR`，`seat / rein / mane_pivot`）
> - 视觉预览：`out/u202/mounted_q45.png`、`out/u202/mounted_blade_q45.png`、`out/u202/saddle_hide_q45.png`、`out/u202/lineup_game_back.png`。
> - **视觉特效分工**：本规格**不做任何特效样式**（弧线地面笔触、沙尘浪、挂鞍风带、刀光、偏折火花、冲撞尘星全部由主控在 `regiment_fx.gd` / `combat_fx.gd` 完成），Sol 只负责实现玩法逻辑、AI、动画姿势、验证测试，并严格暴露第 8 节的只读状态与事件契约。

---

## 0. 总体与架构要求

1. **新增启动参数 `--regiment=light_cav`**（默认仍为 `shield_spear`）及启动脚本 `voxel_spike/godot/run_light_cav.bat`（参考 `run_crossbow.bat`，检查包含 `light_cav` 和 `steppe_pony` 在内的 `.glb` 导入）。
2. **零回归**：`shield_spear`（原有 46 条 `VALIDATED`）与 `crossbow` 的全部验证结果、行为、数值必须 100% 保持通过且无回退。
3. **可复用通用机制（禁止按兵种写死）**：
   - `scripts/regiments/mounted_regiment.gd`：通用骑兵兵团行为基类（后续弓骑、苍狼骑、铁浮屠、霜鬃重骑全部复用）。
   - `scripts/horse.gd`：参数化 `build(model_scene: PackedScene = MODEL, json_path: String = "res://assets/horse.json")`（保持无参默认完全兼容主角 `riding.gd`），并允许从 JSON/参数读取马身胶囊尺寸或缩放比例。
   - `scripts/formation.gd`：新增 `Shape.CHARGE_WEDGE`（`阵07` 冲锋楔阵）与骑兵/体型间距参数化支持（不写死兵种名，按兵团配置字典的 `formation_params` 读取间距/排数）。
   - `scripts/systems/ground_target.gd`：新增 `shape = &"curved_sweep"` 弧形掠切几何（支持 `A / D` 切弯向与调曲率、`block_probe = &"anti_cav"` 拒马/障碍截断预警，未来任何弧形技能均可复用）。
   - `scripts/skills/saddle_hide.gd`：通用“挂鞍潜驰 / 侧挂抗箭突防 + 翻身斩”机制脚本（全部数值从 `params` 读）。
   - `scripts/skills/curved_sweep.gd`：通用“沿预设弧线掠切 + 命中免粘滞脱出”机制脚本（全部数值从 `params` 读）。
   - `scripts/poses/cavalry_sabre_pose.gd`：武器原型 `&"cavalry_sabre"` 的骑乘姿势驱动（在 `unit.gd` 的 `POSES` 表注册）。
   - 通用文件（`unit.gd`、`arena.gd`、`hud.gd`、`formation.gd`、`riding.gd`、`horse.gd`、`regiment_fx.gd`、`combat_fx.gd`、`ground_target.gd`、`projectiles.gd`、`mounted_regiment.gd`）中不得出现 `"light_cav"` 或 `"steppe_pony"` 兵种键判断；同步把 `"light_cav"` / `"steppe_pony"` 加入 `architecture_no_unit_branches` 扫描清单。

---

## 1. 兵种数据（注册在 `scripts/data/units.gd`）

### 1.1 `UNITS["light_cav"]`
| 字段 | 值 |
|---|---|
| `model` | `preload("res://assets/light_cav.glb")` |
| `hp` | `130` |
| `guard` | `0.0` |
| `shot_guard` | `0.0` |
| `shield` | `false` |
| `archetype` | `&"cavalry_sabre"` |
| `walk` | `2.4`（被 `pinned` 钉足时压到此步行上限） |
| `run` | `6.6` |
| `weapon_tip` | `Vector3(0.0, 0.137, 0.575)` |
| `attack_durations` | `[0.46]`（单段马上掠砍，出伤点 `attack_release = 0.19`） |
| `combo` | `false` |

### 1.2 `REGIMENTS["light_cav"]`
| 字段 | 值 |
|---|---|
| `name` | `"牧民轻骑"` |
| `unit` | `"light_cav"` |
| `mount` | `{"model": preload("res://assets/steppe_pony.glb"), "json": "res://assets/steppe_pony.json", "capsule_radius": 0.40, "capsule_front": 0.66, "capsule_back": 0.42}` |
| `count` | `16` |
| `speed` | `6.6`（常速；冲锋/加速最高 `8.4`） |
| `shapes` | `[&"CHARGE_WEDGE", &"SKIRMISH"]`（仅 2 个阵型：`F1` 冲锋楔阵、`F2` 散兵阵，`F3` 无效，双击 `X` 只在二者间循环） |
| `formation_params` | `CHARGE_WEDGE`: 排宽 `[1, 3, 5, 7]`、列距 `1.5 m`、排距 `2.6 m`；`SKIRMISH`: 排宽 `[4, 4, 4, 4]`、间距 `2.8 m`、奇偶排错半格 |
| `behavior` | `"res://scripts/regiments/mounted_regiment.gd"` |

---

## 2. 骑兵底盘运动学、普攻与动量冲撞（`mounted_regiment.gd`）

每名骑兵各自持有一匹 `Horse` 节点（跟随其位置、朝向、步态、压弯 `bank`，死亡时马匹短暂减速溶解/隐藏，不留穿模尸体），并拥有独立轻量运动学态：`speed`、`yaw`、`turn_rate`、`bank`、`slash_side`、`mounted_slash_age`。

### 2.1 运动学规则
- **速度与转弯半径耦合**：
  - 低速（`≤ 2.5 m/s`）最大转向速率 `deg_to_rad(180.0)`；
  - 常速（`6.6 m/s`）最大转向速率 `deg_to_rad(120.0)`；
  - 冲刺/冲锋（`8.4 m/s`）最大转向速率 `deg_to_rad(95.0)`；
  - 随 `speed` 线性插值；大角误差（`> 110°`）时先顺滑减速至约 `2.8 m/s` 切弯再重新提速，绝不原地鬼畜抖动。
- **加减速惯性**：
  - 正常加速度 `accel = 6.6 / 0.85`（约 `0.85 s` 从 0 拉到 `6.6 m/s`，冲刺加速到 `8.4 m/s` 另需 ~`0.35 s`）；
  - **`阵07` 冲锋楔阵被动**：处于 `CHARGE_WEDGE`（含刚从楔阵发起的冲锋与行军）时，**加速时间 `-15%`**（即加速度 `× (1.0 / 0.85)`），且**冲锋撞击伤害 `+20%`**（`10 → 12`）。
- **骑兵间软让道**：
  - 己方骑兵间不互相撞停或弹飞；同队骑兵中心间距小于 `1.25 m` 时施加平滑的**侧向微让 + 后骑微调速**，保证 16 骑楔阵冲锋流畅紧凑；
  - 主角武将与己方骑兵保持零碰撞阻挡（沿用现有规则）。
- **状态兼容**：
  - 吃 `pinned`（如连弩【钉足连绊】）：速度立即压至 `walk_speed = 2.4 m/s`，不能冲刺/加速，立刻打断正在进行的【挂鞍潜驰】疾驰与【掠马夺缰】掠切；
  - 吃 `slowed`：速度乘以 `speed_factor`；
  - 吃 `charge_clearance`：在 `arena.gd` 的 `_move_unit` 软碰撞与 `_separate` 中，通过 `regiment.advance_clearance(unit, other)` 跳过对敌方步兵的碰撞减速阻挡（穿掠而不被粘死）。

### 2.2 普攻模组（行进掠砍 + 高速撞击）
1. **马上弯刀掠砍（行进中不停马出刀）**：
   - 射程 `2.2 m`，冷却 `0.85 s`（加轻微随机错峰 `0.25 s`），伤害 `12`，控制 `CombatControl.State.STAGGER_WEAK`。
   - 自动按目标相对马身的左右侧决定 `slash_side`（`+1` 左侧 / `-1` 右侧），行进中无需停马即可挥刀。
2. **高速动量撞击（自动触发）**：
   - 触发条件：骑兵当前速度 ≥ `5.5 m/s`、未受控、未被 `pinned`，马身胶囊扫到敌方单位（水平距 `≤ 0.85 m`，同一敌方目标每 `1.10 s` 最多吃一次单骑撞击）。
   - **对无盾或侧背暴露敌人**：造成 `10` 撞击伤（`阵07` 冲锋楔阵下 `+20%` → `12`）+ 沿行进方向偏外侧击退 `0.8 m`（`CombatControl.State.STAGGER_WEAK` + `push_override = 0.8`）。
   - **对正面举盾非拒马敌人**：扣盾格挡（走现有 `unit.damage` 格挡逻辑），不击飞，骑兵速度微降 `×0.88`。
   - **对正面【拒马】敌人（`spear_braced` 且迎面扇区）**：走通用拒马拦停规则（`brace.gd` 的 `intercept` 或敌方拒马检测）：骑兵当场刹停（`speed = 0`）并吃 `STAGGER` + `20` 穿刺伤；**若骑兵正处于【挂鞍潜驰】状态，额外受 `+20%` 穿刺伤（即 `24` 伤）**并立刻结束挂鞍状态！

---

## 3. 技能 `1`【挂鞍潜驰】（`scripts/skills/saddle_hide.gd` · 瞬发）

| 项 | 值 |
|---|---|
| 冷却 | `14.0 s`（从技能结束或全团离开潜驰态起算；若主动/全部完成翻身斩后开始计，或从启动起算——为与现有技能清晰一致，定为**技能结束进 `14.0 s` 冷却**，在验证里实测） |
| 前摇 `windup` | `0.30 s`（侧身翻挂至马腹一侧） |
| 潜驰 `hiding` | 最长 `4.50 s`，移速提至 `7.5 m/s`，期间禁止普攻 |
| 翻身斜削 `dismount_slash` | `0.25 s` 翻回马鞍顺势挥刀：马侧范围 `2.4 m`（左右及前侧扇区），伤害 `16` + **`CombatControl.State.STAGGER`（普通硬直）** |
| 霸体 | 无主动进攻霸体；仅在 `hiding` 态对**被减伤的正面/侧上方远程箭矢**定向免疫弱硬直 |

### 关键规则
1. **智能选侧挂腹**：每骑进入 `windup` 时，取最近敌方远程/敌方集群的相对左右侧，自动挂在**背向威胁的马腹另一侧**（`hide_side = +1` 挂左 / `-1` 挂右；无敌军时默认 `+1` 左侧）。
2. **定向抗箭（通用状态 `saddle_hide`）**：
   - 在 `unit.gd` / `projectiles.gd` 中通过通用状态 `statuses.has(&"saddle_hide")` 实现（零兵种判断）：
   - 凡是**非 `low`（非贴地）且非火器/钝击**的投射物（现有 `normal` 和 `rain` 均属于此；在 `PROJECTILES` 数据里用字段 `category: &"arrow"` 或沿用 `height_mode != &"low"` 判定），且来自骑手**正面或背对挂腹的侧上方**（即箭来向不是直接从挂腹露出的正侧面水平穿入，或者高抛下落段 `gravity > 0`），**伤害乘以 `0.30`（-70%，四舍五入至少 1）**，并且**免疫该次命中附带的 `STAGGER_WEAK`**（不免疫 `STAGGER` 及以上）。
   - **贴地箭（`height_mode == &"low"`，即连弩 `2`【钉足连绊】）**：无视 `saddle_hide` 减伤与免控，照常造成满额伤害、施加 `pinned` 并立即打断该骑的潜驰疾驰！
   - 投射物命中减伤侧时，在 `projectiles.hit_events` 中记录 `"deflected": true` 字段（供特效层画青墨偏折弹火花）。
3. **两种翻身斩触发方式（严格按已确认方案）**：
   - **单骑近距自动触发**：`hiding` 期间，某骑距任意存活敌方单位水平距离 `≤ 3.0 m` 时，**仅该骑自己**立刻转入 `0.25 s` 翻身上鞍斜削（命中马侧 `2.4 m` 内敌人，每敌至多吃 1 次该骑斜削，`16` 伤 + 普通硬直），随后该骑恢复正常骑战；其余未接敌的骑手继续保持 `hiding` 顶箭冲锋！
   - **玩家手动二段触发**：`hiding` 期间玩家**再次按 `1`**，所有仍处于 `hiding` 状态的骑手立刻同步执行 `0.25 s` 翻身上鞍斜削，随后技能结束进冷却。
   - **超时自然结束**：`hiding` 持续满 `4.5 s` 时，剩余仍在挂腹的骑手平滑 `0.25 s` 翻回马鞍（不触发强化斜削），技能结束进冷却。
4. **挂鞍撞拒马高风险惩罚**：骑手在 `windup` 或 `hiding` 期间正面撞上架好的拒马（`spear_braced`），立刻强制结束该骑挂鞍态，吃拒马拦停伤害 **× 1.20（额外 +20% 穿刺伤）** + `STAGGER`。

---

## 4. 技能 `2`【掠马夺缰】（`scripts/skills/curved_sweep.gd` · 交互瞄准 `curved_sweep`）

| 项 | 值 |
|---|---|
| 冷却 | `14.0 s`（掠切结束后算） |
| 触发速度门槛 | 任意速度都可按 `2` 进入瞄准；确认时若全团平均移速 ≥ `5.5 m/s` → 前摇 `0.20 s` 直接切入弧线；若 `< 5.5 m/s` → 先执行 `0.60 s` 助跑蓄速段拉升速度至 ≥ `6.6 m/s` 再切入弧线 |
| 掠切时长 | `3.0 s`（沿预设二次贝塞尔/圆弧轨道高速 `~7.8 m/s` 掠过，弧长约 `20~24 m`） |
| 掠砍宽度 | 马身左右各 `2.0 m`（总有效扫掠带宽 `4.0 m`） |
| 伤害与命中上限 | 每次技能对**同一名敌人最多命中 1 次**：`14` 斩击伤；无盾或侧背暴露敌人向**骑队行进切线外侧法向**击退 `1.2 m`（`CombatControl.State.STAGGER`，`push_override = 1.2`） |
| 脱出免粘滞 | 某骑在掠切中每成功掠中至少 1 名敌人，赋予该骑 `2.5 s` 通用状态 `charge_clearance`（无视敌兵碰撞减速，平滑脱出不陷人堆） |
| 霸体 | 无霸体（中途撞正面拒马或吃 `pinned` 立即打断该骑掠切） |

### 4.1 扩展通用 `ground_target.gd`：`shape = &"curved_sweep"`
- **参数**：
  ```gdscript
  "target": {
      "shape": &"curved_sweep",
      "size": Vector2(4.0, 22.0),   # x=总扫掠宽(左右各2m), y=标准弧长
      "min_range": 10.0,
      "max_range": 24.0,
      "rotatable": true,
      "curvature_range": Vector2(0.18, 0.55), "curvature_default": -0.32, "curvature_speed": 0.74, # 按住 A / D 连续调弯度，过零翻边
      "block_probe": &"anti_cav",
      "timeout": 8.0,
  }
  ```
- **交互**：
  - 点按 `2` 进入瞄准（不进冷却），复用通用抬高瞄准镜头 + `input_capture`。
  - 弧线起点 `origin` = 兵团质心（略沿当前朝向微前移），鼠标准星决定终点 `point`（按 `[min_range, max_range]` 收拢到场界内）。
  - 瞄准时按住 A / D 连续调整曲率输入，松开即停。跨零时只切换一次弯向。整段过程中 |曲率| 始终 ≥0.18，且从不为 0。A / D 由瞄准截获。
  - 用二次贝塞尔曲线 `B(t)`（起点 `P0`、横向偏移控制点 `P1 = mid + side * (chord * curvature)`、终点 `P2`）生成 `16` 段采样点 `curve_points: PackedVector3Array`，并对每个采样点做场界与巨石避让/合法性裁切，终点切线 `exit_heading = normalize(P2 - P1)`。
  - **反骑预警探针（`block_probe = &"anti_cav"`）**：沿 `curve_points` 采样检测是否存在敌方 `spear_braced` 单位的正面拦停区或不可逾越障碍；若检测到碰撞，记录 `blocked: bool = true`、`block_at: Vector3`、`block_index: int`（只做预警标红截断提示，**不禁止玩家强行确认**，玩家仍可改弯绕开或硬撞！）。
  - 对外 `selection()` 返回字典包含：`shape`, `origin`, `center`, `point`, `heading`, `exit_heading`, `size`, `curvature`, `curve_points`, `blocked`, `block_at`, `block_index`, `runup_needed`。
  - 右键 / `Esc` / 再按 `2` / `8 s` 超时无损取消；按 `1 / X / C / V / F1–F3` 先取消再执行新指令。

### 4.2 掠切执行与编队偏移
- 确认后进入 `runup`（仅低速时 `0.60 s`）→ `windup`（`0.20 s` 压低身姿举弯刀）→ `sweeping`（`3.0 s` 沿曲线推进）→ 结束后保持脱出朝向惯性滑行并恢复原指挥态（原 `FOLLOW`/`FREE`/`HOLD`）。
- 16 骑在确认瞬间各自锁定一个横向槽位偏移 `lateral_offset ∈ [-1.5, +1.5]` 与纵深队列错位 `t_lag ∈ [0.0, 0.22]`，保证整队像一把弯月刀阵列沿弧扫掠而不叠成同一个点。
- 掠砍判定：每帧对每个推进中的骑兵扫描马身左右 `2.0 m` 内的存活敌人，若该敌人尚未在本次技能的 `hit_enemies` 集合里，立即结算 `14` 伤；若敌人未举正面盾（`not presents_shot_shield` 且非正面格挡），计算**切线外侧法向**（若弧线向左弯则往外凸侧/行进外侧掀开，保证把人掀离轨道），施加 `1.2 m` 击退 + `STAGGER`；该骑立刻获得 `2.5 s` 的 `charge_clearance` 状态，并记录命中事件供特效层绘制刀光与冲击尘星。

---

## 5. 阵型（扩展 `formation.gd`）

| 键 | 阵型 | 站位 | 阵型被动 |
|---|---|---|---|
| `F1` | `阵07` 冲锋楔阵（`Shape.CHARGE_WEDGE`） | 4 排 `[1, 3, 5, 7]`（16 骑），列距 `1.5 m`，排距 `2.6 m`，减员时自动居中补尖 | 加速时间 `-15%`，冲锋撞击伤害 `+20%`（`10 → 12`），同队骑兵不互卡 |
| `F2` | `阵06` 散兵阵（`Shape.SKIRMISH`） | 4×4 棋盘错位，骑兵间距 `2.8 m`（由兵团 `formation_params` 读取，不破坏连弩的 `1.6 m`！） | 沿用 `formation.area_damage_multiplier = 0.60`（受范围/溅射伤 `-40%`） |

- `F3` 无效；`X` 放置模式、`A/D` 切阵型、双击 `X` 循环只在 `[CHARGE_WEDGE, SKIRMISH]` 之间切换，HUD 阵型栏只显示这 2 个选项。
- 骑兵到位容差：骑兵在 `mounted_regiment.gd` 中距槽位 ≤ `0.35 m` 且低速即可视为到位并平滑停稳，避免在 `SLOT_EPSILON = 0.08 m` 处反复倒车抽搐。

---

## 6. AI 行为（`mounted_regiment.gd`）

1. **`C` 跟随武将（`FOLLOW`）**：
   - 在武将身后保持 4×4 骑兵跟随编队（间距约 `1.6 m × 2.4 m`）；武将慢走时马匹小步跟进，武将骑马冲刺时骑兵自动提速至 `min(8.4, hero_speed * 1.25)` 追齐；
   - 路过敌人 `2.2 m` 内不停马顺手掠砍一刀，但绝不脱离武将追击。
2. **`F1 / F2 / X` 列阵（`MARCH` / `HOLD`）**：
   - 向新槽位进发（尤其是 `X` 拖到敌阵正面或背后）时，骑兵以高速冲锋态行军，沿途自然触发动量撞击 + 掠砍；距目标槽位 `< 2.5 m` 时平滑收缰停稳并转向槽位朝向；
   - 站定 `HOLD` 后严守槽位，敌人贴近 `2.4 m` 内微调挥刀防御，脱离 `0.5 s` 后转回阵型朝向。
   - **听话红线**：玩家下达 `X` 强冲或 `2` 技能弧线穿过正面拒马时，AI **必须严格服从路径**，绝不擅自拐弯替玩家规避失误。
3. **`V` 自由攻击（`FREE` · 循环掠袭四态微状态机）**：
   - 每骑独立运行：`APPROACH`（挑靶切入）→ `PASS_SLASH`（高速侧切掠砍）→ `DISENGAGE`（穿出敌身继续直冲 `4.5 m` 拉脱）→ `REFORM_TURN`（宽弧回转攒速，重新挑靶）。
   - **选靶权重**：优先远程/无盾/侧背暴露/残血目标，同时按 `MAX_ATTACKERS` 分流；对正在【拒马】（`spear_braced`）的敌人正面扇区给予强避让负权，主动绕侧翼或换软目标。
   - **切入点偏移**：瞄准目标身侧 `±1.2 m` 切线点而非圆心，保证不停马擦肩砍过。
   - **陷阵脱困兜底**：若某骑在 `FREE` 状态下因被围堵导致速度 `< 1.8 m/s` 持续 `≥ 0.6 s`，临时进入脱困行为——原地挥刀逼退并朝周围敌人密度最低的方向加速拉出，速度恢复 `> 4.0 m/s` 后回到正常循环掠袭。
   - **交战半径约束**：在兵团/武将周边 `18 m` 内索敌，不脱缰跑出战场。
   - **障碍前瞻**：对 `stage.obstacles` 巨石与场界做平滑侧绕，不顶墙卡死。

---

## 7. 姿势驱动（`scripts/poses/cavalry_sabre_pose.gd`）

在 `unit.gd` 的 `POSES` 查表注册 `&"cavalry_sabre": "res://scripts/poses/cavalry_sabre_pose.gd"`。动作包含：
1. **常规骑乘**：跨坐 `horse.seat_world()`，双腿外展贴紧鞍侧（不穿进马腹和袍摆），随马匹颠簸与压弯 `bank` 同步微晃，左手前伸握向 `horse.rein_world()`，右手斜提弯月马刀在马侧备战。
2. **左右行进掠砍**：按 `slash_side`（`+1` 左 / `-1` 右）甩开右臂画大弧挥砍，上身随刀势扭转，刀刃始终保持在地面以上且不穿马颈/自身躯干。
3. **【挂鞍潜驰】侧挂姿态**：`hide_weight (0..1)` 平滑把骑手整体向 `hide_side` 偏移并侧倾约 `65°` 贴靠马腹一侧，内侧手紧抓马鞍/马颈鬃毛，弯刀收贴马侧不触地；翻身斜削 `dismount_slash` 阶段 `0.25 s` 内干脆利落翻回马鞍并劈出斜斩弧。
4. **【掠马夺缰】压身掠切姿态**：上身前倾压低重心，右手持弯刀向扫掠外侧大幅平展横扫，命中瞬间抖刃收势。
5. **受控 & 死亡**：复用现有受控表现（在马上吃硬直/钉足后仰晃动；死亡时侧倾落马沉地，对应战马收缰停下并隐藏）。
6. **姿势安全自动检测**：全验证过程中，骑手武器 `weapon` 最低点始终在地面以上（`≥ 0.02 m`），骑手头与躯干不陷入马体内部（除合法跨坐贴合外无异常穿地）。

---

## 8. 给特效层暴露的只读状态与事件契约（Sol 不写特效样式）

主控后续将在 `regiment_fx.gd`、`combat_fx.gd` 与 `hoof_dust.gd` 上做全套北疆风沙+青墨视觉特效。请确保以下字段与事件稳定可读：

1. **骑兵兵团 `mounted_regiment.gd`**：
   - `skill_id: StringName`（`&"saddle_hide"` / `&"curved_sweep"` / `&""`）、`phase: StringName`（`&"windup"` / `&"hiding"` / `&"runup"` / `&"sweeping"` / `&""`）、`phase_age: float`
   - `zone: Dictionary`（`curved_sweep` 确认后保存完整弧线字典，包含 `shape: &"curved_sweep"`, `origin`, `point`, `heading`, `exit_heading`, `size`, `curvature`, `curve_points`, `blocked`, `block_at`, `runup_needed`, `progress: float (0..1)`；技能结束清空）
   - `mounts: Dictionary`（`Unit -> Horse` 映射，方便特效读取每匹马的 `hoof_contacts`、`global_position`、`basis`、`bank`、`speed`）
   - `rider_states: Dictionary`（`Unit -> Dictionary`，至少含 `speed: float`, `hide_weight: float`, `hide_side: float`, `sweeping: bool`, `slash_age: float`, `slash_side: float`, `ai_phase: StringName`）
   - 事件队列（各保留最近 `1.0 s`，附只增不减计数器 `*_total`）：
     - `slash_events: Array[Dictionary]` + `slash_total: int`：每次掠砍/翻身斩/掠马斩触发 `{position, direction, side, kind (&"normal" / &"saddle_slash" / &"sweep_slash"), time, unit}`
     - `impact_events: Array[Dictionary]` + `impact_total: int`：每次高速冲撞或掠马掀飞命中触发 `{position, direction, target, kind (&"ram" / &"sweep_knock" / &"brace_repel"), time}`
2. **落点瞄准 `ground_target.gd`**：
   - 既有字段全部保留，额外暴露 `origin: Vector3`、`exit_heading: Vector3`、`curvature: float`、`curve_points: PackedVector3Array`、`blocked: bool`、`block_at: Vector3`、`block_index: int`、`runup_needed: bool`。
3. **投射物与单位状态**：
   - `projectiles.hit_events` 新增可选字段 `deflected: bool`（命中 `saddle_hide` 减伤侧时为 `true`）。
   - `unit.statuses` 使用标准状态名：`&"saddle_hide"`、`&"charge_clearance"`、`&"pinned"`、`&"slowed"`。

---

## 9. 验证与展示要求（`--validate=1` & `--showcase`）

三条验证命令全部退出码 `0`：
```bash
tools/godot/Godot_v4.7.2-stable_win64_console.exe --path <godot> --audio-driver Dummy -- --validate=1 --output=<shield_json>
tools/godot/Godot_v4.7.2-stable_win64_console.exe --path <godot> --audio-driver Dummy -- --validate=1 --regiment=crossbow --output=<crossbow_json>
tools/godot/Godot_v4.7.2-stable_win64_console.exe --path <godot> --audio-driver Dummy -- --validate=1 --regiment=light_cav --output=<light_cav_json>
```

`cases_light_cav.gd` 至少输出以下实测 `VALIDATED` 条目（每条 `VALIDATED light_cav_...` 带实测数字）：
1. **`roster`**：16 骑生成、各挂载 `steppe_pony`、单骑 `130 HP`、格挡 `0`、常速 `6.6 m/s`、冲锋速 `8.4 m/s`。
2. **`formations`**：`F1` 冲锋楔阵 `[1, 3, 5, 7]` 列距 `1.5 m` / 排距 `2.6 m`、`F2` 散兵阵 `2.8 m` + 溅射系数 `0.60`、`F3` 无效、双击 `X` 回到 `F1`、HUD 仅显示 2 项；楔阵加速时间缩短 ~15%。
3. **`normal_and_ram`**：行进中不停马掠砍 `12` 伤 + 弱硬直；速度 ≥ `5.5 m/s` 撞击无盾敌人造成 `10` 伤（楔阵 `12` 伤）+ `0.8 m` 击退；低速 `< 5.5 m/s` 不触发冲撞；正面撞拒马被拦停吃 `20` 伤。
4. **`saddle_hide`**：
   - `0.3 s` 前摇后以 `7.5 m/s` 疾驰且禁止普攻；
   - 正面/高抛箭矢（`normal`/`rain`）仅受 `30%` 伤害（`-70%`）且免疫弱硬直，`deflected == true`；
   - 连弩贴地箭 `pin` 绕过挂鞍减伤，造成满额 `10` 伤 + 施加 `pinned` 并打断疾驰；
   - 单骑近距 `≤ 3.0 m` 独立自动触发 `0.25 s` 翻身斜削（`16` 伤 + 普通硬直），后排未接敌骑手仍保持挂鞍；
   - 二次按 `1` 全体剩余挂鞍骑手同步翻身斜削；
   - 挂鞍撞正面拒马额外受 `+20%` 穿刺伤（`24` 伤）并打断挂鞍；冷却 `14.0 s`。
5. **`curved_sweep_target`**：`ground_target` 的 `curved_sweep` 几何、按住 A/D 连续调弯度。从左弯一直按 D 到右弯，逐帧样本全程 |曲率| ≥0.18、恰好翻边一次、从不为 0。右键/`Esc`/再按 `2`/`8 s` 超时无损取消、`block_probe = &"anti_cav"` 对正面拒马输出 `blocked == true` 与准确截断点。
   - **`curved_sweep_hold_input`**：30/60/120 Hz 逐帧样本都是有限值，全程 |曲率| ≥0.18、恰好翻边一次、从不为 0。按住 D 0.30 s 后终值为 +0.262 ± 1e−4，松开后 12 帧漂移 ≤1e−5。60 Hz 轻点一次的变化为 0.01233 ± 1e−4。确认快照等于预览。
6. **`curved_sweep_exec`**：
   - 满速（≥ `5.5 m/s`）确认后 `0.2 s` 直接入弧；静止/低速确认先执行 `0.6 s` 助跑蓄速再入弧；
   - `3.0 s` 沿弧掠过，马身左右 `2.0 m` 内敌人每人最多挨 **1 刀**（`14` 伤）；无盾目标被向切线外侧法向击退 `1.2 m`；
   - 命中后该骑获得 `2.5 s` `charge_clearance` 状态，穿过敌群不发生碰撞粘滞停速；冷却 `14.0 s`。
7. **`free_ai_hit_and_run`**：按 `V` 后骑兵完成完整的 `APPROACH → PASS_SLASH → DISENGAGE → REFORM_TURN` 至少 2 轮循环，不原地站桩；优先挑选无盾/远程目标并绕开正面拒马扇区；陷阵低速测试可触发脱困拉出。
8. **`poses`**：全流程（骑乘、挥砍、挂鞍、翻身斩、掠切、受控、死亡）武器最低点始终离地 `≥ 0.02 m` 且无异常穿模。
9. **`architecture_no_unit_branches`**：扫描通用脚本（含 `mounted_regiment.gd`、`horse.gd`、`ground_target.gd`），`shield_spear` / `crossbow` / `light_cav` / `steppe_pony` 硬编码判断 = 0。
10. **`performance`**：16 骑（含 16 匹 `steppe_pony` 步态 IK）+ 26 敌混战场景与 `shield_spear` 对比平均帧时间 ≤ `shield_spear × 1.25 + 0.3 ms`。

同时给 `REGIMENTS["light_cav"]` 配置 `showcase` 剧本（展示：冲锋楔阵、散兵阵、挂鞍潜驰顶箭切入、翻身斜削、`curved_sweep` 弧线预览、掠马夺缰弧切脱出、`V` 自由循环掠袭），方便主控后续加完特效后直接出图和录屏审核。

---

## 10. 允许 / 禁止范围

- **允许修改 / 新建**：`voxel_spike/godot/scripts/` 下除特效与着色器外的逻辑脚本（`data/units.gd`、`horse.gd`、`formation.gd`、`unit.gd`、`arena.gd`、`hud.gd`、`systems/ground_target.gd`、`systems/projectiles.gd`、`regiments/mounted_regiment.gd`、`skills/saddle_hide.gd`、`skills/curved_sweep.gd`、`poses/cavalry_sabre_pose.gd`、`tests/cases_light_cav.gd`、`tests/cases_crossbow.gd`（仅追加架构扫描键）、`tests/showcase.gd`）、`godot/run_light_cav.bat`。
- **禁止修改**：`units/*.py`、`voxkit.py`、`gear.py`、`tools/export_units.py`、`tools/reimport_units.sh`、`assets/*.glb`、`assets/*.json`、`scripts/fx/*`（若仅需避免 `regiment_fx.gd` 对新 shape 报错可做 1 行安全判空，禁止写任何视觉绘制代码）、`shaders/*`、`overhead_bars.gd`、`guard_hud.gd`。

挂鞍偏折记录为 `deflected`，独立于盾牌挡箭反馈。偏折使用侧向弹光，格挡动作仅由真正的挡箭事件触发。
