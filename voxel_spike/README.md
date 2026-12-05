# 砾垣 · Godot 体素试玩

单机攻城动作试玩。可控武将带 24 名蓝方盾矛卫，对阵 25 名红方守卒和 1 名红方守将。盾矛卫以四排跟随武将，接敌后会自行过肩突刺。守将重击能将骑乘中的武将击落。

## 运行

在 Windows 双击 [run_windows.bat](godot/run_windows.bat)。启动器使用仓库的 Windows Godot 4.7.2。也可从 Godot 打开 [project.godot](godot/project.godot)，按 F5 进行试玩。

| 输入 | 步战 | 骑乘 |
| --- | --- | --- |
| 鼠标移动 | 转动第三人称视角，攻击和格挡沿屏高 31% 的准星方向 | 转动视角与准星，独立于马头朝向 |
| 滚轮 | 平滑调节视距，默认 4.35 m，范围 3.30–13.30 m | 默认 6.25 m，范围 4.95–13.45 m，保留滚轮相对偏移 |
| WASD | 相对镜头移动，角色朝移动方向转身 | 相对镜头引导马转向，转弯有限速 |
| 按住 Shift | 疾跑，不消耗体力 | 有体力时冲刺 |
| 按住 Ctrl | 慢走 | 慢步 |
| 鼠标左键 | 准星方向出刀，最多三段 | 准星偏左或偏右时向对应一侧横扫。准星接近正前或正后时自动交替。连按可接第二段反向挥砍 |
| Shift + 鼠标左键 | 疾跑中沿准星方向横斩 | 冲刺中使用骑乘横扫 |
| 按住鼠标右键 | 朝准星格挡 | — |
| 空格 | 跳跃 | 骑乘跳跃，消耗 12 点体力 |
| 左 Alt | 朝准星翻滚 | 无效果 |
| B | 地面可行动时召唤上马，下马后冷却 3 秒 | 减速并从马左侧跳下 |
| Q | 上撩接重劈，留下燃烧裂痕 | 跃马斩，冷却 8 秒。起跳初始朝向限制在马头两侧各 45°。离地后可随准星转向 |
| E | 两圈旋斩 | — |
| T | 七段连斩、终结爆炸和火焰增益 | — |
| Page Up / Page Down | 调俯角，默认 22°，范围 8–60° | 默认 20°，同样可调 |
| R | 重开 | 同左 |
| Esc / 左键 | 第一次 Esc 释放鼠标，左键重新捕获。释放时再按 Esc 退出 | 同左 |

底部正中的像素马头外圈显示体力，冲刺时白环发亮，耗空后闪一下并转灰。体力耗空后须松开 Shift 才能再次冲刺。已恢复的部分体力可以立即使用。下马后马头变暗并显示 B 的剩余冷却秒数，体力保留，在地面和冷却期间继续恢复。

## 武将步战移动

按住 Ctrl 以 1.55 m/s 慢走，直接用 WASD 以 3.65 m/s 跑步，按住 Shift 以 4.93 m/s 疾跑。疾跑过渡约 0.15 秒，武将前倾约 19.5°，刀尖朝后横扛，步幅与步频增加。

空格起跳有 0.08 秒预备和 0.12 秒落地缓冲。腾空约 0.65 秒，最高约 1 m。保留起跳时的水平速度，可轻微转向。落地前无法再次跳跃，跳跃期间左键不触发攻击。

疾跑中按左键起手，在 0.25 秒时沿准星方向挥出火边横斩。命中区域为前方 ±80°、半径 2.2 m，击退 2.0 m。蓄力、挥刀和自然收势共约 0.78 秒，以疾跑速度的约 70% 前冲，冷却从按键起算 1.2 秒。收势后按住 Shift 可直接继续疾跑。

固定输入回放可用 `--locomotion-showcase=<输出目录>` 启动。录像、九格动作表和实际采样见 [步战回放](evidence/locomotion/locomotion_showcase.mp4) · [动作截图](evidence/locomotion/locomotion_sheet.jpg) · [移动数据](evidence/locomotion/move_log.json)。

## 武将步战技能

技能起手和连段期间锁定普通操作。武将以最高 540°/s 朝准星的水平朝向转身，每段出手前踏进 0.31–0.72 m。施放期间转动镜头可改变下一段的方向。冷却从按键起算，右下技能栏显示扇形余量和剩余秒数。骑乘时 Q 显示跃马斩冷却，E、T 置灰。

| 按键与冷却 | 出手时间和伤害 |
| --- | --- |
| Q · 8 s | 0.22 s 上撩伤害 12。0.58 s 重劈对前方 4 × 1.6 m 内敌人造成 46 点伤害并击倒。裂痕保留 1.5 s，每 0.5 s 造成 5 点伤害。1.00 s 自然收势结束。 |
| E · 12 s | 0.05 s 开始蓄火，0.36 s 旋斩半径 2.0 m、伤害 22。0.86 s 第二圈半径 2.6 m、伤害 32，空旷地面击退约 2 m。1.40 s 自然收势结束。 |
| T · 40 s | 0.28 / 0.64 / 1.04 / 1.44 / 1.86 / 2.30 / 2.74 s 出七段连斩，伤害依次为 16 / 15 / 17 / 20 / 17 / 20 / 22。3.10 s 终结爆炸半径 3.5 m，造成 63 点伤害并击飞，顿帧 100 ms。3.40 s 自然收势结束。爆炸后 2 s 内，火焰增益使地面普攻伤害乘 1.30 后取整。霸体覆盖施放和收势，武将承受伤害时继续出招。 |


