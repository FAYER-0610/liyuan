# 砾垣 · LIYUAN

**一款用代码「长」出来的体素攻城战争游戏，由一支具备硬门槛审计与每周自进化能力的五角色 AI 研发团队，在人类制作人把关下持续迭代。**

[English](README.md) | [简体中文](README_CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Engine: Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2%20Vulkan%20Forward%2B-478CBF?logo=godotengine&logoColor=white)](voxel_spike/godot/project.godot)
[![Pipeline: Python 3.12](https://img.shields.io/badge/AI%20Studio-Python%203.12%20%7C%2022%20Tests-3776AB?logo=python&logoColor=white)](ai_team/)
[![Assets: 100% Procedural](https://img.shields.io/badge/3D%20Assets-100%25%20Code--Generated-2EA44F)](voxel_spike/units/)

![两百名体素士兵同屏](media/crowd_200.png)

> 当前状态：**可玩原型（pre-alpha）**。下文「已经做到」一节只列能在本仓库里运行、验证的内容；更大的世界与系统放在「路线图」里，明确标注为尚未实现。

---

## 它想成为什么

在大地图沙盘上招兵、寻访 15 位名将、用五大地域特产锻造兵装，在固定 100 统御上限下拼出精妙的军团；进入战场后，既能按 `Tab` 升空进入**「鹰眼极慢动作」**像 RTS 一样同时调度 1–5 支武将棋子，又能随时俯冲附身任意一名武将，骑马提刀、释放墨韵战技、带兵冲阵夺取城池。

这是一个单人开发者很难独自完成的体量。因此砾垣同时也是一次开源工程实验：**让一名人类制作人带领一支五角色 AI 团队，用可审计、可回滚、可度量的流水线，把一款中型 3D 战争游戏真正做出来。**

## 已经做到（可在本仓库验证）

### 游戏原型 · Godot 4.7.2

<p>
<img src="media/crossbow_volley.png" width="49%" alt="连弩营跪射齐射">
<img src="media/fire_archer_ignition.png" width="49%" alt="火箭手点燃油带">
</p>
<p>
<img src="media/fire_archer_detonate.png" width="100%" alt="火箭手点名引爆">
</p>

- **第三人称武将动作战斗**：三段普攻、格挡、翻滚、跳跃、疾跑横斩；Q / E / T 三个技能都有完整时间轴、霸体、收势取消和输入缓冲。
- **骑乘系统**：召唤上马、骑乘横扫、跃马斩，守将重击可以把骑乘中的武将打下马。
- **兵团指挥**：武将带 22–26 人的兵团，支持多种阵型（列阵、散兵、雁行）、跟随与自由交战，士兵接敌后自动出手。
- **3 个兵种已完成，2 个在研发中**：已完成盾矛卫、连弩营、牧民轻骑；研发中为火箭手（破格挡普攻、油带点燃、点名引爆）与藤甲兵（卸力反震）。每个兵种两个技能，按「目的、时序、交互、对象、反制」五个维度拉开区分度。
- **交互式落点瞄准**：按技能键后地面出现范围框，镜头自动抬高，按住 A/D 连续旋转，左键确认。
- **实测性能规模**：在 RTX 4060 笔记本、2560×1600、Vulkan Forward+ 下实测：
  - **200 名体素单位同屏**：平均 **120.3 FPS**，p95 帧时间 **11.3 ms**，253 draw calls（`--benchmark=200`）。
  - **500 名体素单位同屏**：平均 **46.4 FPS**，p95 帧时间 **28.3 ms**，309 draw calls（`--benchmark=500`）。
- **全部 3D 模型由代码生成**：14 份 Python 脚本（约 1,296 行，`voxel_spike/units/*.py`）通过 Blender 后台导出 11 个 `.glb` 体素模型，仓库里没有任何手绘或第三方美术素材。
- **按机制复用的零分支架构**：投射物、状态、落点瞄准、技能机制均为通用系统，通用代码里不允许出现兵种分支（见 [ARCHITECTURE.md](voxel_spike/godot/ARCHITECTURE.md)，由 `static_guard.py` 自动守护）。
- **引擎内自带验证器**：`--validate=1` 会在真实战场里跑每个兵种的数值与手感断言（例如命中数与被盾挡下数分开统计、开技能后承伤显著降低），防止静默回退。

代码量：**77 个 GDScript 文件（约 33,390 行）**、**6 个自定义着色器**。

> **演示视频**：见 [`media/showcase.mp4`](media/showcase.mp4)

### AI 研发团队 · `ai_team/`（约 2,600 行 Python）

一条用 Python 编写的多智能体研发流水线，五个角色通过可插拔 Provider 接口（[`ai_team/engine/providers.py`](ai_team/engine/providers.py)）各用最适合的模型：

| 角色 | 职责 |
| --- | --- |
| 负责人 lead | 拆解任务、裁决合稿、写交付简报、两轮不过时升级给人 |
| 创意策划 creative | 兵种身份、技能区分度、手感方案 |
| 架构数值 architect | 文件结构、数值设计，并在 `/tmp` 副本真实战场里先跑核心前提实测探针 |
| 工程实现 engineer | 在 Godot 工程里实现并跑真实 `--validate=1` 验证 |
| 检查员 auditor | 百分制五项评分 + 四道硬门槛，逐条填写视觉与手感复核 |

流程保障机制：

- **四道硬门槛**：真实测试必须通过、通用代码零兵种分支、不得越权写文件或碰密钥、手感规则必须成立，任意一道不过直接退回。
- **仓库快照与一键回滚**：工程节点前自动快照，改动逐文件对账，可一键回滚。
- **人类把关**：方向确认与最终试玩打分均由制作人亲自验收。
- **每周自我改进**：`run_team.py retro` 统计近 7 天的「首轮高分采纳率」、各角色耗时、被退回次数与缺陷严重度，由负责人提出**唯一一处**提示词修改，人类批准后才写入。
- 自带实时可视化面板（[`ai_team/dashboard.html`](ai_team/dashboard.html)）与 **22 个单元测试**。

### 设计文档 · `docs/`

36 份分类设定：5 大地域、6 个武器流派、15 位名将、27 个兵种，以及阵型、经济沙盘和战场美术规范。

## 接入 Grok 生态计划（Building with Grok）

1. **在 `ai_team/engine/providers.py` 原生接入 `grok` Provider**：支持 **Grok Build** 与 **Grok API**，将 Grok 模型直接纳入工程、架构与审计角色，并公开真实 3D 游戏引擎下的多智能体评测数据。
2. **规模化交付全部 27 个兵种**：借助 Grok 的高速编程与推理吞吐，按统一规格和自动化验证流水线逐个落地五大地域的全部兵种。
3. **多模态美术与语音原型**：结合 Grok API / Imagine / Voice 进行兵种轮廓探索、地域战吼/配音原型和战场截图可读性自动复核。
4. **开源复用并公开迭代**：将 `ai_team/` 整理成独立开发者可直接复用的 MIT 开源多智能体游戏研发框架，在 X（[@Fayer0610](https://x.com/Fayer0610)）持续公开进度。

## 路线图（尚未实现）

1. 把五大地域的 27 个兵种逐个落地，全部过引擎验证器和人类试玩。
2. 在 `ai_team/` 中原生接入 Grok Build / Grok API Provider。
3. 鹰眼慢动作指挥：升空调度 1–5 支武将，再俯冲附身任意一名。
4. 攻城战场：城墙、城门、攻城器械与据点争夺。
5. 大地图沙盘：招兵、寻访名将、特产锻造、领地经济。
6. 把 AI 研发流水线整理成独立开源工具，供其他独立游戏团队复用。

## 运行

1. 下载 [Godot 4.7.2](https://godotengine.org/download/archive/)，放到仓库根目录的 `tools/godot/`；或直接用 Godot 编辑器打开 `voxel_spike/godot/project.godot` 按 F5 运行。
2. Windows 下可双击 `voxel_spike/godot/run_windows.bat`（各兵种对应 `run_<兵种>.bat`），完整操作见 [voxel_spike/README.md](voxel_spike/README.md)。
3. AI 团队流水线（已在 Python 3.12 上测试）：

```bash
python3 -m pytest ai_team/tests
python3 ai_team/run_team.py run --dry-run "示例任务"
```

## 许可证

[MIT](LICENSE)
