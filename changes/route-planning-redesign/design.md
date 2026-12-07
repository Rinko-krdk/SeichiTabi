# 分层巡礼路线规划设计

[行为提案](proposal.md) · [里程碑与验证](tasks.md)

本文记录以时间表为目标的 M1–M4 设计。以空间和步行为目标的预览及其方案见[新设计](../spatial-pilgrimage-planning/design.md)。

## 现有实现与复用

| 入口或组件 | 已核对的实现 | 复用或调整 |
|---|---|---|
| Plan Detail、Plan Route | SwiftUI 页持有草稿、时间选择和结果导航。 | 沿用现有入口和输入，结果加入簇、转场与估时状态。 [路线页](../../SeichiTabi/Views/PlanDetail/RoutePlanningView.swift) |
| 快照、协调器 | 快照携带时区，并校验起终点、行程时分、坐标、候选和访问窗口。ViewModel 汇总有向路段，区分缺失和不可达，有短期估时复用、取消和迟到结果保护。 | 保留快照和生成生命周期。协调器分别处理局部步行与时刻相关的转场。 [快照](../../SeichiTabi/Services/RoutePlanning/RoutePlanningSnapshot.swift) · [协调器](../../SeichiTabi/ViewModels/RoutePlanningViewModel.swift) |
| 步行估时 | Valhalla 服务批量计算有向步行成本，秒数进位到分钟并校验矩阵响应。当前请求覆盖全局求解可用边。 | 复用请求和解析。分簇阶段决定所需边，并统计实际发送的矩阵元素。 [步行服务](../../SeichiTabi/Services/RoutePlanning/WalkingTravelTimeService.swift) |
| 优化 | 评估器推进到达、等待、停留和离开，精确搜索有序子集。App 上限五候选，离线精确求解上限九个。 | 作为小簇的带时间窗定向越野模型（OPTW），沿用必访校验、积分和稳定平局规则。全局时间表负责接续。 [评估器](../../SeichiTabi/Services/RoutePlanning/RouteEvaluator.swift) · [求解器](../../SeichiTabi/Services/RoutePlanning/RoutePlanner.swift) · [OPTW 研究](https://biblio.ugent.be/publication/1143660) |
| 数据与备份 | 基础路线设置是计划上的可选数据字段，Spot 有便于备份恢复的可移植标识。删除 Spot 同时清除端点。 | 继续复用。用户输入和会过期的供应商响应具有不同生命周期，保存新字段前验证兼容性。 [路线设置](../../SeichiTabi/Models/RoutePlanningSettings.swift) · [备份服务](../../SeichiTabi/Services/BackupService.swift) |
| Google 依赖 | 当前跟踪的 App 和项目配置中未发现 Google Routes SDK、端点或 Key 配置。此前 Google 探查脚本在临时目录且未发出真实请求。 | Google 集成使用公开 Maps HTTPS 跳转。 [Google Maps URLs](https://developers.google.com/maps/documentation/urls/get-started) |

## 关键设计与风险

- **静态步行和时刻相关转场。** 保留现有步行矩阵。转场查询使用端点、模式、出发或抵达方向及绝对时刻，整日时间用明确的目的地时区呈现。MapKit 在指定出发时间时会把请求时间复制到 expectedDepartureDate，校验是否会错过班次时应比较 ETA、抵达时间和独立的时刻表。 [MapKit 日期](https://developer.apple.com/documentation/mapkit/mkdirections/request/departuredate) · [预计出发字段](https://developer.apple.com/documentation/mapkit/mkdirections/etaresponse/expecteddeparturedate)
- **首次生成和手动编辑。** 初次规划允许由有向步行图生成分组，并自动选择簇序和簇内站序。用户编辑后，草稿记录该安排。普通重算使用当前成员和顺序，复算受影响的簇、前后转场以及下游时间。锁定安排在显式重优化时也约束候选。对重优化结果先展示变更或冲突，用户应用后写入。实现前需定义锁定的成员及顺序粒度，以及如何在局部重算里处理地点删除。
- **局部最优和全局接续。** 簇内优化采用具体入簇时刻与预算。初版以最终访问序列的首尾作出入口。局部更快的顺序可能把出口移到转场更慢的位置，基准记录此差异，多出入口联合搜索留在后续。
- **硬门槛和软偏好。** 对实际经过的有向步行边校验可达性及明确设置的用户预算。强制访问窗口、必访和整日明确截止属于全日硬约束。默认直径、推荐步行和目标簇时长只计软代价。长点对可能经第三站顺路访问。未知边触发待验证状态，已知硬冲突用于排除自动候选，手动安排保留且标出冲突。
- **请求规模。** 先本地筛候选邻接，再请求所需矩阵。初筛导致必访点无可行分组时，可在预算内补查相邻边，仍缺失则反馈覆盖范围。来源集合乘目的集合是实际请求体规模，即使所需边稀疏也可能产生冗余元素。比较一次矩形矩阵和区域分批的实际请求及元素数，按证据选择。Debug 目前用 FOSSGIS 公共实例，Release 端点为空，发布前明确容量、配额和许可。 [项目配置](../../README.md#environment) · [Valhalla 服务说明](https://valhalla.github.io/valhalla/start/introduction/) · [矩阵协议](https://valhalla.github.io/valhalla/api/matrix/)
- **低频交通与故障。** 记录估时对应的请求时间和来源。上游时间变化后重新验证受影响的转场。优先只查询已选连接，对低频或截止余量小的路段有界采样。首轮实验建议正常一次请求，敏感段最多追加两个时刻。超时、无路线、限流和取消保留各自状态。采样结果用于提示时刻敏感性。 [MapKit 请求及节流](https://developer.apple.com/documentation/mapkit/mkdirections)
- **实现边界。** 本地分簇、局部优化及全局时间推进保持为可测试的 Swift 值逻辑。沿用既有估时注入方式隔离 Valhalla 和可替换的 Transit Cost Provider。转场响应映射为业务时间、模式、来源和状态。View 负责卡片、输入和打开地图。MapKit 证据不足时使用手动时长和地图入口。首版只显示估时和来源，线路明细与轨迹由地图 App 提供。
- **地图跳转。** Apple Maps 统一链接指定 source、destination 和 mode，Google Maps 指定 api=1、origin、destination 和 travelmode。两者的公开参数表均缺少计划出发日期与时刻，因此将这些信息留在转场卡。只在用户点按时打开该段地图。 [Apple Maps URLs](https://developer.apple.com/documentation/mapkit/unified-map-urls) · [Google Maps URLs](https://developers.google.com/maps/documentation/urls/get-started)
- **数据演进。** 全局层保存默认步行偏好、停留时长、交通缓冲与导航 App 偏好。计划覆盖值优先，计划层保存簇成员和顺序、用户约束、手动转场及锁定状态。推荐沿用可移植 Spot 标识，按计划保存可选配置，验证引用删除、独立失败恢复及备份。中间矩阵、候选和求解进度只在会话内使用，供应商数据按各自的存储条件管理。现行纯步行路径用于回归对照，分层路径验收后切换。

## 分簇算法比较

| 方案 | 实验用途 |
|---|---|
| Haversine | 本地候选邻接的低成本筛选。河流与铁路用真实步行成本复查，相邻预分组可以重新合并。 |
| DBSCAN | 密度对照组。链式相邻易形成长簇，所有离群点保留为单点。 [算法文档](https://scikit-learn.org/stable/modules/generated/sklearn.cluster.DBSCAN.html) |
| Complete linkage | 比较最大点对耗时约束。以较慢方向形成对称距离，可能拆散按单向顺走的区域。 [算法定义](https://docs.scipy.org/doc/scipy/reference/generated/scipy.cluster.hierarchy.linkage.html) |
| 有向步行图 | 边保留真实方向、不可达与缺失。阈值连通分量作为串联对照，另测带预算的拆分方案。 |
| 带约束层次聚类 | 从单点簇开始，按成本挑候选合并，合并前检查是否存在可行访问顺序。追加分裂及邻簇复查。贪心可能陷入局部结果。 [约束聚类研究](https://web.cs.ucdavis.edu/~davidson/Publications/hierFinal.pdf) |
| 带约束的相邻贪心 | 只合并固定顺序中相邻的簇，检查合并的有向步行预算，然后按同一个行程目标筛选。作为有限搜索的对照。 |
| 固定顺序精确切分 | 五点只有 16 种连续切法，是同一固定顺序与目标函数下的最优性基准。自由分组、簇序和各簇内的访问顺序扩大了搜索空间，全部比较时需要另外的离线对照。 |

## 候选排序和需要继续验证的问题

先保留满足硬约束的候选，再沿用可选站积分优先。对同价值候选使用可解释的代价。基准将步行分钟、含等候的转场分钟、每次转场折算的分钟以及软偏好超出部分折算的分钟统一尺度。这里每个簇边界都对应一个研究用转场，对簇数再加独立惩罚会重复计算。若后来支持簇间继续步行、合并交通或用户更偏好简单分组，再独立评估簇数和真正乘车次数。固定尺度只用于读数，权重用敏感性实验决定。

实验中保留 12／30 分钟预算和更宽预算作为明确的用户最大值输入，另行比较软目标。附件提到的 25 分钟直径、45–60 分钟走路目标、120 分钟团簇时段及每站 10 分钟均用于对照。120 分钟需区分只计算停留和包括步行等待的两种口径。待验证点包括高密度输入量上限、初筛遗漏可行邻接、目标权重是否对数据集稳定，以及低频转场误差怎样影响排序。远程估时只用于验证少量候选。

## M2 实施后的接口澄清

M2 已实现独立的 WalkingRoutingProvider、ValhallaWalkingProvider、WalkingHTTPClient 与 WalkingClusterPipeline。生产页面继续走既有 WalkingTravelTimeService／RoutePlanningViewModel，切换入口需后续验收。新 provider 复用原 Matrix 请求与 DTO 解码，增加距离领域映射；HTTP 生命周期暂不合并到旧服务以保持现行行为。几何使用 Valhalla 原生 polyline6，成本与几何分阶段获取。

稀疏初筛保留原始站序腿及显式端点连接。每轮先补选定候选的未知边和直径点对，再有界探索其他空间邻接；整个操作共享 M1 候选评估总预算。成本完整的可行 incumbent 可跨轮保留，不保留缺边产生的乐观评分。缺失和临时失败在领域表内不映射成已确认不可达；仅在旧纯评估器内部用禁用边占位，最终必须由领域状态输出 incompleteData，不以搜索失败证明全局无解。

独立簇重算当前固定成员与顺序，复用 RouteEvaluator，返回局部 itinerary。自动分组仍保留全部已选站，主动可选站取舍未并入 M1；这项限制不改变 HR-3 的最终预期。M2 的 walkingValidated 仅表示所选步行段通过当前成本校验，交通状态仍未验证。已知不可达的非路径反向点对不构成路径硬冲突，但会限制直径评分。

真实 API 小样本、矩形请求开销、部署限制和其余 M3 前置条件见 [M2 结果](m2-results.md)。本轮未获得发布服务容量、永久缓存或数据存储的额外授权，所有新路由数据仅在操作内保留。


## M3 实施后的接口澄清

M2 基线已获接受，M3 使用 TransitCostProvider 的精确有向日期查询、MapKit ETA／手填／明确模拟来源，配合纯 GlobalScheduleEvaluator 与搜索外 TransitSchedulePipeline。单次实际查询按上一段抵达及缓冲计算，不使用簇中心或时间桶替代；缺失后下游保持未知。arrive-by 在 provider 接口与独立探查支持，整日时间表仍向前推进并校验截止，不反推完整交通时刻表。

新步行 Request 缺省改为 dense，稀疏及补查仍是显式替代策略；没有依据五点基准制定任意生产点数切换阈值。MapKit 原生适配器默认未验证，真机证据与模拟、编译证据分开；失败和低频额外采样有明确边界。

普通重算保持给定安排，并且只在相同规划／broker 会话中复用相同方向和绝对时刻的 ETA。显式全局候选不得覆盖锁定簇。生成候选仍沿用 M1 显式注入成本，实际 ETA 用于最终时刻校验；尚未声称按真实公交成本找到全局最优分组。消费层必须区分已拒绝候选的 walking 输出与保留安排的 schedule.input，不得混用其几何。

验证与剩余 M4 条件见 [M3 结果](m3-results.md)。本轮不切换生产入口，不保存 SDK 响应，也不引入公交导航或轨迹。