末段伤害结算后 0.12 s 起，翻滚、格挡、普攻、跳跃及另一项冷却完成的技能可取消收势。WASD 从 0.22 s 起可取消。疾跑斩和跃马斩的收势使用相同规则。取消立即结束原技能霸体，动作以 0.10 s 混合。普攻出手后可立即接 Q、E 或 T，出手前的技能输入可缓冲到普攻结算帧。

Q、E、T、Alt 翻滚和左键普攻的缓冲保留 0.20 s。多个按键同时等待时执行最后按下的一个。各二段技能的第一段和 T 的前七段之间保持连段锁定。

[新旧时间轴](evidence/skills/r3/timeline_comparison.md) · [实测](evidence/skills/r3/skill_timings.json) · [取消连招](evidence/skills/r3/cancel_combo.mp4)

**特效风格「赤墨」**（Claude 设计，[skill_fx.gd](godot/scripts/skill_fx.gd)）：刀光是书法笔触，外缘一线墨边，往里金、橙、朱渐变，内侧飞白丝。火是体素火舌，从金经橙、朱、赭冷却成墨灰，混少量墨块。地面用小块焦痕、三叉火裂（Q）、描墨冲击环和放射墨刺（T 终结）。镜头在武将正后方，正前方的细线会被武将挡住，所以 Q 裂痕向两侧张开，火舌越远越高。调样式用 `res://fx_lab.tscn -- --output=<目录> [--yaw=<度>]`，在默认镜头下按时间轴截图。[游戏内关键帧](evidence/skills/fx/fx_ingame.jpg) · [回放录像](evidence/skills/fx/skills_fx_showcase.mp4)

使用 `--skills-showcase=1 --output=<目录>` 启动固定输入回放。使用 `--skill-combo-showcase=1 --output=<目录>` 录制取消收势连招。镜头采用游戏默认的 22° 俯角、4.35 m 距离与屏高 31% 的准星。先朝同一方向施放 Q、E、T，再左转 180° 施放第二次 T。命中日志记录每段出手时间、世界方向、镜头偏差、命中数和伤害，并给出 Q 重劈、E 第二圈、T 终结被击者在接下来 0.75 s 内的位移、倒地姿势和腾空峰值。 [录像](evidence/skills/r3/skills_showcase.mp4) · [关键帧](evidence/skills/r2/skills_sheet.jpg) · [90° 侧面姿势](evidence/skills/r2/skills_pose_side.jpg) · [技能栏状态](evidence/skills/skills_hud.jpg) · [命中日志](evidence/skills/r3/skill_log.json) · [技能时间轴](godot/scripts/skills.gd)

## 兵团：盾矛卫

开局 24 名盾矛卫以 6×4 编队跟在武将身后，每人 135 HP、40 格挡值。可用 3 种阵型（一字横阵 / 方阵 / 圆阵）。行进时扛矛过肩，矛尖朝后上方约 45°。站定时竖持，矛尾近地。普攻在当前朝向 ±35°、2.10 m 内造成 8 点伤害和弱硬直。未出手时盾矛卫会格挡正面 ±70° 的攻击，按受控系统的规则扣除和回复格挡值。

| 按键 | 兵团指令 |
| --- | --- |
| F1 | 一字横阵。以武将为中心展开单排，间距 0.75 m，面向镜头水平朝向。同步设为 X 阵形。 |
| F2 | 方阵。6 列 × 4 排，阵心在武将前方 2 m。同步设为 X 阵形。 |
| F3 | 圆阵。以武将为中心，外圈 14 人、半径 2.3 m，内圈 10 人、半径 1.5 m，站立并朝外。同步设为 X 阵形。 |
| 点按 X | 松开时用当前 X 阵形下令，落点取武将脚下，面朝镜头水平朝向。默认一字横阵。靠近场界时落点会内移到 3 种阵型都能展开的位置。 |
| 双击 X | 第一次松开后 0.30 s 内再按下。第二次按下时立即在一字横阵、方阵、圆阵之间循环，在第一次的落点与朝向重新下令。 |
| 按住 X 至少 0.35 s | 进入放置模式，松开 X 后预览仍跟随准星。A / D 在一字横阵、方阵、圆阵之间前后循环，W / S 前后移预览落点，准星落点距离为 4–14 m。左键确认落点并记住阵形。右键、Esc 或再按 X 取消，F1/F2/F3、C、V、1、2 会退出放置并执行新指令。步战和骑乘均可使用。 |
| V | 自由攻击。全团离开槽位，每名士兵追击兵团质心 12 m 内离自己最近的敌人。周围没有目标时原地停住，保持朝向。 |
| C | 从列阵或自由攻击回到跟随，恢复武将身后的 6×4 编队。 |
| 1 | 拒马。原地 0.60 s 下蹲立盾，0.40 s 起身。冷却 3 s，只从拒马落下时开始计时；冷却中也能随时再按 1 起身，起身不重新进入冷却。自由攻击时各自保持朝向，列阵中采用各自槽位朝向，跟随中面朝武将身体方向，骑乘时取马头方向。蹲定后无法移动，正面 ±70° 承受 30% 伤害、免硬直与击退，仍会被击倒或击飞。自动突刺朝向 ±40° 内、身前 2.30 m 或距矛尖 1.30 m 内的敌人。以至少 3.0 m/s 进入矛尖 1 m 范围的敌人会被拦停，受到 20 伤害和普通硬直。 |
| 2 | 推进。跟随时沿武将身体或马头方向，列阵时沿阵形朝向，自由攻击时先在兵团质心按当前 X 阵形、平均朝向就位。以 2.0 m/s 推进 6 m，前排命中造成 10 伤害并向前击退 1.2 m，每名敌人最多每 1.5 s 命中一次。冷却 12 s。再按 2 可停止，结束后原阵形留在当前位置。 |

