# U402 藤甲兵实装规格

版本对应 run `20261128t190841z-dc7a0ce6` 第 1 轮。兵团键为 `rattan_infantry`，试玩入口为 [run_rattan_infantry.bat](../godot/run_rattan_infantry.bat)。

## 1. 编制与定位

- **U402 藤甲兵**，`unit_key = rattan_infantry`，2★ · 25 统御 · 26 人，近战步兵，`behavior = res://scripts/regiments/melee_regiment.gd`。
- **定位一句话**。顶着箭雨快步贴脸、用漆盾卸下第一波围砍制造「失势」，再抱盾滚穿前排借势追斩的南疆防反轻兵。见火即溃。
- **克制**。克连弩营等弓弩远程（箭 ×0.55，翻滚中 ×0.25）、克高频普通斩击步兵（2 反震）。和盾矛卫均势。正面阻线不如盾矛卫（见 §3.3），要靠滚侧。被火箭手和火带强克（火 ×1.60，火断滚、火破姿）。被钝击重兵、commander 重击打乱阵脚（2 不免击退）。
## 2. 像素造型与配色

### 2.1 部件（`voxel_spike/units/rattan_infantry.py`，`build() -> voxkit.Model`）

体素 `U = 0.07 m`，`scale = 1.0`（不放大，避免冒充精英体型），脚底为原点。部件父子沿 `voxel_spike/units/__init__.py` 与 `shield_spear.py` 的写法。

| 部件 | 父节点 | 规格 |
|---|---|---|
| `footA / footB` | 根 | 草鞋（暗草棕）+ 浅麻交叉绑腿，足底 y=0，各约 0.14×0.21 m |
| `body` | 根 | 宽 ≤0.35 m、深 ≤0.28 m。胸背 1×1 棋盘格 `#68281D / #8E3B26` 编藤纹。深松林绿 `#264D36` 短裤与短甲裙。翠绿 `#6FD452` 斜肩带（左肩到右腰）。腰带深褐配暗铜扣。无外扩护肩。 |
| `armA / armB` | body | 肩枢轴横向约 ±0.175 m。肩顶贴身藤环，前臂漆藤护腕。 |
| `head` | body | 标准头，短黑发。三阶梯尖顶藤笠，最宽约 10 格（≤0.51 m 含笠），笠面 `#B88A44 / #875F27` 交替放射条，笠檐外圈 `#6FD452` 编边。后檐比前檐收窄约 0.8 格（翻滚不插后背）。 |
| `plume` | head | 笠顶两簇短羽，基部 `#6FD452`、羽尖 `#B5F279`，主羽约 2.8 格、副羽约 1.8 格。整体最高 1.12～1.19 m。 |
| `face_open / face_tight / face_happy` | head | 沿用标准三表情薄片。 |
| `shield` | armA | 同心圆藤盾，外径 0.58±0.02 m、厚 0.07±0.02 m。外圈 `#264D36`/`#6FD452` 藤箍 → 中环 `#8E3B26` 与 `#B88A44` 交错 → 中心 1 格高暗铜漆脐 `#C8923B`（高光 `#F2CF6B`）。漆脐是 2 的盾光与反震环的发射锚点。握点与盾心投影偏差 ≤0.04 m。 |
| `weapon` | armB | 苗刀全长 1.05±0.02 m，枢轴在右手握点，柄尾约 −0.14 m，刃尖朝局部 +Z。刃 `#E8EEF5`，刀背 `#6D7684`，暗铜小镡，深藤缠柄。 |
| `tassel` | weapon | 刀首明黄 `#E8C547` 刀穗，长 ≤1.6 格（**禁止红色**）。 |

- 所有外壳描边 `#1B120E`。全硬边像素块，无渐变。
- `UNITS.rattan_infantry.weapon_tip`。设计值 `Vector3(0.035, 0.035, 0.910)`，以导出后实测刃尖为准，误差 ≤0.01 m。近战不设 `muzzle`。
- 关键姿势的轮廓目标。
  - **翻滚低姿**。躯干前卷成团。盾横扣胸前上方，设计间隙目标 0.06 m。刀刃朝外、刀尖斜指后上方贴右肋外侧，**禁止刀尖向下或横贯胸腹**。
  - **落地撩斩**。右脚前踏，右臂从右后低位向左前上斜撩，盾外摆，轮廓“缩团 → 斜展”。
  - **斜盾架势**。侧弓步、身体右转约 25°，盾向左前斜切 40°～45° 立于胸腹前，漆脐正对前方。刀反收右腰后侧。反震时盾面回弹约 0.08 m 后归位。
- 机测阈值（硬门槛）。所有姿势和过渡里武器、盾离地 ≥0.02 m，离胸腹 ≥0.015 m（各自握手允许接触）。

### 2.2 色板（HEX）

