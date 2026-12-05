# R02：悬匣倾箭改为扇面散射（给 Sol）

> 用户试玩反馈：指定落点版“根本打不到人，而且落点很密”。改成无需瞄准的扇面平射。
> 规格：`specs/U104_crossbow.md` 第 3 节（已重写）与第 9 节第 6 条（已重写）。架构约束：`godot/ARCHITECTURE.md`。

## 交付物

1. **新技能机制 `scripts/skills/fan_volley.gd`**（扇面扫射：每人 N 支，从 −半角 扫到 +半角，平射）。参数全部来自 `data/units.gd` 的 `params`：`cost`、`cooldown`、`windup`、`interval`、`shots`、`half_angle`、`gunner_jitter`、`shot_jitter`、`reach`、`reload`、`reload_speed`、`turn_tolerance`、`projectile`、`damage`。`target_params()` 返回空（不瞄准）。
2. **删除 `scripts/skills/zone_volley.gd`**（连同 `.uid`），删除前把它复制到 `voxel_spike/archive/zone_volley/`（备份，不被工程引用）。`ground_target.gd`、`input_capture.gd`、arena 里“技能 `target_params()` 非空就进入落点瞄准”的通用流程**保留**（以后火箭营、吹筒等要用），`ground_target_shapes` 那条通用验证保留。
3. **数据**：`REGIMENTS.crossbow.skills[0]` 改为 `fan_volley`，数值按 U104 第 3 节（8 支、0.25 s、±30°、每人固定 ±5°、每支 ±2°、5 伤、20 m、前摇 0.4、换匣 2.5、冷却 14、耗 2）。`PROJECTILES.sweep` 改为平射：`speed` 35、`gravity` 0、删除 `apex`；`fx` 改为 `{"trail": 1.1, "width": 0.075, "stick": false}`；`on_hit` 的 `hit_threshold` 不变。如果 `projectiles.gd` 里的 `apex` / `arc_gravity` 不再有任何种类使用，**保留**（通用抛射能力，以后火箭 / 炮用），但要有一条通用验证覆盖它（见第 5 条）。
4. **给特效的状态**：从出手到换匣结束 `regiment.zone = {"shape": &"cone", "center": 出手时兵团中心, "heading": H, "size": Vector2(reach, half_angle)}`，换匣结束清空；兵团 `skill_id` / `phase`（`windup` → `sweeping` → `reloading`）/ `phase_age` 照常；`sweeping` 阶段时长 = `interval × (shots − 1) + 0.25`（即 2.0 s）。
5. **验证**（`tests/cases_crossbow.gd`）：
   - 删掉只属于指定落点版的检查（落点区覆盖、收拢、确认、取消、途中目标、抛射顶点）。
   - 按 U104 第 9 节第 6 条（已重写）补上扇面版的检查：按 1 后 `ground_target.active` 一直为 false；冷却 / 备弹不足不能放；耗 2 轮；每人 8 支；朝向 ≤ 10°；角度覆盖与上限；12 m 一排 13 个无盾木桩的命中率 ≥ 25%、≥ 9 个木桩被命中（给出实测命中率、每个木桩中箭数）；阈值硬直 + 减速 + 2 s 锁定；换匣 2.5 s；冷却 14 s。
   - 新增一条与兵种无关的 `projectile_arc` 通用验证：用一个只在测试里构造的抛射种类参数（或直接调用 `launch_velocity` / `arc_gravity`）验证 8 m / 20 m 落点误差 < 0.05 m、顶点高度符合 `apex` 公式。
   - `architecture_no_unit_branches` 等其余检查不变。
6. **展示**：`REGIMENTS.crossbow.showcase` 去掉确认那步，按 1 直接放；截图改为 `04_fan_windup`、`05_fan_sweep`、`06_fan_hits`（敌人中箭 / 硬直），其余照旧。重新录 ≥ 15 s 录屏。
7. **HUD 文本**：去掉瞄准提示对连弩营的出现（通用瞄准提示逻辑保留，只是这个技能不再进入瞄准）。

## 完成判定

- 两条验证命令（盾矛卫、`--regiment=crossbow`）都退出码 0；盾矛卫 `VALIDATED` 行与 `voxel_spike/evidence/refactor/baseline_spear_validated.txt` 逐行 diff 为空；连弩营性能检查连跑 3 次都通过。
- `grep -rn 'zone_volley' voxel_spike/godot` 无结果（备份目录除外）。
- 证据放 `voxel_spike/evidence/r02/`：两条验证日志、3 次连弩营日志、木桩命中明细、截图、录屏、改动文件清单与行数。

## 允许 / 禁止

- 已授权：改 / 新建 / 删除 `voxel_spike/godot/scripts/` 下的 `skills/`、`data/units.gd`、`regiments/ranged_regiment.gd`、`poses/crossbow_pose.gd`、`systems/projectiles.gd`（只限本任务需要）、`tests/`、`hud.gd` 文本、`arena.gd` 引用；写 `voxel_spike/archive/`、`voxel_spike/evidence/r02/`。
- 禁止改：`scripts/fx/` 下全部文件（`regiment_fx.gd`、`combat_fx.gd`、`ink_canvas.gd`，Claude 负责）、`skill_fx.gd`、`overhead_bars.gd`、`guard_hud.gd`、`fx_lab.gd`、`shaders/`、`units/*.py`、`voxkit.py`、`gear.py`、`tools/`、`assets/*.glb`、arena 的 `ALLY_SPACING` / `contact_distance` / 武将友军不碰撞 / `hud.attach_world`。不做特效样式。不做 git 写操作，不全局安装任何东西。
