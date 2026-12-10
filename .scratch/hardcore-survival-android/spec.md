# Spec: 零成本单人安卓硬核生存游戏（《饥荒》式）

Status: ready-for-agent
- 日期：2026-12-10
- 来源：两轮 `/deep-research` 报告（23 来源 ×2，已核验）综合

## Problem Statement

我想做一款手机上一个人就能玩、体验纯粹硬核生存的游戏——像《饥荒》(Don't Starve) 那样，靠理智/饥饿/生命三条数值条的相互压迫制造压力，死亡就删档重来。但我是一个人开发，没有预算，只能用本地机器（或 Hugging Face Spaces / GitHub Actions 的免费算力）把开发、测试、打包全部跑通，而且只做安卓。

现在的障碍是：研究证明了引擎和构建环节确实能零成本，但「AI 能压缩多少工期」「真实工期和现金基线」这类说法全部被证伪，不能照搬；到底该按什么架构落地、在哪些边界做测试、怎么绕开 iOS 的 $99/macOS 门槛和 Google Play 的 $25，之前没有定论。我需要一份可执行、可验证的规格，把已经证实的事实固化为决策，把未证实的部分明确排除，让我或一个 agent 能直接开工。

## Solution

用 Godot 4（MIT、完全免费、内置独立 2D 管线）做一款仅面向安卓的 2D 硬核生存游戏。核心是一个**无头可测的纯逻辑仿真核心**：所有生存规则（昼夜循环、三条数值条、黑暗理智惩罚、暗影生物阈值、永久死亡）都收拢在它内部，与渲染完全解耦，因此可以在 GitHub Actions 里用 GUT/gdUnit4 无头跑测试，无需真机或图形环境。构建侧再用同一套免费 CI 断言 Android AAB 能成功导出。

数值全部从《饥荒》官方 wiki 已核实的基线出发，但写在运行时配置里而不是代码里，便于调参而不改代码。发行走 itch.io（免审批、无前置费用、抽成可自定）作为零成本主路径；Google Play 的 $25 一次性注册费作为「将来想覆盖主流安卓用户时再决定」的可选项，不进入本期。AI 只用于本地/免费档辅助，不依赖任何付费 API，且不承诺任何量化提速。

## User Stories

1. As a solo player, I want an 8-minute day divided into dawn/day/dusk/night phases, so that I must plan my actions within a limited daylight window.
2. As a solo player, I want night to require holding a light source, so that darkness itself becomes a tangible threat.
3. As a solo player, I want sanity to drain and Charlie to attack in total darkness, so that "no light" has a clear, predictable consequence.
4. As a solo player, I want sanity drain to slow at dusk or near a light source, so that light placement carries strategic value.
5. As a solo player, I want hunger capped at 150 and draining 75 per game day, so that eating is a daily necessity rather than an occasional act.
6. As a solo player, I want health to bleed away once hunger hits zero until I eat or die, so that ignoring hunger is genuinely lethal.
7. As a solo player, I want shadow creatures to materialize and attack when sanity falls below 15% of its maximum, so that mental collapse is a real danger.
8. As a solo player, I want shadow creatures to disappear once sanity recovers past the safe threshold, so that I can claw back from the brink.
9. As a solo player, I want death to permanently delete the world by default, so that every decision carries hardcore, irreversible weight.
10. As a solo player, I want a few rare revival items as the only way to avoid a wipe, so that staying alive requires deliberate preparation.
11. As a solo player, I want gathering, crafting, and building loops, so that I can progressively reshape the world instead of only enduring it.
12. As a solo player, I want to play on my phone without a network connection or account, so that I can pick it up anytime without external dependencies.
13. As a solo player, I want a 2D pixel-art look with pseudo-3D perspective, so that the phone experience feels like Don't Starve.
14. As a solo player, I want consistent, predictable rules, so that a failure is understandable rather than feeling random.

15. As a solo developer, I want an entirely free engine with no royalties or revenue share, so that the zero-cost constraint holds at the tooling layer.
16. As a solo developer, I want all survival numbers centralized in runtime config rather than hardcoded, so that tuning needs no code change or logic republish.
17. As a solo developer, I want the simulation core to be pure logic with no Godot nodes or rendering, so that it can be tested in a headless environment.
18. As a solo developer, I want a single `tick(state, delta)` entry point driving all rules, so that tests assert external behavior at exactly one boundary.
19. As a solo developer, I want headless GUT/gdUnit4 tests on GitHub Actions, so that every change is verified automatically for free.
20. As a solo developer, I want save/load round-trip tested at an isolated boundary, so that permadeath and revival states cannot break through serialization errors.
21. As a solo developer, I want CI to assert that the Android AAB exports successfully, so that packaging failures surface at commit time, not release time.
22. As a solo developer, I want build artifacts optionally uploaded to itch.io or an asset directory, so that publishing is repeatable and reversible.
23. As a solo developer, I want CI action versions pinned (avoiding the upload-artifact@v4 deprecation), so that builds do not silently break on upstream changes.
24. As a solo developer, I want free-tier AI running locally to assist code and art iteration, so that no API charges are incurred.
25. As a solo developer, I want to make no claim of "AI saved X hours/X dollars", so that the plan does not rest on refuted premises.
26. As a solo developer, I want a fully free art pipeline (self-drawn frames or free-tier tools), so that the asset stage preserves zero cost.
27. As a solo developer, I want Android-only scope with no iOS, so that I avoid the macOS + Xcode + $99/year barrier.
28. As a solo developer, I want a launch channel outside Google Play, so that I can validate for free on itch.io first.
29. As a solo developer, I want all third-party model calls to stay local/free-tier, so that the "zero cost is ironclad" rule holds.
30. As a solo developer, I want to ship the minimal playable loop first (day/night + three bars + permadeath), so that I validate the core experience before stacking features.
31. As a solo developer, I want CI to fail loudly with no silent fallback, so that problems are never papered over.
32. As a maintainer, I want every decision in the spec traceable to verified or unverified evidence, so that blog estimates never become commitments later.

## Implementation Decisions

- **引擎**：Godot 4，MIT 协议、无版税/订阅/席位费；用其内置独立 2D 渲染管线与瓦片地图（注意 4.3 起 TileMap 由 TileMapLayer 取代，按目标版本选用）。引擎本身产生零现金成本。
- **平台范围**：仅 Android。导出目标为 Android App Bundle（.aab）——Google Play 自 2021-08 起要求新应用使用 AAB，以此作为打包格式的统一目标；不导出 iOS（避开 macOS/Xcode 与 $99/年）。
- **仿真核心模块**（新建、核心）：纯逻辑组件，不引用渲染节点、资源加载或平台 API。唯一入口 `tick(世界状态, 时间增量) -> (新状态, 事件列表)`。它独占以下规则的权威定义：
  - 时间：一天 8 分钟 = 16 段 × 30 秒，三阶段（白天/黄昏/夜晚）按固定比例推进。
  - 饥饿：上限 150，每游戏日消耗 75（约 9.375/分钟）。
  - 生命：饥饿归零后以 1.25/秒流失，直到进食或死亡。
  - 理智：完全黑暗中 -50/分钟；黄昏及近光源处 -5/分钟。
  - 暗影生物：理智 ≤ 该角色上限的 15% 时实体化并攻击；≥ 17.5% 才消失。
  - 黑暗攻击：无光源的完全黑暗中触发查理式伤害。
  - 永久死亡：死亡且未使用复活道具时，发出「世界重置」事件并清空世界状态。
- **数值配置**：上述全部阈值与速率放在运行时配置文件中，由仿真核心在启动时读取；代码里不写死数值。调参只改配置，不动逻辑。
- **光照与视野**：光照作为仿真核心的输入之一（玩家是否持有光源、距光源距离），渲染层只负责表现，不参与规则判定。
- **存档模块**（新建）：把世界状态序列化/反序列化，边界清晰可往返测试。默认行为与永久死亡语义一致：未复活则世界不可恢复。
- **内容/制作循环**（后续阶段）：采集、配方、建造等系统必须复用同一仿真核心的 `tick` 入口，不得另起一套时间或数值逻辑，避免出现第二套权威规则。
- **美术与动画**：默认逐帧自绘（免费工具），角色动画以最小状态机驱动；若评估 Spine 免费档，须先确认其免费许可在当前收入情形下的适用性，否则不引入。不依赖任何付费资产或付费 AI 图像服务。
- **测试接缝一（仿真核心）**：最高优先级的唯一逻辑接缝。GUT/gdUnit4 在 ubuntu-latest 无头运行，直接喂状态与时间增量、断言输出状态与事件；不启动图形、不依赖真机。
- **测试接缝二（CI 导出）**：构建接缝。GitHub Actions 用 setup-godot@v2 安装 Godot 4，调用 Godot 的 Android 导出流程产出 .aab，并以 `if: always()` 上传报告/产物；固定 action 版本以规避弃用告警。公开仓库无限量、私有仓库每月 2000 分钟免费额度，构建与测试现金成本为零。
- **发行**：本期主路径 itch.io——免审批、无前置费用、平台抽成可自定（默认 10%）；支付侧注意每笔 $0.30 + 2.9% 手续费与最低 $2 定价建议。不采用 F-Droid（要求应用及全部依赖、构建工具均为 FOSS，闭源商业游戏不可行）。
- **可选发行（本期不做）**：Google Play 一次性 $25 注册费作为将来实现的主覆盖渠道；自有网站直传 APK 作为零成本补充，其可信度与转化代价另评估。
- **AI 使用边界**：仅本地/免费档模型辅助，不调用付费 API；不把「AI 省 X 小时/X 美元」写进计划或验收标准。
- **原型说明**：无既有原型；仿真核心的 `tick(状态, 时间增量) -> (新状态, 事件列表)` 形状是本 spec 定义的接口契约，尚未有代码实现。

## Testing Decisions

- **好测试的标准**：只断言外部可观察行为——给定世界状态与时间增量，检查输出状态与事件是否符合规则；不检查内部字段布局、节点树或渲染实现。测试应能在无图形、无真机、无网络的环境下运行。
- **被测模块**：
  - 仿真核心：时间阶段推进与 8 分钟周期；饥饿按日消耗与归零后的生命流失；黑暗/黄昏/近光下的理智变化率；理智阈值处暗影生物出现与消失；黑暗攻击事件；死亡后的世界重置事件。
  - 存档模块：状态往返一致性；永久死亡语义下不可恢复的状态边界。
  - 构建/CI：在 GitHub Actions 中成功产出 .aab，失败时非零退出并上传报告。
- **测试基础设施**：Godot 无头模式 + GUT 或 gdUnit4（任选其一，不重复搭建），运行在 GitHub Actions `ubuntu-latest`；setup-godot@v2 负责安装。
- **先例**：研究已确认存在可复用的公开模式——setup-godot 的无头安装、GUT/gdUnit4 双 job 并行 + `if: always()` 上传、`godot-android-export` action 导出 APK/AAB。沿用这些成熟接缝，不自造 CI。

## Out of Scope

- iOS、桌面端、主机端、Web 导出。
- 多人联机、账号系统、云存档、广告与内购。
- Google Play 上架（$25 注册费）与任何付费分发渠道；本期只做 itch.io 及零成本补充路径。
- F-Droid 主仓库（FOSS 合规要求与闭源商业游戏冲突）。
- 《饥荒联机版》(DST) 专属机制：季节、洞穴、角色差异化数值、团队玩法；本期只实现单机版已核验的核心基线。
- 付费工具、付费资产、付费模型/API；任何需要付费档才能成立的方案。
- 对「AI 压缩工期」的量化承诺，以及 9 个月工期 / 0.5–1.5 万人民币预算等博客估算（证据等级低，不作为验收标准）。
- HF Spaces 承担构建/导出：本轮研究未验证其可行性，不作为方案依赖。
- 完整美术量产、音效音乐、本地化、剧情内容。

## Further Notes

- **事实等级**：引擎 MIT 免费、GitHub Actions 免费额度、itch.io 零前置费用、F-Droid FOSS 要求、Google Play $25、AAB 要求，均为官方一手或高置信核验；三条数值条的《饥荒》基线来自官方 wiki，逐字核实。
- **证据空白**：单人工期与现金成本、AI 提速的全部量化说法、HF Spaces 可行性、零成本覆盖大量安卓用户的分发渠道——均未获得可信基线，因此本 spec 不把它们写成承诺或依赖。
- **风险**：CI action 版本漂移（已锁定并关注弃用告警）；itch.io 自 2026 起过滤批量低质 AI 内容，AI 生成资产需注意质量与原创性；Godot 4.x 版本变更（TileMapLayer 替代、部分 Android/iOS 支持标记 experimental）。
- **项目归属**：本项目为全新代码库，尚无 GLOSSARY.md / ADR / docs/agents 约定；按环境既有本地 markdown tracker 惯例发布，后续成熟时再补领域文档。
- **发布位置**：`.scratch/hardcore-survival-android/spec.md`（本地 markdown tracker，Status: ready-for-agent）。