| 用途 | HEX |
|---|---|
| 甲主色暗 / 亮 | `#68281D` / `#8E3B26` |
| 藤笠、盾中环 | `#B88A44`（暗纹 `#875F27`） |
| 下装 | `#264D36` |
| 兵种高光（羽、笠边、肩带、盾箍） | `#6FD452`（羽尖 `#B5F279`） |
| 刃 / 刀穗 | `#E8EEF5` / `#E8C547` |
| 漆脐 | `#C8923B` / `#F2CF6B` |
| 描边 | `#1B120E` |

## 3. 单位与普攻数值

### 3.1 UNITS.rattan_infantry

```
"rattan_infantry": {"model": preload("res://assets/rattan_infantry.glb"), "hp": 105,
  "guard": 20.0, "shot_guard": 20.0, "shield": true, "passive_guard": true, "tight_formation": false,
  "archetype": &"blade_shield", "walk": 1.65, "run": 3.80,
  "attack_durations": [0.38], "attack_release": 0.18, "combo": false, "strike_epsilon": 0.000001,
  "weapon_tip": Vector3(0.035, 0.035, 0.910),   # 以导出实测为准
  "damage_taken_by_tag": {&"arrow": 0.55, &"slash": 0.85, &"fire": 1.60},
  "verify_rig": true, "verify_shield_joint": true}
```

### 3.2 REGIMENTS.rattan_infantry（骨架）

- `name "藤甲兵"`、`unit "rattan_infantry"`、`stars 2`、`command_cost 25`、`count 26`、`speed 3.80`、`shapes [&"SKIRMISH", &"LINE", &"SQUARE"]`（F1/F2/F3）、`behavior` = melee_regiment、`validation = "res://scripts/tests/cases_rattan_infantry.gd"`、`validation_output = "res://../evidence/u402/rattan_infantry.json"`、`skills`（§4、§5）、`showcase`（§13）。
- `formation_params`。F1 rows `[7,6,7,6]` spacing 1.15 depth 0.98 staggered。F2 rows `[26]` spacing 0.74 depth 1.00。F3 rows `[7,6,7,6]` spacing 0.76 depth 0.76。FOLLOW rows `[7,6,7,6]` spacing 0.92 depth 0.82 behind 2.95。只调参，不新增阵型几何。
- `attack`。

| 字段 | 值 | 说明 |
|---|---|---|
| `damage` / `damage_tag` | 7 / `&"slash"` | |
| `control` | `STAGGER_WEAK` | |
| `normal_reach` / `formation_reach` | 1.52 / 1.62 m | 实际出刀仍查 1.52 |
| `thrust_half_angle` / `formation_half_angle` | 55° / 60° | |
| `turn_rate` / `return_delay` / `scan_interval` | 14.0 / 0.32 / 0.10 | |
| `free_radius` / `chase` / `chase_stop` / `follow_speed_factor` | 18.0 / 3.45 / 1.18 / 1.15 | |
| `melee_guard_cost` | 15.0 | 缺省时回退 `CombatControl.GUARD_COST[hit]` |
| `melee_guard_recovery_delay` | 2.10 s | 只延长不缩短。缺省回退 `GUARD_REGEN_DELAY 1.5` |
| `guard_pressure` / `guard_pressure_range` | true / 2.35 m | 防守方资料决定举盾时长 |
| `melee_stagger` | `{first_swing_spread: 0.75, cadence_spread: 0.10, swing_jitter: 0.07, target_spread_cost: 0.30, seed: 402, cycle: 0.90}` | 见 §3.4 |

- `UNITS.commander` 增 `"pressure_guard_hold": 7.75` 和 `"roll_solid": true`（翻滚穿行不豁免守将）。`AI_DEFAULT` 增 `"damage_tag": &"slash"`。`commander.ai` 增 `"damage_tag": &"blunt"`。这三项对没声明对应倍率或 `guard_pressure` 的一方没有任何作用。

### 3.3 推导与横向对照

| 兵团 | ★/统御/人 | HP / 近盾 / 箭盾 | 团速 | 团 HP/统御 | 理论每统御普攻 DPS |
|---|---|---|---|---|---|
| 藤甲兵 | 2/25/26 | 105/20/20 | 3.80 | 109.2 | 8.09（26×7/0.90/25） |
| 盾矛卫 | 3/45/24 | 135/40/40 | 3.65 | 72.0 | 3.37 |
| 连弩营 | 3/40/22 | 95/0/0 | 3.50 | 52.3 | 4.62 |
| 火箭手 | 2/35/24 | 90/0/0 | 3.50 | 61.7 | 2.06（直击） |
| 牧民轻骑 | 2/30/16 | 130/0/0 | 6.60 | 69.3 | 6.56 |