站立列阵后，士兵在槽位朝向 ±60°、2.60 m 内自动索敌，原地转身突刺，目标离开 0.40 s 后转回槽位朝向。圆阵按各槽位的径向朝外索敌。

武将与己方盾矛卫互不碰撞：步战、骑乘、跟随和列阵时都能直接穿过己方士兵，士兵也不会被推开；敌人照常碰撞。己方士兵之间碰撞间距为 0.60 m（`ALLY_SPACING`），己方对敌人、敌人之间仍为 0.84 m。步战和骑乘都能下令。拒马中收到 C、V、F1/F2/F3、X 或推进命令时，全团先起身再执行。士兵收到阵形命令后跑步归位，再转向槽位方向。减员时阵形按槽位顺序取当前人数并重新居中，圆阵按比例分配内外圈。`formation.slot_data(soldier)` 提供 `position`、`direction`、`arrived` 和 `issued_at`。

盾矛卫进入或退出推进时，持矛手沿肩外带矛转过，并在矛杆转至直立时抬高握点，为矛尾留出离地空间。 [侧视过渡帧](evidence/regiment/stance_transition/stance_transition.png)

使用 `--regiment-showcase=1 --output=<目录>` 播放兵团演示，使用 `--regiment-commands-showcase=1 --output=<目录>` 播放自由攻击、拒马朝向及双击 X 演示。添加 Godot 参数 `--write-movie <录像.avi> --fixed-fps 60 --resolution 1280x800` 录制。使用 `--validate=1 --output=<目录>` 运行回归验证，使用 `--regiment-benchmark=1 --output=<目录>` 测量 51 人交战中的横阵拒马和圆阵拒马。 [三阵型验证与回放](evidence/regiment/three_shapes/index.md)

[实战录像](evidence/regiment/regiment_showcase.mp4) · [截图索引](evidence/regiment/screenshot_index.md) · [验证数据](evidence/regiment/regiment_validation.json) · [分项基准与三轮样本](evidence/regiment/benchmark/profile_comparison.md)

### 兵团特效（青墨）

`scripts/regiment_fx.gd`（Claude 设计）只观察阵型、兵团和单位的状态变化来出特效，不改战斗逻辑。风格叫“青墨”：墨色描边加钴蓝、象牙主色，配体素尘块和火星，和武将技能的“赤墨”用同一套笔触着色器（`skill_ink` / `skill_ember`）。

| 时机 | 效果 |
|---|---|
| 下达阵型（F1/F2/F3、X） | 每个槽位从阵心向外依次写出蓝色笔触箭头，指向槽位朝向；士兵到位时箭头闪象牙白、放大淡出。放置模式的预览使用墨边深蓝箭头，轻轻呼吸表示未确认 |
| 拒马盾尖落地 | 每面盾前荡出一道新月形墨蓝震纹，扬起泥土块和一点钢屑；起身时扬少量尘 |
| 拒马挡下冲来的敌人 | 枪尖处火星、地面墨星和震纹、沙尘团 |
| 推进 | 前排盾前持续卷起向前翻滚的沙尘团，脚下往后踢土；撞到敌人时盾击火星、震纹和尘团 |
| 格挡 / 破防 | 有格挡值的单位（盾矛卫、武将、守将）格挡时迸火星；破防时碎盾片、火星、地面墨星和震纹 |

加 `--fx-review=1` 时镜头自动跟到最近一次特效发生处，并补放两次格挡和一次破防，用于录屏检查：`--regiment-showcase=1 --fx-review=1 --output=<目录>`。

[特效评审录像](evidence/regiment/fx/regiment_fx_review.mp4) · 截图见 `evidence/regiment/fx/`

### 血条与格挡显示（Claude 设计）

