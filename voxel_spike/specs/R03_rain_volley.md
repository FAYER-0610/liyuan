# R03：悬匣倾箭改为“指定矩形区域的漫天箭雨”（给 Sol）

> 用户反馈：要的是“还是用矩形框，但在这个范围里面，有一种漫天箭雨的感觉”。
> R01 的指定落点版问题：落点挤在 8×3 m 里很密，抛射箭只在落地点附近能命中，很难打到人。R02 的扇面版不要了。
> 精确规格：`specs/U104_crossbow.md` 第 3 节（已重写）。架构约束：`godot/ARCHITECTURE.md`。

## 交付物

1. **技能机制 `scripts/skills/zone_volley.gd`**（向落点区倾泻；通用，以后火箭 / 弓手抛射也用）。可参考 `voxel_spike/archive/zone_volley/zone_volley.gd`（R01 版本）恢复后改写。`target_params()` 返回矩形落点参数。实现 U104 第 3 节的全部要点：
   - 网格均匀分配落点（格子数 ≥ 本次齐射箭数、格子打乱、格内抖动）；
   - 每人第 2、4、6、8 支“瞄人”：发射时从落点区外扩 0.5 m 内的活着的敌人里轮流挑（同一齐射内尽量不重复），按目标速度 × 飞行时间提前量 + ±0.25 m 抖动，收进区外扩 0.5 m；区内无敌人时回落到网格点；
   - 所有数值来自 `data/units.gd` 的 `params`：`cost`、`cooldown`、`windup`、`interval`、`shots`、`aimed_every`（=2）、`aimed_jitter`、`aimed_margin`、`target`（rect 10×6、4–22 m、8 s）、`reload`、`reload_speed`、`turn_tolerance`、`projectile`、`damage`。
2. **`fan_volley.gd` 移除**（连同 `.uid`），先备份到 `voxel_spike/archive/fan_volley/`。
3. **投射物**：`PROJECTILES` 新增种类 `rain`（替换 `sweep`；`sweep` 若无人使用则删除）：`block: shield`、`hit_radius: 0.42`、`arc: {"flight": {"base": 0.9, "per_m": 0.025}, "apex": {"base": 5.0, "per_m": 0.15, "min": 6.0, "max": 8.5}}`、`on_hit` 沿用 `hit_threshold`（1 s 内 3 支 → 普通硬直 + slowed 0.65 1.5 s，2 s 锁定）、`fx: {"trail": 1.6, "width": 0.08, "stick": true}`。`projectiles.gd` 的抛射求解扩展“按飞行时间”模式（数据里有 `arc.flight` 时用它定飞行时间，否则沿用按水平速度），`hit_radius` 改为按种类读取（默认保持现值 0.32，普通箭 / 钉足箭行为不变）。
4. **给特效的状态**：从确认到换匣结束 `regiment.zone = {"shape": &"rect", "center", "heading", "size": Vector2(10, 6), "half_width": 5, "half_depth": 3}`，阶段 `windup` → `raining` → `reloading`，`raining` 时长 = `interval × (shots − 1) + 0.25`；换匣结束清空。
5. **验证**（`tests/cases_crossbow.gd`，R01 版用例的备份在 `voxel_spike/archive/zone_volley/cases_crossbow_r01.gd.txt`，可参考恢复瞄准流程的检查）：
   - 瞄准流程：冷却中 / 备弹 < 2 不能进入；进入不扣东西；右键 / Esc / 再按 1 / 8 s 超时取消都不扣弹不进冷却；按 2 / X 先取消再执行；22 m 外收拢到 22 m、4 m 内推到 4 m；确认那一下左键武将攻击次数 0；瞄准期间 `arena.aim_view` 升到 > 0.9（镜头已抬高）。
   - 出手：耗 2 轮；每人 8 支；前摇结束每人朝落点偏差 ≤ 10°。
   - 弹道：所有 `rain` 箭的飞行时间与 `0.9 + 0.025 × 距离` 误差 < 0.02 s；距离 ≥ 8 m 的弧顶比出手点高 ≥ 6 m；落地点与求解落点误差 < 0.05 m。
   - **均匀（不扎堆）**：区内无敌人时，≥ 97% 的落点在区内（外扩 0.3 m）；把 10×6 m 区域分成 15 个 2×2 m 格，每格 ≥ 6 支，最多的格 ≤ 最少的格 × 2.5（给出 15 格计数）。
   - **打得到人**：
     a. 13 个无盾木桩静止散布在 14 m 处的落点区内（互相间距 ≥ 1.2 m，位置用固定随机种子）：命中木桩的箭 ≥ 30%，≥ 11 个木桩至少中 1 支；
     b. 同样 13 个木桩以 2 m/s 横向匀速走过（出手时都在区内）：命中率 ≥ 20%；
     c. 在弩手与落点区之间、距弩手 3–10 m 摆 5 个敌人：它们中箭数 ≤ 总箭数 2%（高抛只在下落段命中）。
     给出每种情况的命中率和每个木桩中箭数。
   - 阈值硬直 + 减速 35% + 2 s 锁定；换匣 2.5 s 不射击、移速减半；冷却 14 s。
   - 其余现有检查（含 `ground_target_camera`、`architecture_no_unit_branches`、`projectile_arc`、`statuses`）保留并通过。
6. **展示**：`REGIMENTS.crossbow.showcase` 恢复瞄准步骤：按 1 → 瞄准停留 ≥ 0.8 s（镜头抬起）→ 确认，落点区放在敌阵上。截图：`04_aiming`（镜头已抬高）、`05_rain_rising`（箭在上升段）、`06_rain_falling`（箭雨落入区内）、`07_rain_aftermath`（区内插满箭、敌人硬直 / 减速），其余照旧顺延编号。≥ 15 s 录屏。
7. **HUD 文本**：瞄准提示恢复；阶段文本“拔栓 / 箭雨 / 换匣”。

## 完成判定

- 两条验证命令都退出码 0；盾矛卫 `VALIDATED` 行与 `voxel_spike/evidence/refactor/baseline_spear_validated.txt` 逐行 diff 为空；连弩营连跑 3 次都通过。
- `grep -rn 'fan_volley' voxel_spike/godot/scripts` 无结果。
- 证据放 `voxel_spike/evidence/r03/`：日志、15 格分布计数、三种木桩场景的命中明细、截图、录屏、改动文件清单与行数。

## 允许 / 禁止

- 已授权：改 / 新建 / 删除 `voxel_spike/godot/scripts/` 下的 `skills/`、`data/units.gd`、`regiments/ranged_regiment.gd`、`poses/crossbow_pose.gd`、`systems/projectiles.gd`、`systems/ground_target.gd`（只限本任务需要）、`tests/`、`hud.gd` 文本、`arena.gd` 引用；写 `voxel_spike/archive/`、`voxel_spike/evidence/r03/`。
- 禁止改：`scripts/fx/` 下全部文件（Claude 负责；Claude 可能在你工作期间同时修改这些文件，属正常，不要因为它们的哈希变化而停下）、arena 里的瞄准镜头代码（`AIM_VIEW_*`、`aim_view`、`_aim_ease`）、`skill_fx.gd`、`overhead_bars.gd`、`guard_hud.gd`、`fx_lab.gd`、`shaders/`、`units/*.py`、`voxkit.py`、`gear.py`、`tools/`、`assets/*.glb`、arena 的 `ALLY_SPACING` / `contact_distance` / 武将友军不碰撞 / `hud.attach_world`。不做特效样式。不做 git 写操作，不全局安装任何东西。
