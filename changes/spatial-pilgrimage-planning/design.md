# 空间优先巡礼规划设计

状态：空间预览已实现，默认入口待验收切换。术语、验收和决策以[行为规格](proposal.md)为准。

## 现状与影响

本次以 Git HEAD `fc74d08` 的 M1–M3 和工作区已有的 M4 实现为基线。M4 的 186 项／28 套主机测试和通用 iOS 编译是前一轮记录，iPhone 验收尚未完成。

| 范围 | 源码现状 | 拟议处理 |
|---|---|---|
| 生产步行入口 | [RoutePlanningView](../../SeichiTabi/Views/PlanDetail/RoutePlanningView.swift) 和 [RoutePlanningSnapshot](../../SeichiTabi/Services/RoutePlanning/RoutePlanningSnapshot.swift) 要求显式端点和日期时分。旧求解器依据停留、窗口、必访与可选积分生成时间表。 | 保持 Plan Detail 的入口。用地点选择、步行偏好和可选端点作为空间草稿。最终切换时撤掉旧时刻界面及其专用求解器。 |
| M1 分簇 | [ClusterPlanner](../../SeichiTabi/Services/RoutePlanning/ClusterPlanner.swift) 的候选站序、连续切分、预算和稳定排序可复用。候选评分同时推进日程、调用模拟转场、累加窗口与积分结果。 | 沿用候选搜索思想与搜索限额；抽离纯空间／有向步行评分，去除时间窗引导站序与模拟转场闭包。M1 的可行率和最优性只适用于旧指标。 |
| M2 步行服务 | [WalkingClusterPipeline](../../SeichiTabi/Services/RoutePlanning/WalkingClusterPipeline.swift) 同时负责矩阵、分簇、以入簇时刻求值及几何；[ValhallaWalkingProvider](../../SeichiTabi/Services/RoutePlanning/ValhallaWalkingProvider.swift) 依赖旧服务内部的 Matrix。 | 保留有向秒／米、状态、批次、限流、取消、在途合并和 polyline6。将共享 Matrix 放到保留的适配器边界，再删除旧步行生成服务。剥离定时的局部 itinerary；刷新直接基于已采用的有向腿。 |
| M3 时刻转场 | [HierarchicalJourneyPlanner](../../SeichiTabi/Services/RoutePlanning/HierarchicalJourneyPlanner.swift) 拼接步行与 [TransitSchedulePipeline](../../SeichiTabi/Services/RoutePlanning/TransitSchedulePipeline.swift)。端点预算部分在选定分组后才校验。 | 纯空间引擎不依赖 MapKit、时钟或日程。保留锁定与代际保护的行为，删除时刻相关的核心、broker 和供应商接入路径。 |
| M4 原生预览 | [GroupedRoutePreview](../../SeichiTabi/Services/RoutePlanning/GroupedRoutePreview.swift) 做时区换轴、地理拟时长和时间表映射；[GroupedRoutePreviewView](../../SeichiTabi/Views/PlanDetail/GroupedRoutePreviewView.swift) 展示组与交通段。现有预览关闭轨迹请求。 | 保留组和连接卡、地图 URL 构造与返回保留状态。由空间结果直接供卡片和地图使用；只请求采用的组内几何，删除日期转换、转场估时按钮、手填时长和时间表适配。 |
| 数据与配置 | [RoutePlanningSettings](../../SeichiTabi/Models/RoutePlanningSettings.swift) 保存起点、终点、出发与最晚抵达；[BackupService](../../SeichiTabi/Services/BackupService.swift) 的 v2 备份包含可选路线设置和 Spot ID。App 当前只配置矩阵 URL，M2 provider 需要独立 route URL。 | 保留历史字段和验证。新安排按 D4 扩展现有计划路线数据；配置矩阵与几何端点的发布策略。几何不可用时仍提供成本和地图跳转。 |

## 算法选择与目标函数