| 元素 | 说明 |
|---|---|
| 头顶血条 | `scripts/overhead_bars.gd`。己方钴蓝、敌方朱红，墨色描边；守将加金边和菱形标。掉血时先闪白，掉的那段留一截淡黄残影，0.35 s 后收回。宽度随距离缩放，42 m 外淡出；满血满格挡的己方士兵调暗，减少遮挡 |
| 小兵格挡条 | 有格挡值的单位（盾矛卫、守将），血条下方加一道白条。挨挡时闪亮，低于 30% 偏橙，破防期间整条橙色闪烁 |
| 武将格挡盾弧 | `scripts/guard_hud.gd`。准星左右两道弧，带 25%/50%/75% 刻度，从上往下消耗、从下往上回满。举盾时显示，上方加一道短横“盾檐”。挡下一击时盾弧闪亮外扩；低于 30% 变橙闪烁；破防时两道弧碎成 12 片飞散，破防期间只剩暗色残弧。满值且未举盾 1 s 后淡出 |

加 `--hud-review=1` 自动让武将举盾连挨五下直到破防，并给部分单位扣血、扣格挡，用于录屏检查：`--regiment-showcase=1 --hud-review=1 --output=<目录>`。

[盾弧过程](evidence/hud/bars_guard/hero_guard_sheet.png) · [交战血条](evidence/hud/bars_guard/combat_bars.png) · [格挡白条特写](evidence/hud/bars_guard/overhead_guard_strip_zoom.png) · [评审录像](evidence/hud/bars_guard/hud_review.mp4)

## 2026-11-22 合并检查

列阵、步战移动、技能三项合并后，`--validate=1` 全部通过（退出码 0，[验证日志](evidence/integration/validate_windows.log)）。36 人基准平均 490.1 FPS，P95 帧时间 2.40 ms，draw calls 平均 186.0（[基准](evidence/integration/benchmark_36.json)）。三段回放已重录并拼成 [80 秒合并演示](evidence/integration/integration_showcase.mp4)。

- 底部按键提示移到左下角（列阵提示下方），14 号字。正下方马体力圈和右下角技能栏不再与之重叠。[HUD 截图](evidence/integration/hud_check.png)
- 旋斩、横扫刀光与身体同向（都按 `side` 正向转）。刀光在命中帧生成，生成时直接带出已挥过的弧段（旋斩约 62%，劈砍约 45%），与身体同步。
- 侧面看步战：普通跑时刀竖在身前，疾跑时身体前倾、刀横在身后。[侧面对照](evidence/integration/run_vs_sprint_side.jpg)

## 导出与目录

从仓库根目录的 WSL 终端运行 `./voxel_spike/tools/reimport_units.sh`。脚本用 Windows Blender 5.2.2 后台导出五套游戏 GLB，再用 `horse --data-only` 导出马的原始体素、颜色、部件枢轴与挂点。Windows Godot 导入前，脚本检查全部输出文件。角色与马在 Godot 中面朝局部 +Z，左侧为 +X。

| 路径 | 内容 |
| --- | --- |
| [units/](units/) / [out/mount/](out/mount/) | 原始角色设计、马的四视图和骑姿参考 |
| [export_units.py](tools/export_units.py) / [reimport_units.sh](tools/reimport_units.sh) | Blender 导出、游戏用描边和挂件关节、Godot 导入 |
| [horse.glb](godot/assets/horse.glb) / [horse.json](godot/assets/horse.json) | 马的游戏模型与 1,402 个原始体素 |
| [arena.gd](godot/scripts/arena.gd) / [unit.gd](godot/scripts/unit.gd) | 输入、碰撞、阵营 AI、命中、武将与步兵动作 |
| [horse.gd](godot/scripts/horse.gd) / [riding.gd](godot/scripts/riding.gd) | 马的程序步态与挂点、召唤骑乘、横扫、跃马斩、下马和击落 |
| [voxel_burst.gd](godot/scripts/voxel_burst.gd) / [voxel_burst.gdshader](godot/shaders/voxel_burst.gdshader) / [trails.gd](godot/scripts/trails.gd) | MultiMesh 方块拼合和消散、冲击碎块与刀光残影 |
| [stage.gd](godot/scripts/stage.gd) / [hud.gd](godot/scripts/hud.gd) | 镜头射线、太阳与草地布景、生命值、屏高 31% 的细准星和技能栏 |
| [skills.gd](godot/scripts/skills.gd) / [skill_fx.gd](godot/scripts/skill_fx.gd) / [skill_bar.gd](godot/scripts/skill_bar.gd) | 步战技能时间轴与命中、刀光和体素火焰、技能栏图标及冷却 |
| [mount_replay.gd](godot/scripts/mount_replay.gd) / [lab.gd](godot/scripts/lab.gd) | 固定键鼠输入、帧截取、旧新对比、同屏基准 |
| [record_showcase.sh](tools/record_showcase.sh) / [build_mount_evidence.py](tools/build_mount_evidence.py) | Windows Movie Maker 录制、FFmpeg 编码、Pillow 对照和动作表 |
| [hoof_dust.gd](godot/scripts/hoof_dust.gd) | 落蹄触发的轻量 MultiMesh 扬尘 |
| [mount_measure.gd](godot/scripts/mount_measure.gd) / [build_framing_evidence.py](tools/build_framing_evidence.py) | Windows 取景、转向与稳定性采集、参考对照与曲线 |
| [mount_gauge.gd](godot/scripts/mount_gauge.gd) | 原创像素马头、白色体力环、耗空闪灰和 B 冷却秒数 |
| [evidence/mount/r5/](evidence/mount/r5/) | 冲刺录像、取景对照、体力与转向数据、基准和 Windows 日志 |
| [evidence/mount/r4/](evidence/mount/r4/) / [evidence/mount/r3/](evidence/mount/r3/) | 上轮转向与第三轮镜头证据 |
| [evidence/mount/r2/](evidence/mount/r2/) / [evidence/mount/](evidence/mount/) | 第二轮与第一轮马战证据 |