- 起刀周期 0.90 s，对比盾矛卫约 1.265 s（0.37 动作 + 0.66 + 0.47/2），快约 1.41 倍，满足“明显快于盾矛卫”。Neon 建议的 0.58 s 会让每统御 DPS 到 12.6，压过所有已落地兵团，不采用。
- **近战斩击 ×0.85 与盾矛卫抗线对比**（口径。单兵、固定正面、每 0.90 s 一刀 wall_guard 弱硬直 4 伤、第一刀 t=0、基础盾每挡扣 10、间隙内不回盾）。藤甲兵 2 挡 + 35 次实伤（每次 3）≈ 32.4 s。盾矛卫普通站姿 4 挡 + 34 次实伤（每次 4）≈ 33.3 s。盾矛卫拒马正面每包 `round(4×0.30)=1`，约 120.6 s 且能拦截冲锋。结论。藤甲兵被动正面抗线略逊于盾矛卫普通站姿，远逊于拒马。它的强近战防御只在 2 的 3.5 s 窗口里。若改 ×0.55，4 伤降到 2，需 53 次实伤，会越过盾矛卫，所以不取。取整效应为对 4 伤实效 −25%。
- **箭与火**。20 原伤无权重连弩弹 → 11。20 普通斩 → 17。20 纯火 → 32。火箭手 9 伤混合弹（穿刺 5 + 火 4）。`round(5×0.55 + 4×1.60) = 9`。翻滚窗口内 `round(5×0.25 + 4×1.60) = 8`。灼烧每跳 3→5，火带 10→16，爆燃溅射灼烧 4→6。纯箭有效生命 105/0.55≈191，纯火 105/1.60≈66。
- **近战破盾推导**（commander 126 HP、近盾 120）。每刀削 15，间隙 ≤2.10 s 不回盾。盾序列 120→…→15→0，**第 8 刀被挡并破盾**，第 9 次接触起才掉血。无盾 18 刀击杀，有盾最少 26 次接触。固定三人贴战、名义错位 0/0.225/0.450 s。约 3.33 次接触/s，首破约 2.21 s。接敌口径 T35 无盾约 1.80 s、有盾约 4.05 s，比值约 2.25（门槛 ≥1.30）。单人相同假设首破约 6.48 s。wall_guard 近盾 0，60 HP，**9 刀击杀**。
- 2.10 s 回盾延迟的理由。单人周期 0.90 s，乘抖动上界 1.07×1.10 后约 1.06 s。三人里偶发一人被挤开会出现约 2 s 断档，2.10 s 吸收这类断档，又不至于让盾永远回不来（停手 2.1 s 后 25/s，4.8 s 回满）。

### 3.4 普攻错峰（§1.7 近战版）

- 新逻辑只在 `attack.melee_stagger` 存在时启用。缺省时 `_attack_unit()` 原样走 `ai_delay = attack_delay + fposmod(unit.clock, attack_variation)`（`melee_regiment.gd:290`），盾矛卫逐帧不变。
- 排程。首刀窗口 0～0.675 s（`first_swing_spread × cycle`），26 层相位按名册序号经种子置换。个人周期系数 0.90～1.10（分层，均值 1），每周期再乘 0.93～1.07（确定性随机，种子 + 名册序号 + 周期序号）。绝对截止按 60 Hz tick 消费。被短暂阻挡时保留截止，过期整周期跳到下一个未来槽，单帧每人最多一刀。F/X/V 变更保留相位。只有真实新接触或完整重入才重播首刀窗口。
- 软分散选靶。每名已订同一靶的友军加 0.30 m 代价。保留 `MAX_ATTACKERS = 3`。
- 门槛。同一物理帧开刀人数 ≤5/26。任意 0.10 s 窗口 ≤9/26。首刀跨度 ≥0.45 s。起刀总速率与 26/0.90 = 28.89/s 偏差 ≤8%。两个种子各跑。
- 普攻**没有**任何授予、刷新或消费「失势」的入口。

## 4. 技能 1【翻藤滚进】· `scripts/skills/roll_assault.gd`

`{"slot": 1, "id": &"roll_assault", "name": "翻藤滚进", "mechanic": "res://scripts/skills/roll_assault.gd", "params": {...}}`

| 参数 | 值 |
|---|---|
| `target` | `{shape: &"rect", size: Vector2(7.20, 3.40)（横宽×纵深）, min_range: 2.50, max_range: 7.00, rotatable: true, rotation_speed: deg_to_rad(120.0), timeout: 8.0, highlight_filter: {any_status: [&"off_balance"]}, highlight_label: "可追斩失势", preview_style: &"roll_landing"}` |
| `cooldown / windup / march_lead_max` | 14.00 / 0.20 / 0.35 s |
| `roll_speed / roll_time_min / roll_time_max / roll_distance_max` | 6.25 m/s / 0.48 / 1.44 s / 9.00 m |
| `phase_index_count / phase_gap / steer_rate` | 4 批 / 0.05 s / 18.0 rad/s |
| `slot_grid / slot_spacing / slot_margin / arrival_radius` | (9,4) / 0.80 / 0.40 / 0.18 m |
| `pass_margin_start / pass_margin_end / settle / land_release` | 0.05 / 0.12 / 0.10 / 0.12 s |
| `enemy_clearance / brace_probe / march_cut_in_radius` | 0.86 m / `{reach: 1.00, cone: deg_to_rad(40)}` / 0.60 m |
| `dodge_arrow_total / dodge_half_angle / dodge_hit_cutoff` | 0.25 / 70° / `STAGGER_WEAK` |
| `slash_reach / slash_half_angle / damage / damage_tag / control / melee_guard_cost` | 1.75 m / 62° / 10 / `&"slash"` / `STAGGER_WEAK` / 14 |
| `consume_status / chase_multiplier / chase_control / chase_push / chase_guard_cost` | `&"off_balance"` / 1.50（=15 伤）/ `STAGGER` / 0.60 m / 28 |
| `interrupt_by / finish_to_free` | `[&"c"]` / `true` |

