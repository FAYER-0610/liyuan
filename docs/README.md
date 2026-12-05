# 《砾垣》（INKWALL）全量设计文档索引与维护指南

> **总纲入口**：[`worldview_and_gameplay_design.md`](worldview_and_gameplay_design.md)  
> **现有 Godot 试玩原型**：[`../voxel_spike/README.md`](../voxel_spike/README.md)

本目录将《砾垣》（*INKWALL: Silk & Siege*）的全部世界观、战斗规则、武器技能、名将、兵种、阵型、经济沙盘与战场美术规范**按 7 大模块分类拆分**，每个子主题独立成文，方便后续开发期间定向修改与迭代，不再需要翻找超长单文件。

---

## 目录导航总表

### 01 · 世界观、历史与五大板块 (`01_world/`)
| 文件 | 内容说明 |
|---|---|
| [`00_history_and_ink_lore.md`](01_world/00_history_and_ink_lore.md) | 大玄盛世、墨脉崩裂、玄墨灵矿（墨晶）、诸色墨气与百夫统御法度 |
| [`01_origins.md`](01_world/01_origins.md) | 主角 4 套开局自选出身详细配置、专属被动与起手事件 |
| [`02_region_zhongyuan.md`](01_world/02_region_zhongyuan.md) | 中原腹地（`R1`）：砾垣关/磐州城等 6 处据点、精钢丝绸特产、攻防特点 |
| [`03_region_beimo.md`](01_world/03_region_beimo.md) | 北疆大漠（`R2`）：苍狼王庭/白沙驿/阴山马场、良马异兽、攻防特点 |
| [`04_region_xiyu.md`](01_world/04_region_xiyu.md) | 西域丝路（`R3`）：金沙商堡/昆仑雪关/陨坑、陨铁猛火油、攻防特点 |
| [`05_region_nanjiang.md`](01_world/05_region_nanjiang.md) | 南疆山林（`R4`）：青藤寨/百越王城/象谷、灵木生漆毒草、攻防特点 |
| [`06_region_donghai.md`](01_world/06_region_donghai.md) | 东海匠港（`R5`）：天工巨港/墨崖船坞/硝岩岛、硝石墨枢芯、攻防特点 |

### 02 · 武将武器流派与四技能体系 (`02_weapons_and_skills/`)
| 文件 | 内容说明 |
|---|---|
| [`00_combat_and_control_rules.md`](02_weapons_and_skills/00_combat_and_control_rules.md) | `Q/E/R/T` 四键槽位规范、受控 6+2 状态与覆盖矩阵、格挡/解控/免控、5 类伤害克制 |
| [`01_longblade.md`](02_weapons_and_skills/01_longblade.md) | `W01` 长刀（对齐现有试玩并扩充 `R` 技、5 选 3 常规池 + 2 选 1 绝技池） |
| [`02_sword_and_shield.md`](02_weapons_and_skills/02_sword_and_shield.md) | `W02` 刀盾（前排铁壁、强制破防、群体护盾技能池） |
| [`03_spear.md`](02_weapons_and_skills/03_spear.md) | `W03` 长枪（马战冲枪、反骑落马、位移型纠缠技能池） |
| [`04_modao_and_heavyaxe.md`](02_weapons_and_skills/04_modao_and_heavyaxe.md) | `W04` 陌刀 / 重斧（大硬直、蓄力破盾、斩马旋风技能池） |
| [`05_bow_and_musket.md`](02_weapons_and_skills/05_bow_and_musket.md) | `W05` 战弓 / 火铳（狙杀、焦墨火雷、无敌帧后跳、饱和炮火技能池） |
| [`06_dual_blades.md`](02_weapons_and_skills/06_dual_blades.md) | `W06` 双刀（背袭暴击、瘴烟潜行、吸附型纠缠斩首技能池） |