## 调参

| 参数 | 位置 |
| --- | --- |
| 取景与准星 | `FOV` 为 60° 垂直视场，`RETICLE_SCREEN` 为屏幕归一化坐标 (0.50, 0.31)，HUD 和瞄准共用。步战 `FEET_SCREEN_Y` 对准脚底，骑乘 `MOUNT_ROOT_SCREEN_Y` 为后蹄预留取景。默认俯角 `PITCH` 22°、`MOUNT_PITCH` 20°。 `follow()` 负责场景碰撞射线。 [stage.gd](godot/scripts/stage.gd) |
| 镜头跟随与输入 | `CAMERA_DISTANCE` 4.35 m、`CAM_HORSE_DISTANCE` 6.25 m，都是沿镜头光轴设定的默认视距。 `CAM_ROOT_FILTER` 控制角色根节点跟随，`CAM_PROFILE_FILTER` 控制上下马取景与缩放过渡。 `MOUSE_SENSITIVITY`、`ZOOM_STEP`、`CAM_MIN`、`CAM_MAX`、`CAM_HORSE_MIN`、`CAM_HORSE_MAX`、`CAM_PITCH_MIN`、`CAM_PITCH_MAX` 控制输入和范围。 `_update_camera()` 保持零滚转，受击和跃马斩命中产生震动。 [arena.gd](godot/scripts/arena.gd) |
| 步态、马身和平衡 | `WALK_OFFSETS`、`RUN_OFFSETS`、`*_STRIDE`、`*_STANCE`、`CAPSULE_*`、`step()`、`_legs()` 控制四拍、袭步、步幅和蹄位。 `WALK_BOB`、`RUN_BOB` 为垂直半幅，`WALK_PITCH`、`RUN_PITCH` 为俯仰半幅。 `MAX_BANK` 为 5°，`BANK_GAIN` 与 `BANK_FILTER` 控制随速度和转向的内倾。 [horse.gd](godot/scripts/horse.gd) |
| 骑手阻尼与蹄下扬尘 | `RIDER_BOB_SHARE` 和 `RIDER_BOB_FILTER` 控制骑手跟随鞍座的高度。`SADDLE_PITCH_COMPENSATION`、`SADDLE_UPRIGHT_LEAN` 控制上身俯仰补偿。扬尘在高速落蹄时触发，用 `NORMAL_PUFFS`、`SPRINT_PUFFS`、`CAPACITY`、`LIFE`、`COLOR` 调每次落蹄的方块数、容量、寿命和颜色。 [riding.gd](godot/scripts/riding.gd) · [unit.gd](godot/scripts/unit.gd) · [hoof_dust.gd](godot/scripts/hoof_dust.gd) |
| 马速与转向 | `RUN_SPEED` 约 6.21 m/s，`WALK_SPEED`、`ACCELERATION`、`BRAKE` 控制加减速。上限从 `TURN_SLOW` 200°/s 插值到 `TURN_FAST` 137.5°/s，正常骑行转弯半径约缩小 20%，快跑约 2.59 m。`TURN_RAMP` 为 0.15 s。大于 `REVERSE_ANGLE` 120° 先按 `REVERSE_BRAKE` 减速，`REVERSE_LEAD` 控制先减速的时间，`REVERSE_SPEED` 和 `REVERSE_RELEASE` 控制掉头中的速度与恢复条件。 [riding.gd](godot/scripts/riding.gd) |
| 冲刺 | `SPRINT_SPEED` 为正常快跑的 1.45 倍。`SPRINT_ACCEL`、`SPRINT_RELEASE` 将快跑到冲刺和回落设为 0.40／0.60 s。`SPRINT_TURN_MULTIPLIER` 锁定冲刺角速度上限 143°/s。`SPRINT_REVERSE_SPEED`、`SPRINT_REVERSE_BRAKE` 控制冲刺反向时的小弧。`SPRINT_LEAN` 叠加在骑手基础前倾上。 [riding.gd](godot/scripts/riding.gd) |
| 马体力和 HUD | `STAMINA_MAX` 100、`STAMINA_DRAIN` 10/s、`STAMINA_DELAY` 1.5 s、`STAMINA_REGEN` 15/s。体力逻辑位于 `_update_stamina()`，HUD 的 `RADIUS`、`WIDTH`、`FLASH_TIME`、`ICON` 控制环和像素马头。 [riding.gd](godot/scripts/riding.gd) · [mount_gauge.gd](godot/scripts/mount_gauge.gd) |
| 横扫、冲撞、跃马斩、上下马 | `SLASH_*`、`AIM_DEAD_ZONE`、`CHARGE_*`、`Q_*`、`DISMOUNT_TIME`、`SUMMON_COOLDOWN`、`FALL_LANDING`、`SEAT_DROP`。60 FPS 下跃马斩以 5 帧预备离地，腾空 27 帧（0.45 s），第 32 帧落地结算伤害。自然收势为 0.35 s，命中后的 0.08 s 顿帧计入收势。最高点 1.80 m，顶点保持 5 帧。 [riding.gd](godot/scripts/riding.gd) |
| 构形粒子数、颜色、起散和飞行时间 | `MAX_CELLS`（480）、`SUMMON_TIME`（0.36 s）、`DISSOLVE_TIME`（0.82 s）、`begin()`、`ground()`、`step()`。起散从每个活动部件的世界变换取坐标。鬃毛在游戏导出时获得单独枢轴，原始 JSON 仍保留头部内的设计数据。 [voxel_burst.gd](godot/scripts/voxel_burst.gd) · [export_units.py](tools/export_units.py) |
| 地面单位脚印、跟随距离、软分离、阵营伤害和后队 | `UNIT_RADIUS`、`CHASE_RANGE`、`ALLY_HP`、`GUARD_HP`、`ALLY_DAMAGE`、`RED_DAMAGE_VS_ALLY`、`RESERVE_START`、`RESERVE_WAKE`、`_spawn_game()`、`_ai_step()`。冲撞前方 60° 内并以侧向为主拨开敌人，调 `CHARGE_LOOKAHEAD`、`CHARGE_HALF_ANGLE`、`_charge_lane()`。站位环与围攻人数调 `MOUNT_*_STANDOFF`、`MAX_ATTACKERS`。 [arena.gd](godot/scripts/arena.gd) |
| 步速、出刀节拍、持刀面向、骑姿、倒地与沉尸 | `WALK_SPEED`、`RUN_SPEED`、`ATTACK_DURATION`、`BOSS_ATTACK_DURATION`、`STRIKE_AT`、`HIT_DURATION`、`ROLL_DURATION`、`SABRE_REST`、`CORPSE_LINGER`、`CORPSE_SINK`、`pose()`、`ride_pose()`。 [unit.gd](godot/scripts/unit.gd) |
| 刀光、闪白、渲染与标定 | 刀光半径、宽度和寿命调 `TRAIL_TIME`、`SWEEP_*`、`LEAP_*`。横扫与空中刀姿调 `ride_pose()`、`leap_blade()`。受击使用 `HIT_FLASH_TIME` 和 `HIT_FLASH_STRENGTH`，目前 75 ms、峰值 0.50。导出描边调 `OUTLINE_W`，基准调 `WARMUP_*`、`SAMPLE_*`、`MOUNT_BASELINE_FPS`，固定回放调 `BUTTONS` 与 `MOMENTS`。 [trails.gd](godot/scripts/trails.gd) · [export_units.py](tools/export_units.py) · [lab.gd](godot/scripts/lab.gd) · [mount_replay.gd](godot/scripts/mount_replay.gd) |