**交互（§1.5）**。rect 框，**按住 A/D 连续旋转 120°/s，松开即停，帧率无关**，轻点由现有 `note_steer_press()` 保底至少一个渲染帧的转动（≥0.02 rad）。左键确认（输入截获，主角不挥刀）。右键、Esc、再按 1、8 s 超时都无损取消（不进冷却）。瞄准时镜头自动抬高（arena 通用）。框内带「失势」的敌人高亮，HUD 显示“可追斩失势 N”。**架势中按 1 进预览，架势不掉、继续计时**。

**状态机**。兵团 `rolling_assault`。单兵 `windup → roll → settle → slash → free`。
- 确认时。快照矩形。在框内铺 9×4 网格（中心距 0.80 m），剔除场外、岩石、拒马等不可站点。按存活名册固定顺序做确定性有界最小代价分配（先让最多人有可达槽，再按距离平方，平手按槽号）。不能用 `Formation.assign_indices()`（只接受等量槽）。**一个合法槽都没有则拒绝施放、不进冷却**。
- 4 批按名册分层，批间 0.05 s。单兵最慢 0.35+0.15+1.44+0.10+0.12 = 2.16 s（机测上限 2.20 s）。名义前移 7.00 m 约 1.12 s。
- **穿行窗口**。只在 roll 段第 0.05 s 起到该兵排定结束前 0.12 s，经接触许可钩子在 `Arena._move_unit()` 与 `_separate()` 同时生效。只豁免对向普通步兵敌体和同次施放中同处窗口的友兵。**不豁免**正面拒马（`brace_faces()`）、骑乘体、`profile.roll_solid == true` 的单位（`UNITS.commander` 设 `"roll_solid": true`）、岩石和场地边界。窗口外恢复硬分离。
- **落地**。`slash` 前在半径 1.75 m、半角 62° 的前向扇面与选区交集里选靶，评分“已挂失势优先 → 距离 → 已选人数 0.30 m/人 → 名册序号”。目标在接触结算前带 `off_balance` → **借势追斩**。15 伤、`STAGGER`、位移 ≤0.60 m、削盾 28，并 `remove(&"off_balance")` 及其同源减速。否则普通撩斩 10 伤、弱硬直、削盾 14。被盾挡下也算有效接触（也会消费失势）。**每个活敌每次施放最多一次有效接触**（撩斩与追斩共用去重表）。没有候选也播落地斩动作。
- **收尾（§1.2）**。每名单兵完成落地斩的**同一物理 tick** 标记为 FREE 并预选靶，下一 tick 起走自由攻击。不等后排、不折返旧 X 点。最后一人自然完成后兵团进 FREE（`complete()`）。
- **打断（§1.1，A 类）**。
  - X / F1～F3。监听 `formation.order_number`，≤1 tick 内按新中心/朝向重定向矩形（超过剩余路程时夹取），重分槽，已用掉的里程和时间上限冻结，不重复补预算。不丢施放状态。
  - V。不加 `order_number`，看 `formation.state`。≤1 tick 进自由意图，未落地者仍按槽完成翻滚再转 V。
  - C。经 `set_unformed(FOLLOW)` 的技能钩子立即 `interrupt → finish`，当帧撤掉穿行、闪避倍率和待发刀。冷却照走，不自动进 V。
  - **先 X 后 1**。X 槽在前方 ≤0.60 m 或切入路线已清晰时直接转入翻滚，不许在 X 点刹停（允许合计 ≤1 物理 tick 的零速）。
- **单兵外因中止**。被 `pinned`、受到超过弱硬直的控制、撞拒马、**受敌方正火伤（`apply_tagged_damage` 后 `hp_loss > 0` 且 fire 分量 > 0）、脚点移动段扫过敌方火带**（`GroundHazards.crosses_tagged_zone(from, to, target_team, &"fire", now)` 只读查询，读 `active_zones`），同 tick 退出 roll / 待发，清自己的穿行与闪避倍率，播焦炭碎块。伤害与灼烧只由原 `GroundHazards.step` / 原 DOT 结算，不重复。友军火不打断。
- 2 仍有在途单兵时不能起 1 的施放（预览可以），反之见 §5。

## 5. 技能 2【漆盾卸力】· `scripts/skills/parry_stance.gd`

`{"slot": 2, "id": &"parry_stance", "name": "漆盾卸力", "mechanic": "res://scripts/skills/parry_stance.gd", "params": {...}}`