### 03 · 主角养成与 15 位传奇名将 (`03_heroes/`)
| 文件 | 内容说明 |
|---|---|
| [`00_hero_progression_and_bond.md`](03_heroes/00_hero_progression_and_bond.md) | 主角四维修为、爵位与带将上限、100→120 名将虎符、零抽卡招募、羁绊 Lv.5 拜师偷学 |
| [`01_heroes_zhongyuan.md`](03_heroes/01_heroes_zhongyuan.md) | 中原 3 名将：`H01` 铁岳、`H02` 断沧、`H03` 沈墨玄 |
| [`02_heroes_beimo.md`](03_heroes/02_heroes_beimo.md) | 北疆 3 名将：`H04` 阿史那·朔风、`H05` 赫连苍狼、`H06` 苏合日 |
| [`03_heroes_xiyu.md`](03_heroes/03_heroes_xiyu.md) | 西域 3 名将：`H07` 巴图尔·烈阳、`H08` 萨菲娅、`H09` 阿兹拉姆 |
| [`04_heroes_nanjiang.md`](03_heroes/04_heroes_nanjiang.md) | 南疆 3 名将：`H10` 青篁、`H11` 岩象大祝·蒙巴、`H12` 阿萝 |
| [`05_heroes_donghai.md`](03_heroes/05_heroes_donghai.md) | 东海 3 名将：`H13` 公输离、`H14` 墨弦、`H15` 戚沧海 |

### 04 · 五大板块 27 支兵种图鉴与军魂库 (`04_units/`)
| 文件 | 内容说明 |
|---|---|
| [`制作兵团攻略.md`](04_units/制作兵团攻略.md) | 兵团制作与手感规范：技能打断分类（`interrupt_by`）、技能结束自动进 `V`（`finish_to_free`）、索敌与 `X` 衔接、无敌防扎堆、8 步制作流水线与避坑清单 |
| [`00_unit_framework_and_doctrines.md`](04_units/00_unit_framework_and_doctrines.md) | 1★～5★ 数值基准、老兵 Lv.1～15、精炼体系、兵类克制矩阵、24 枚军魂/墨印词条库 |
| [`01_units_zhongyuan.md`](04_units/01_units_zhongyuan.md) | 中原 7 兵种：`U101` 乡勇 ～ `U103` 盾矛卫（对齐 Demo）～ `U106` 玄墨重甲卫 / `U107` 镇岳机关盾车 |
| [`02_units_beimo.md`](04_units/02_units_beimo.md) | 北疆 5 兵种：`U201` 草原斥候 ～ `U204` 苍狼驯兽骑 ～ `U205` 霜鬃异兽重骑 |
| [`03_units_xiyu.md`](04_units/03_units_xiyu.md) | 西域 5 兵种：`U301` 驿路民团 ～ `U303` 长枪方阵 ～ `U305` 沙曜傀儡卫 |
| [`04_units_nanjiang.md`](04_units/04_units_nanjiang.md) | 南疆 5 兵种：`U401` 山林猎户 ～ `U402` 藤甲兵 ～ `U404` 灵藤巨象兵 ～ `U405` 林灵木偶营 |
| [`05_units_donghai.md`](04_units/05_units_donghai.md) | 东海 5 兵种：`U501` 海港民团 ～ `U503` 神机火铳营 ～ `U505` 炎墨机关炮车 |