## 骑乘跳跃

骑乘时各档速度都可按空格跳跃，硬直、昏迷和体力不足时无法起跳。跳跃预备 0.10 s，腾空 0.70 s，马根节点最高离地 0.90 m，落地缓冲 0.22 s。空格使用 0.20 s 输入缓冲，落地满 0.20 s 可再次开始蓄力。

马在空中保持起跳速率，按同速度地面转向上限的 70% 转向，整跳最多转 90°。快跑起跳上限为 96.25°/s，腾空 0.70 s 可转约 67.4°。有方向键时采用相机相对输入方向，松开方向键时跟随相机水平朝向。按 Shift 不加速也不消耗体力。触地时保留新朝向和 85% 的速率。跳跃期间无冲撞伤害，四蹄高于地面 0.45 m 时可越过步兵。触地重叠时由既有分离规则推开。空中可按左键横扫或按 Q 从当前鞍座跃下，后者可随准星转向并在落地结算伤害。空中按 B 会等马触地后执行。受控按骑乘规则处理，守将重击仍可从当前高度击落骑手。 [俯视转向轨迹](evidence/mount/turn_v2/turn_trajectories.png)

可用 `--mount-jump-showcase=1 --output=<输出目录>` 播放默认镜头演示，替换为 `--mount-jump-showcase=side` 播放侧面动作，或用 `--mount-jump-showcase=response` 播放受击续跑与空中转视角。Windows Movie Maker 录制时加 `--write-movie <录像.avi> --fixed-fps 60 --resolution 1280x800`。`--validate=1` 会记录骑乘跳跃的时长、轨迹、碰撞和战斗检查。 [默认镜头录像](evidence/mount/jump/mount_jump.mp4) · [侧面动作对照](evidence/mount/jump/mount_jump_poses.png) · [跳跃验证数据](evidence/mount/jump/ride_response/jump_validation.json) · [受击与空中转向](evidence/mount/jump/ride_response/mount_response.mp4)

## Windows 验证与复测

从仓库根目录的 WSL 终端执行：