| 参数 | 值 |
|---|---|
| `cooldown / windup / duration / exit` | 16.00 / 0.25 / 3.50（生效态）/ 0.20 s |
| `movement_speed / turn_rate / front_half_angle / reaction_radius` | 2.10 m/s / 12.0 rad/s / 80° / 2.05 m |
| `chip_factor / immune_control_max / heavy_passthrough` | 0.20 / `STAGGER_WEAK` / true |
| `reflect_damage / reflect_control / reflect_push / melee_guard_cost` | 7 / `STAGGER` / 0.25 m / 12 |
| `reflect_rehit / status / status_duration / status_speed_factor` | 1.50 s / `&"off_balance"` / 4.50 s / 0.85 |
| `interrupt_by / finish_to_free` | `[]`（C 类统一走 `after_standing()`）/ `false` |

- **交互**。无瞄准，按 2 即起势并开始冷却。再按 2 主动收盾（走 0.20 s exit）。
- **状态机**。`windup(0.25) → guarding(≤3.50) → recover(0.20) → finish`。全程停本团普攻。可按 2.10 m/s 修正原槽、朝最近威胁转向。FREE 且无敌时原地守势。
- **打断（§1.1，C 类）**。X / V / C / F1～F3 走 `after_standing()`，延后 0.20 s 收盾后只执行**最后一条**有效命令，不重置冷却。`finish_to_free: false`，自然结束保持原阵型与原指令。
- **与 1 交接**。架势中按 1 → 预览，守势继续计时。取消预览不影响守势与冷却。确认 1 且**分槽成功**后，通过新交接接口立即释放卸力（跳过 0.20 s exit），同一连续动作混合进入 1 的 windup。任一时刻不许同时持有两种防御窗口。分槽失败则架势与两个计时照常。若 2 在瞄准中自然到期，照常可确认 1。2 已有待执行的收盾命令时，1 的确认等该命令落地（≤0.20 s）。
- **正面来刀结算**（在常规 passive guard 分支**之前**拦截，只对 `guarding` 中、活着、可动的单兵）。
  - 判定。单位正向与指向来袭者的水平夹角 ≤80°（含边界），来源是存活敌方近战且距离 ≤2.05 m。
  - **普通斩击**（`damage_tag == slash` 且控制 ≤ `STAGGER_WEAK`）。伤害 = 原伤 × 常驻倍率（0.85）× 0.20，正伤保底 1（wall_guard 4 伤 → 1）。**不扣自身近盾**。正面过滤弱硬直。同一攻击者若在 1.50 s 反震冷却外 → 排一次反震。冷却内仍吃 chip，记 `absorbed` 而不是 parry。
  - **钝击 / 重硬直 / 击退及以上**（如 commander）。原伤、原控制照常结算（commander 第三刀真实 KNOCKBACK 的位移和计时保留），但正面捕获时**照样准入一次反震**。
  - 侧背、箭、DOT 绕过卸力。
  - **受敌方正火伤**。该单兵同 tick 破姿（本次施放内不再恢复），播焦炭碎块，可给一次弱硬直（已有更强控制优先）。其他未着火友军保持架势。
- **反震**。在敌军出伤循环之后同 tick 按命中次序提交（避免递归），源为藤甲兵，带 `allow_parry = false`（防止双方架势无限互弹）。对攻击者 7 伤、`STAGGER`、推 0.25 m、削盾 12，并授予「失势」。反震被攻击者的盾挡下也算一次反震事件，照样授予「失势」。**每次准入的反震 = 一条 `parry` 事件**，两者计数必须相等。
- **反震频率上界**。同一敌人 1.50 s 门控，N 名围攻者长期上界 N/1.50 次/s。N=3 时 3.5 s 内 ≤9 次。N=26 突发同帧最多 26、长期上界 17.3/s、3.5 s 窗口 ≤78 次。只在合法来袭时写一条有界记录，不逐兵扫敌。

## 6. 「失势」`off_balance`

- **唯一授予源**。`parry_stance` 的反震结算，`Statuses.apply(&"off_balance", 4.50)` + `apply_min_speed_factor(&"off_balance", 4.50, 0.85)`。刷新取最近时长，不叠层。
- **唯一消费源**。`roll_assault` 的有效接触（含被盾挡）。`remove(&"off_balance")` + 新增 `Statuses.remove_min_speed_factor(source)`（只删同源，保留其他来源减速）。
- 普攻、撩斩（目标无状态时）、其他技能都不授予、不刷新。状态在瞄准和施放期间照常走时。
- 4.50 s 的理由。开 2 吃第一波（≈0.5～1 s）+ 按 1 调框（≈1～1.5 s）+ 翻滚到位（≈1.2～1.5 s）≈ 2.7～4.0 s，留约 0.5 s 余量。

## 7. 技能 1 / 技能 2 区分对照表（制作兵团攻略 §1.8）