| 候选方案 | 适用性 |
|---|---|
| 只按直线距离聚类 | 可作为低成本和小规模对照。隔河、过轨道和单向可走时容易给出不实用的簇。 |
| 对现有时间求解器填零或虚拟时刻 | 可快速跑通表面接口，但仍要保留窗口、推进规则和虚拟转场的耦合，也容易把预览里的时间含义带回空间规划。 |
| **复用有界候选站序和连续切分，换成纯步行评分** | 推荐。复用 M1 的有界搜索与稳定顺序，M2 供应真实有向成本，解决步行簇的可用性。少数候选序可能漏掉更好的自由分组，需与小样本穷举对照并记录质量差异。 |

### 候选与评分

1. 对小规模先获取有向 dense 矩阵。以用户原始顺序、空间多起点最近邻和有限的有向路网候选序生成候选站序。每个固定顺序用动态规划精确连续切分。最多四个种子，各生成空间和有向站序，连同原顺序与反转序去重。求解有 100 点离线上限，独立整簇重排最多三轮；以结果计数记录有限搜索，保留目前最好方案。放宽规模或采用稀疏前，需要新的召回和请求量证据。
2. 固定本次选择集合，确保每个点恰好使用一次。自动成簇要求选定步行腿均有可用成本，并遵守用户明确开启的单腿和累计硬上限。对缺失或无合适连接的点可生成单点簇，同时报告原因。未知边保持未知；已知不可达的反向边只有在候选实际使用该方向时才阻止该走法。单点降级使用户仍可组织地点，整个推荐的矩阵覆盖状态继续显示缺失。
3. 对通过约束的候选，按以下分值比较：**归一化有向步行成本 ＋ 簇边界代价 ＋ 步行偏好超额 ＋ 地理直径超额 ＋ 地理连接代价**。使用用户步行目标与点数归一化，首尾锚点和簇间地理连接用与紧凑度相同的距离尺度，以对数压缩长距离。边界代价抑制全拆单点。紧凑度采用簇内最大直线距离，只衡量地理范围；已选路网腿决定能否走及估计时间。用户的硬上限只在明确设置时生效，普通步行偏好可超出。以米展示长度，评分与预算使用一致的步行时长口径；UI 可做分钟舍入。
4. 相邻簇实际首尾、可选起终点到推荐首尾的地理连接作为低权重的整体质量项参与评分；同分时用稳定 Spot ID 定序。选定簇与簇内顺序后，在同一搜索预算内比较整簇的不同排列，保持锁簇相对次序，优先缩短地理连接。这一步给簇间顺序独立的优化机会，且不改变簇内步行成本。可选端点可引导候选站序；验收样例验证反向设置端点是否能改变同等步行代价下的推荐方向。展示中分开连接与簇内步行；地理距离只用于排序。隔障时地图给出实际跨簇交通，未把空间排序宣传为最快乘车路线。
5. 锁簇在重新规划中视作不可拆分的有序块；保留不同锁块的相对次序。其仍可能不满足新的步行偏好或矩阵证据，此时保留锁定及具体冲突，预览不得静默破坏锁定。明确的预算变化可改变未锁安排，已确认的手动顺序只在用户应用预览后替换。

当前预览权重、步行偏好和 10 点上限见[离线基准](benchmark-results.md)。发布参数须结合真实端点与设备验收。特别比较全单点、超长链、临近但隔路网障碍和端点在不同方向的选择。矩阵缺项应造成结果标记为待补齐，不能用推测成本产生貌似已核实的腿。M2 的五点实验支持 dense 作为起点，尚未建立发布上限或生产容量承诺。

## 运行时边界与错误恢复

`Plan Detail → 空间草稿 → Valhalla 有向矩阵 → Swift 纯值推荐 → 当前安排 → 选定腿几何／外部地图`

- View 负责输入、组／地图展示和操作入口。ViewModel 持有草稿、已采用安排、预览、请求代际和可重试状态。Services 负责成本读取、纯推荐、选定几何和 URL。沿用轻量 MVVM，无需新仓储和公交供应商抽象。
- 相同起终地点的步行连接为零。每个已采用步行段由**有向坐标及对应当前安排**关联，地点位置或顺序变化时，受影响段变为待更新。编辑后普通刷新使用当前排列的腿；重规划才运行候选搜索。预览的几何和成本不能泄漏进已采用安排。
- Valhalla 矩阵不完整或服务失败时，可以先编辑、锁定和打开地图。缺项不填零，已知总和标为部分。route 失败保留矩阵信息，实际轨迹与矩阵估时不一致时明确提示并允许刷新；不可把缺失的折线显示成 Valhalla 步行轨迹。地图跳转使用前簇末站和后簇首站坐标，和端点方向共同从当前排列派生。
- 步行几何是产品要求。实施时为矩阵与 route 使用明确的 HTTPS 配置；现有 Debug 矩阵是公用演示端点，Release 矩阵为空。上线需确认端点、配额和地图署名。其交付验收与公交无关。