```bash
godot_win="$PWD/tools/godot/Godot_v4.7.2-stable_win64_console.exe"
godot_project="$(wslpath -w "$PWD/voxel_spike/godot")"
evidence_mount="$(wslpath -w "$PWD/voxel_spike/evidence/mount/r5")"

"$godot_win" --headless --path "$godot_project" --import
"$godot_win" --path "$godot_project" --audio-driver Dummy -- --validate=1
"$godot_win" --path "$godot_project" --audio-driver Dummy --resolution 1280x800 \
    --disable-vsync --fixed-fps 60 -- --mount-measure=1 "--output=$evidence_mount"
"$godot_win" --path "$godot_project" --audio-driver Dummy --disable-vsync -- \
    --benchmark=36 --screenshot=1 "--output=$evidence_mount"
python3 voxel_spike/tools/build_framing_evidence.py
./voxel_spike/tools/record_showcase.sh
```

固定回放沿用试玩的移动、视角、碰撞和战斗路径。先展示正常快跑、冲阵、横扫和跃马斩，再完整消耗马体力，期间用鼠标快速甩视角掉头，回体后再次冲刺。Windows Movie Maker 以 60 FPS 录制，FFmpeg 编码 MP4。Pillow 与 DejaVu Sans 用于拼图，Matplotlib 绘制曲线与轨迹。

默认骑乘蹄底在屏高 78.7%，人马占高 34.2%，场地地平线在 22.3%，准星在 31%。步战脚底 78.0%，角色占高 22.0%。骑乘最近／最远占高约 45%／15%。对照只使用参考录像的有效画面，参考百分比为逐帧目测。 [取景测量](evidence/mount/r5/framing_measurements.json)

从快跑进入冲刺实测 0.40 s，最高 9.00 m/s，松开后维持移动输入，0.60 s 回到快跑。满体力可冲 10.00 s，耗尽后延迟 1.50 s，从空恢复至满用 6.67 s。 [冲刺数据](evidence/mount/r5/sprint_log.json)

按住 W 瞬间甩镜头 90°，马头误差小于 5° 的时间为正常快跑 0.85 s、冲刺 0.67 s。180° 稳定掉头，正常快跑用 1.60 s、半径 1.68 m，冲刺用 1.43 s、半径 1.07 m。半径取接近峰值角速度时的速度与角速度比值的中位数。 [转向数据](evidence/mount/r5/turn_log.json)

直跑 5 s、60 Hz 采样，正常快跑的马身俯仰峰峰值 2.86°、躯干垂直起伏 2.91 cm，骑手 1.70 cm。冲刺上身前倾 7.19–7.45°。快跑与冲刺稳态样本的镜头竖直残差均记录为 0.000 mm，低通基线为 1.2 Hz。 [稳定性数据](evidence/mount/r5/stability_log.json) · [冲刺数据](evidence/mount/r5/sprint_log.json)

性能试验沿用上一轮的方法和 36 人阵容。Godot 以 Vulkan Forward+ 在 2560×1600 最大化窗口中运行，关闭 VSync，并沿用同屏基准的 46° 视场和旧机位。预热至少 3 秒和 120 帧，采样至少 6 秒和 360 帧，记录 `frame_post_draw` 间隔和整帧 draw calls。武将骑马循环挥砍，采样后段触发一次下马消散。其他单位按上一轮的原地跑动或挥砍路径运行。骑手视锥检查随坐姿调整，镜头后移 0.52 m 给坐姿留出余量。该基准覆盖渲染、姿势、残影和消散。

| 36 人样本 | 平均 FPS | P95 帧时间（ms） | 平均 draw calls | 采样帧 |
| --- | ---: | ---: | ---: | ---: |
| [上一轮步战](evidence/benchmark_36.json) | 392.6 | 3.65 | 158.7 | 2,356 |
| [上轮马战](evidence/mount/benchmark_36.json) | 457.4 | 2.89 | 185.8 | 2,745 |
| [第二轮马战](evidence/mount/r2/benchmark_36.json) | 410.2 | 3.47 | 186.5 | 2,462 |
| [第三轮马战](evidence/mount/r3/benchmark_36.json) | 473.5 | 2.60 | 185.7 | 2,842 |
| [第四轮冲刺与近景](evidence/mount/r5/benchmark_36.json) | 416.7 | 3.32 | 185.6 | 2,501 |

隔离初测为 375.5 FPS。姿势循环曾在无格挡时反复对盾牌做基变换，在每帧重复写入关节原位。刀光也随渲染帧过密采样。移除重复运算并将刀光采样上限设为 `SAMPLE_INTERVAL` 120 Hz 后，复测为 416.7 FPS，较第三轮低 12.0%。最低可见人数为 36，记录一次马体素消散。渲染设备为 NVIDIA GeForce RTX 4060 Laptop GPU。 [优化前](evidence/mount/r5/benchmark_36_before_optimization.json) · [优化后](evidence/mount/r5/benchmark_36.json)

- [冲刺录屏 MP4](evidence/mount/r5/mount_showcase.mp4) · [回放事件](evidence/mount/r5/showcase_events.json) · [十一格定格](evidence/mount/r5/mount_sheet.jpg)
- [骑乘取景对照](evidence/mount/r5/framing_compare.jpg) · [马头 HUD 四态](evidence/mount/r5/stamina_hud.jpg) · [冲刺曲线](evidence/mount/r5/sprint_curves.png) · [转向曲线与轨迹](evidence/mount/r5/turn_curves.png)
- [Windows 验证日志](evidence/mount/r5/validate_windows.log) · [Windows 测量输出](evidence/mount/r5/measure_windows.log) · [36 人截图](evidence/mount/r5/crowd_36.png)
- [第二轮盔色对照](evidence/mount/r2/helmet_before_after.jpg) · [闪白对照](evidence/mount/r2/flash_before_after.jpg) · [第一轮持刀对照](evidence/mount/sabre_before_after.jpg)
- [上一轮 200 人结果](evidence/benchmark_200.json) · [上一轮 500 人结果](evidence/benchmark_500.json) · [上一轮动作表](evidence/action_sheet.jpg)