### 05 · 阵型、微操指令与鹰眼 RTS (`05_formations_and_tactics/`)
| 文件 | 内容说明 |
|---|---|
| [`00_formations_catalog.md`](05_formations_and_tactics/00_formations_catalog.md) | 9 种阵型（4 通用 + 5 兵类专属，`阵01`～`阵09`）、27 支兵团各自的 2～3 个阵型、体型缩放与减员重排 |
| [`01_regiment_commands_and_ai.md`](05_formations_and_tactics/01_regiment_commands_and_ai.md) | `F1~F3 / X / V / C / 1 / 2` 微操规则、士兵 AI 状态机、碰撞间距与士气溃逃 |
| [`02_eagle_eye_rts_and_switching.md`](05_formations_and_tactics/02_eagle_eye_rts_and_switching.md) | `Tab` 鹰眼极慢动作（12% 流速）RTS 指挥、双击俯冲切将、托管 AI 与 Godot 实现要点 |
| [`03_tactical_skill_targeting.md`](05_formations_and_tactics/03_tactical_skill_targeting.md) | 兵团技能交互瞄准体系：统一操作流、8 种战术几何（含预警直线/弧形掠切/抛物跃垣/警戒扇区/手动掷敌/城墙吸附）与 `ground_target` 扩展字段 |

### 06 · 经济、城池建设、遗迹与 MVP 沙盘 (`06_economy_and_sandbox/`)
| 文件 | 内容说明 |
|---|---|
| [`00_specialties_and_crafting.md`](06_economy_and_sandbox/00_specialties_and_crafting.md) | 全图 26 项资源/特产定价与跨区贸易差价、兵装锻造、补损与精炼公式 |
| [`01_settlements_and_fiefs.md`](06_economy_and_sandbox/01_settlements_and_fiefs.md) | 6 类据点层级、4 大城池设施 Lv.1～3 建造成本与自动产出、每日军饷平衡 |
| [`02_ruins_mercenaries_and_events.md`](06_economy_and_sandbox/02_ruins_mercenaries_and_events.md) | 5 座前朝古遗迹副本 Boss、酒馆雇佣兵与 10 种词条前缀、6 级外交与动态事件 |
| [`03_hexi_mvp_campaign.md`](06_economy_and_sandbox/03_hexi_mvp_campaign.md) | 第二步「河西走廊」迷你沙盘 MVP 蓝图（9 据点 + 2 遗迹 + 4 名将 + 10 兵种 + 12 h 节奏） |

### 07 · 攻城战场、体素美术与 HUD (`07_battlefield_and_art/`)
| 文件 | 内容说明 |
|---|---|
| [`00_siege_mechanics_and_maps.md`](07_battlefield_and_art/00_siege_mechanics_and_maps.md) | A/B/C 据点与补给点规则、6 类攻守器械、五大板块城池拓扑与同屏性能红线 |
| [`01_voxel_art_vfx_and_ui.md`](07_battlefield_and_art/01_voxel_art_vfx_and_ui.md) | 体素高度与轮廓规范、六色墨气 Shader 色板、动作/鹰眼双 HUD 布局与音效低通设计 |

---

## 编号规范与后期修改约定

| 编号前缀 | 对应实体 | 修改联动提醒 |
|---|---|---|
| `R1 ~ R5` | 五大地貌板块 | 改动特产名称时，同步更新 `06_economy_and_sandbox/00_specialties_and_crafting.md` 与对应 `04_units/` 配方 |
| `ORG_01 ~ ORG_04` | 主角开局自选出身 | 初始兵团与物资均引用自 `04_units/` 与 `06_economy_and_sandbox/` |
| `W01 ~ W06` | 六大底层武器流派 | 修改技能键位或受控规则时，同步对照 `02_weapons_and_skills/00_combat_and_control_rules.md` |
| `H01 ~ H15` | 15 位传奇名将 | 每位名将严格绑定 1 个 `W0x` 武器模组与 1 个独门绝技 `T` |
| `U101 ~ U505` | 27 支板块兵团 | 第一位数字为板块号（`1`中原/`2`北疆/`3`西域/`4`南疆/`5`东海），统御按兵种取星级区间内的值（1★ 15～20 / 2★ 25～35 / 3★ 40～50 / 4★ 55～65 / 5★ 70～80，均为 5 的倍数） |
| `阵01 ~ 阵09` | 9 种战斗阵型，每个兵种配 2～3 种（`F1~F3` 只指按键） | 增删阵型后检查对应兵种的「可用阵型」字段 |