| 维度 | 1【翻藤滚进】 | 2【漆盾卸力】 | 不同？ |
|---|---|---|---|
| 战术目的 | 位移突进。顶箭贴脸、滚穿前排切侧后、兑现「失势」 | 增益自保 + 控场。正面短时防反，给敌方前排挂「失势」 | 是 |
| 生效时序 | 确认后分批延迟落地，落地出刀。分批转 V | 按键即起势，持续姿态，被正面近战打到才触发（条件触发） | 是 |
| 瞄准与交互 | 可旋转矩形，按住 A/D，左键确认 | 无需瞄准，再按 2 收盾 | 是 |
| 作用对象 | 地面落点槽 + 落地扇面内的敌人（优先已带「失势」者） | 己方单位的正面 + 实际出刀的攻击者 | 是 |
| 敌人反制 | 撤出框、火带封路断滚、正面拒马硬拦 | 停手等它结束、绕侧背、用火破姿、钝击重击砸退 | 是 |

5/5 维不同，含战术目的。

- **什么时候按 1、什么时候按 2**。要顶着箭冲上去、滚穿敌阵切侧后、或收割头顶有品红断盾的敌人时按 1。敌人正要迎面围砍、或要硬接敌将重击时按 2。
- **单放价值**。单放 1 能顶箭雨贴脸连弩营，或滚穿前排打乱阵型。单放 2 在被 wall_guard 围砍时大幅降低战损并反震打断节奏。
- **第三种打法「卸反穿杀」**。按 2 接下第一轮围砍，前排挂满「失势」→ 架势中直接按 1，按住 A/D 把框斜切套住这些目标并把落点拉向侧后 → 左键确认，全团收盾滚出，落地成片追斩并分批转 V。收益（口径。同 6 名近盾 0 的 wall_guard、同落点、全命中）。只放 1 为 6×10 = 60 HP、0 次追斩。先 2 后 1 为 6×(7+15) = 132 HP、6 次追斩。实战验收。至少 4 名被 2 标记的敌人被追斩，组合比单放 1 对同组靶总伤多 ≥48。

## 8. 近战破格挡与格挡受击反馈（§1.9 近战版，通用）

- **数据**。attack 可选 `melee_guard_cost`、`melee_guard_recovery_delay`、`guard_pressure`、`guard_pressure_range`。技能接触同样可带 `melee_guard_cost`。全部缺省时 `_spend_guard()` 的耗盾与回盾延迟与现在逐字一致。回盾。按“上次击盾时刻 + max(GUARD_REGEN_DELAY, 声明延迟)”求截止。`GUARD_BREAK` 期间仍不回盾，退出回半盾，速率 25/s 不变。
- **守将举盾**。新建 `Unit.try_melee_pressure_guard(source: Unit, max_range: float)`。条件。攻击方 `guard_pressure == true`、目标 `guard_ai`、能行动、未举盾、`guard_value > 0`、来源在正面且 ≤`max_range`、目标数据有 `pressure_guard_hold`。满足则复用 `_equip_commander_shield()`，`guard_pressed = true`、`action = Action.GUARD`、举盾持续 `pressure_guard_hold`（7.75 s）。已举盾时不刷新。不强转朝向。不取消正在挥出的重击。破盾、失去正面、受控、超时按现有规则落盾。每靶每物理帧最多检查一次，在近战索敌/起刀前调用。原 `try_commander_guard()`（主角入口、50% 判定）不改。默认战场的守将由实际攻击压力触发举盾。
- **伤害上下文**。`Unit.damage()` 尾部加可选 `context: Dictionary = {}`（来源、`damage_tag`、origin、cast_id、`melee_guard_cost`、`allow_parry`）。只有目标带生效的标签倍率或激活了来袭拦截时才走扩展结算。否则走旧中性路径（含拒马 `roundi(amount * 0.30)` 的舍入）。`apply_tagged_damage()` 加可选命中上下文，最后一次 `roundi`、正伤保底 1，只读正伤通知（`tags / source_team / hp_loss / direction / time`），供火断滚/破姿用，回调里不许再造火伤。
- **箭类别减伤**。在 `projectiles.gd` 最后定伤处，对 `category == &"arrow"` 的无权重弹按 `damage_taken_by_tag[&"arrow"]` 结算。带权重弹只给 `pierce` 分量乘 arrow 因子，元素分量按各自标签。挡箭成功直伤 0、不进抗性和火通知。`saddle_arrow_multiplier()` 与 `multiplier < 1` 取消弱硬直的旧判定只认原 saddle 乘子，新常驻抗性不进入该判定。所有弹现有 `guard_cost / on_block` 原值不动。
- **事件**（新建，环形缓冲 256 + 单调计数）。`{seq, frame, time, kind, attacker, defender, position, direction, guard_before, guard_after, hp_loss, blocked, cast_id, origin}`。`kind ∈ {block, break, parry, hit}`。`origin ∈ {basic, slash, chase, reflect, …}`。每次击盾（含打空盾的最后一刀）只发一次 `block` 或 `break`（`blocked = true, hp_loss = 0`）。`parry` 不计入 blocked。新入口 `Unit.react_to_melee_contact(event)` 驱动盾面回缩、短顿步（参照远程 block。0.15 s、速度 45%）、break 硬直与垂盾。不调用挡箭接口，不污染箭盾事件。主角原有 `hud.announce("BLOCK")` 保留。
- **反馈表现**（`fx/combat_fx.gd`，按 kind 画，不按兵种）。每渲染帧在 `_process()` 合批一次。同目标同类 0.12 s 内合并为一次可见动作，优先级 `break > parry > block`（数据仍各记一笔）。每渲染帧活动标记 ≤26。满员逻辑溢出 0。
  - **block**。盾面接触点斜交 × 形钢白金双刃星芒（区别远程正交 + 字星芒），描边 `#0D1117`、主体 `#F2F6FA`、尖端 `#FFE484`、芯 `#FFFFFF`，0.12 s 阶梯缩小，4～5 粒火星方块。默认镜头 ≥22 px。
  - **break**。青白锯齿 8 段断环，描边 `#0B1626`、主体 `#7CE8FF`、芯 `#FFFFFF`，0.24～0.30 s 扩放（0.26 → 0.62 m），6～8 块盾屑 + 8 粒火花。≥28 px。显著程度和时长都高于 block。
  - **parry**。盾脐向来袭方向外炸琥珀金八角尖齿环，描边 `#2B0E0A`、主环 `#F2B632`、内弧 `#C83E2B`、爆心 `#FFF7D6`，0.26 s（0.22 → 0.58 m），6 粒反溅方块。≥26 px。
  - **掉血受击**保持现有样式（闪白 + 血条 ghost），没有描边大几何，一眼分开。
  - 全部描边 ≥2 px，主体对描边亮度比 ≥3.0。阶梯式淡出，禁止柔光模糊。