第三方出处见 [NOTICE.md](NOTICE.md)。


## 受控系统

| 状态 | 持续时间与位移 |
| --- | --- |
| 弱 / 普通 / 大硬直 | 0.67 / 1.00 / 1.33 s，分别后退 0 / 0.8 / 1.5 m。骑乘大硬直为 1.66 s。 |
| 昏迷 | 默认 1.5 s，原地，时长可由招式指定。 |
| 击退 | 2.20 s，至少 1.8 m。首秒锁定移动与攻击，后段可以格挡或出手。格挡保留状态，出手立即解控。 |
| 击倒 | 倒地 2.10 s，起身 0.85 s。 |
| 击飞 | 腾空和倒地合计 1.30 s，起身 1.65 s。 |
| 破防 / 落马 | 破防 5.00 s。落马 1.00 s，向受击方向的反方向落地，期间只承受伤害。 |

两种起身状态都能被无控伤害立即结束。起身吃昏迷会转为 1.00 s 的普通硬直。Alt 翻滚可解硬直、击退和破防，翻滚中照常受伤，只免疫硬直。步战技能、疾跑斩、跃马斩离地后，以及普攻出手 0.10 s 后均免疫硬直。T 全程免控，承受伤害。

英雄格挡值上限 100，首领为 120。正面格挡按来袭控制消耗 10–60 点，抵消伤害并保留推力。格挡值归零触发破防，同一击的昏迷、击退、击倒或击飞可覆盖破防。最后一次成功格挡 1.50 s 后以 25 点/s 恢复，完整破防结束时恢复至上限的一半。英雄在首领前方 3 m 内发起攻击时，首领可确定性地举盾 1.2–2.0 s。

骑乘中击退、击倒与击飞对骑手按 0.67 s 弱硬直处理，昏迷保留招式时长。硬直和击退锁住马上左键，马仍可转向、加速和冲刺。昏迷、击倒、击飞使马在 0.25 s 内刹停，控制结束后恢复操控。空中受这些控制时马先飞完，触地即开始制动。硬直中仍可按 B 下马或按 Q 解控跃马。Q 也可中断冲刺和马上左键，受冷却、昏迷和落马限制。Q 起跳后以最高 540°/s 跟随准星水平转向，空旷地面水平行程为 2.80 m。落地伤害和冲击特效从实际落点结算。

从仓库根目录在 WSL 中运行 Windows Godot。视频采用 Movie Maker 录制后用 FFmpeg 编码。

```bash
godot_win=tools/godot/Godot_v4.7.2-stable_win64_console.exe
project="$(wslpath -w "$PWD/voxel_spike/godot")"
control_dir=voxel_spike/evidence/control
output="$(wslpath -w "$PWD/$control_dir")"
"$godot_win" --path "$project" -- --validate=1 "--output=$output"
"$godot_win" --path "$project" --write-movie "$output/control_showcase.avi" \
    --fixed-fps 60 --resolution 1280x800 -- --control-showcase=1 "--output=$output/showcase"
ffmpeg -i "$control_dir/control_showcase.avi" -c:v libx264 -crf 20 -pix_fmt yuv420p \
    -an -movflags +faststart "$control_dir/control_showcase.mp4"
"$godot_win" --headless --audio-driver Dummy --path "$project" -- \
    --control-microbenchmark=1 "--output=$output"
"$godot_win" --path "$project" --audio-driver Dummy --disable-vsync -- --benchmark=36 --screenshot=1 "--output=$output"
```

[控制覆盖表](evidence/control/coverage.json) · [时长、位移与跃马实测](evidence/control/control_measurements.json) · [验证日志](evidence/control/validate.log) · [60 FPS 回放](evidence/control/control_showcase.mp4) · [逐段截图](evidence/control/showcase/) · [三档硬直默认镜头对照](evidence/control/stagger_tiers.png) · [受控微基准](evidence/control/control_microbenchmark.json) · [三次 36 人基准](evidence/control/benchmark_runs/summary.json)

整帧基准在渲染帧读取 Godot 的 `TIME_PROCESS` 和 `TIME_PHYSICS_PROCESS`，报告平均值和 P95。引擎原值每秒更新为窗口峰值，`TIME_PROCESS` 包含渲染同步与提交。脚本总耗时以每帧直接计时计算，涵盖 36 人和骑乘更新、刀光与可见性检查、采样工作，单位均为毫秒。微基准先预热 600 帧，再按 60 Hz 步长采样 3,600 帧。36 个单位分布在 11 种控制及格挡回复中，计时包含覆盖判定、状态推进、推退采样、格挡回复、受控姿势及关节写入。