## 持久化与回退

**建议复用现有 SwiftData 可选数据字段和可移植 Spot ID。** 在 `routePlanningData` 的兼容编码内加入可选的空间安排，旧键仍同层可读；空间段保存版本、稳定簇 ID、组和站序、锁定及已选步行偏好。按需给旧 Spot 补分配 ID，与本次路线设置同一次保存。用户保存后无需重新获取供应商结果即可恢复排列。新安排不包含营业时刻表、公交时分、矩阵或几何响应。

- 旧库和 v1／v2 备份按原规则解码。原 `start`、`finish`、`departure`、`latestArrival` 继续存储与导出；空间引擎忽略旧时分。读旧数据无需重写；不从停留、窗口或 M4 预览推导新的锁定或顺序，因为它们原来只在会话中存在。
- 导出含空间安排时使用 v3，其余仍用 v2。导入接受 v1／v2／v3，保留既有 v1 清理规则。旧版本即使能打开 SwiftData 的原字段，也可能在保存时丢弃未知编码键。支持旧库升级和旧备份导入；既有 App 对新版本备份的拒绝属于版本边界。留有升级前 v2 备份才可安全回到旧应用的数据快照。
- [PlanSaveService](../../SeichiTabi/Services/PlanSaveService.swift) 的保存失败回退与 [PilgrimageDeleteService](../../SeichiTabi/Services/PilgrimageDeleteService.swift) 的端点删除语义继续适用。删除 Spot 时，在同一次保存移除该 ID 的端点和簇引用，清除空簇并保留剩余次序及锁；失败恢复模型图和原配置数据。序列验证覆盖重复点、未知 ID、跨计划引用以及新旧格式的无效配置。恢复维持现有按计划 ID 跳过重复计划的规则。
- 若 D4 改为会话内安排，空间内核、UI 和地图流程仍可独立交付，备份与删除验证继续保护已有端点、时分和 Spot ID。该选择会改变 SP-8 的新安排恢复契约，需先改规格。

## 移除边界

以下是切换后的待验证候选。只有在 App 入口与构建、主机测试、脚本及备份引用都核对后才移除对应代码。

| 处理 | 候选 |
|---|---|
| 移除时刻专用运行时代码 | `GlobalScheduleEvaluator`、`TransitSchedulePipeline`／Coordinator、`TransitCostBroker`、`TransitRouting`、`MapKitTransitProvider`、`SimulatedTransitProvider`、现有 `HierarchicalJourneyPlanner` 的时间表桥接，以及 M4 的时区适配和补时表单。MapKit 的地点与地图功能继续使用。 |
| 完成迁移后移除旧步行排程 | `RouteEvaluator`、`RoutePlanner`、`RoutePlanningProblem` 的时刻类型、`RouteClock`、旧 ViewModel 和结果页。移除前先迁移 M1／M2 的类型依赖和 Valhalla 的共享 Matrix。名称可延用时只保留清楚的新职责。 |
| 先迁移测试，再退休旧场景 | 用纯空间回归替代 M1 时间窗、M2 入簇时刻、M4 夏令时场景。保留有向步行、未知和不可达、预算、同坐标、轨迹、地图链接、取消及任何持久化回归。M3 模拟班次测试等对应功能退役后撤出运行集合。 |
| 保留证据 | M1–M4 结果、已记录的基准 JSON 和验收记录保留。依赖退役源码的历史脚本须标明可复跑所需的 Git 基线，或迁移到仍受测的新基准；工作区尚未提交的 M4 证据不标成可从旧提交复跑。 |