## 9. 技能与状态特效（像素风）

表现按样式、相位、状态和事件数据驱动，`regiment_fx.gd` 与 `combat_fx.gd` 只读逻辑发布的相位与事件。

| 项 | 形状 | 主色 HEX | 动态 | 尺寸 |
|---|---|---|---|---|
| 1 预览框 `roll_landing` | 四角粗折角 + 像素虚线边 + 框内斜格栅 + 3 段前进箭纹 + 团心引导虚线 | 边/箭 `#7ED957`，格栅 `#2E5E2A`，高光 `#D4FF9E`，夹取变暖 `#F2B632`，描边 `#1B120E`。按住 A/D 时前导边闪 `#D4FF9E` 0.08 s | 箭纹沿翻滚方向循环前推。确认时整框盖印 0.30 s 阶梯淡出 | 边线总宽 ≥6 px，箭纹 ≥28 px |
| 1 翻滚中 | 2～3 块方形土尘 + 1～2 片扁方藤片 | 尘 `#B49A70/#8F7856`，藤 `#6FD452/#3D7A32` | 向后上抛、落地弹跳 0.35～0.50 s。合批限频 | 块边 0.10～0.16 m |
| 1 落地撩斩 | 低位（y≈0.55 m）分段硬边月牙弧刃 | 外刃 `#F4F8FC`，中带 `#7ED957`，描边 `#1B120E` | 0.24 s 右后 → 左前扫开，4～5 粒银块 | ≥26 px |
| 1 借势追斩 | 大号四向十字爆光 + 斜向短芒。脚下失势标碎成 6 粒 | `#FF9B26`，芯 `#FFF5C2`，描边 `#24080A`。碎块 `#E048A8` | 首 0.06 s 定格，0.22 s 三档缩散 | ≥32 px |
| 2 起势/持续 | **无地面框**。盾前 0.08 m 弧形锯齿盾光 + 漆脐亮核 | 主体 `#C83E2B`，镶边 `#F2B632`，脐 `#FFF0A6`，描边 `#1B120E` | 0.20 s 由脐外展。守势中 4 Hz 阶梯明暗 | 单兵正面投影宽 ≥18 px，整排连成红金线（起势截图里目视可辨） |
| 2 反震 | = §8 parry 八角尖齿环。盾面闪白 0.05 s | `#F2B632` 系 | 径向外炸 | ≥26 px |
| 2 重击触发反震 | parry 环 + 藤甲兵脚下向后 4 粒尘块 | 加 `#B49A70` | | ≥26 px |
| 2 收盾 | 盾光向脐回缩两拍熄灭 | `#F2B632` 阶梯暗化 | 0.20 s | — |
| 「失势」头标 | 六角盾沿 45° 劈成错位两半，中间 2 px 亮缝 | 盾体 `#E048A8`，缝 `#FFD6F2`，描边 `#230A1F` 2 px | 挂上时两半弹开 2 px。剩 1.0 s 时 6 Hz 闪 | 14×14 px（>26 m 时 11×11），位于血条上方 |
| 「失势」脚标 | 脚边两道对称不闭合短弧，半径 0.48 m | `#E048A8` + `#230A1F` | 缓慢左右摇摆 | — |
| 1 瞄准高亮 | 框内失势敌脚下品红双层空心菱形 + 白色十字尖芒 | `#FF4DC4`、`#FFFFFF`，描边 `#230A1F` | 3 Hz 脉动 | ≥20 px |
| 畏火断滚/破姿 | 8～10 块焦黑/炽橙交替碎块 + 盾前焦红叉纹 + 3～4 粒深灰方块烟 | `#1E1917/#FF6B1A`，叉纹 `#FF5E1A`，芯 `#FFE14D`，描边 `#1B120E`，烟 `#4A4644` | 碎块受重力散落微跳。叉纹 0.22 s | 叉纹 ≥22 px |

**1 与 2 视觉对立**。形状（地面矩形格栅 + 箭纹 / 无地面框、贴盾弧光 + 八角环）、主色（冷绿 `#7ED957` / 暖红金 `#C83E2B`+`#F2B632`）、动态（线性前推与位移抛洒 / 定点脉动与径向外炸）三项全不同。

**HUD 文案**。技能名「翻藤滚进」「漆盾卸力」。2 持续时技能栏写“架势中（再按 2 收盾）”。瞄准行复用 hud.gd 通用 rect 提示 + `highlight_label`，不加兵种分支。断滚/破姿时 `hud.announce("畏火断势")`，同一秒内最多一次。

## 10. 第 1 轮实测

| 项目 | 测量条件 | 结果 |
|---|---|---|
| 普攻与守将近盾 | 默认出生位置按 `V` 30 s，主角零攻击。25 名战士近盾 0，守将近盾 120，初始合计 1626 HP。对照只移除守将近盾。首排敌人基准位置约为 `z = −3.06` m，主角出生于 `z = 7.05` m | 有盾组全场掉 1626 HP，实际伤害 243 次，被挡 8 次，对应 8 条格挡反馈。从 `V` 起首挡 8.72 s，首破 12.55 s，间隔 3.83 s。接敌后守将掉 45 HP 的时间为 5.33 / 3.15 s，耗时比 1.69 |
| 翻滚分槽 | 空场框距团心 5 m，框旋转 30°。默认战场另从距前排 3.05 m 确认，框心深入 1.10 m，观察 2.20 s，敌人近盾与原始战场一致 | 空场 26/26 到位，最小间距 0.80 m。默认场 26/26 到位，17/26 越过首排线 0.35 m |
| 卸力与重击 | 三名近盾 0 的战士在守位正面 0.95～1.15 m 发起实战普攻，统计守势 3.50 s。另测正面 1.20 m 守将第三刀 | 架势吃 6 HP，对照吃 18 HP。6 次准入、反震和反馈一一对应，同敌最短间隔 2.00 s。重击推 2.00 m |
| 卸反穿杀 | 对同 6 名 60 HP、近盾 0 的战士，反震距离 1.10 m，落点框距团心 3.60 m，观察 2.20 s，只统计技能伤害 | 只放 1 掉 60 HP，先 2 后 1 掉 132 HP，6 人触发追斩，额外掉 72 HP |
| 刀盾净空 | 26 人四批滚动与架势，另测单兵全部受控状态、普攻及死亡。60 Hz 相邻姿态间各取两次插值 | 68358 个装具样本，最小离地 0.035 m，最小离胸腹 0.028 m，非法样本 0 |
| 满员帧耗时 | 藤甲兵 26 人与盾矛卫 24 人各打相同 26 敌。预热 180 物理刻，再测 420 帧。每组按藤甲、盾矛、盾矛、藤甲交替 | 纯 `V` 5.14 ms，上限 6.01 ms。组合高峰 5.32 ms，上限 6.20 ms |

原始测量保存在 [藤甲兵验证 JSON](../evidence/u402/final/rattan_infantry.json)。默认镜头下的抓帧顺序、同敌状态序号和盾反馈尺寸见 [展示事件](../evidence/u402/showcase/showcase_events.json)。

## 11. 第 2 轮默认战场实测

| 项目 | 测量条件 | 结果 |
|---|---|---|
| 全团正面卸力 | 保留默认出生位置与 AI，26 人对 25 名近盾 0 的战士和 1 名近盾 120 的守将。两组均以 X 把方阵压到 `(0, 0, −2)` m，阵面朝敌。开场 2.50 s 时试验组按 2，自守势生效首刻起统计 3.50 s。卸力战士与受击者的水平间距为 0.84～1.24 m | 全团承伤 82 HP，对照 164 HP，比例 0.50。26 人进入架势，13 名战士触发 20 次反震，准入、提交与反馈同为 20 次。同敌最短反震间隔 2.02 s。 |
| 实战卸反穿杀 | 同一默认编制，从出生位置按 V 接敌后开 2。守势中按 1，按住 D 0.20 s 将框旋转 24°，框心距团心 2.87 m。确认后统计 2.20 s | 自然反震 9 次，框内候选由 8 人变为 9 人。6 名战士各被追斩 1 次、各掉 15 HP，全部与同敌反震序号对应。固定靶组另保留同靶伤害对照。 |

第 2 轮原始数据见 [验证 JSON](../evidence/rattan_infantry/final/rattan_infantry.json)。
