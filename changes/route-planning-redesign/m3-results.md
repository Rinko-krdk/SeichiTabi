# M3 时刻相关转场实现与评估

状态：awaiting acceptance，供应商无关逻辑与离线验证完成，**M3.0 iPhone 实测仍待开发者执行**。2026-12-04（Asia/Shanghai）。开发者已接受 M2 为当前基线并授权 M3，人类 M1／M2 代码审阅仍待完成。停在 M3 审阅点，没有开始 M4 或切换现有 App 入口。

## 已实现结构与步行决定

普通小计划采用 Dense-first：WalkingClusterPipeline.Request 的缺省策略改为 dense，原 sparse／bounded refinement 可显式选择。依据是 M2 五点配对结果：dense 一次矩阵请求，补查策略需 8–9 次；尚未据此建立生产点数阈值。M1 多候选排序和精确连续切分算法没有重写，仍在现有预算内产生候选。

- `TransitRouting`：有方向与精确绝对日期的 Query，depart／arrive 互不替代。Estimate 保留请求、门到门出发与抵达、总秒数、providerID、来源、可靠性和观察时间。状态区分 provider／user／simulated／identity 的有效成本、unavailable、temporaryFailure 和 missing。未知不转换成零。
- `MapKitTransitProvider`：原生 calculateETA，指定实际坐标和 departureDate／arrivalDate，仅请求 .transit。两个验证标记默认 false，返回 unvalidated；未验证覆盖下的 directionsNotFound 保留 coverageUnverified，不推断日本不支持或实际无班次。节流、网络和超时单列。只用 ETA，没有详细导航或公交轨迹。
- `SimulatedTransitProvider`：显式合成班次，正反方向和 arrive-by 分开查，结果永远带 simulated 来源与可靠性。不会自动充当真实服务失败的替代成本。
- `TransitCostBroker`：按完整 Query 合并在途请求、订阅者独立取消、有界并发、请求间隔、超时及有限重试。MapKit 不暴露 HTTP，因此没有把 MKDirections 伪装成 WalkingHTTPClient 的 URL 请求。复用了 M2 的队列／取消机制和协调方式，保留两个框架适配边界。
- `GlobalScheduleEvaluator`：纯值整日评估，复用 RouteEvaluator.advance 的开窗、停留及关窗语义；实际走边由 WalkingRouting 状态校验。每次只提出当前实际出发时刻所需的下一条 Query。
- `TransitSchedulePipeline`：网络在搜索外执行，查询后重新向前推进；优先填齐实际路线，再对指定敏感腿最多附加两个诊断采样。`TransitScheduleCoordinator` 复用 M2 的 detached Task／generation 机制，旧响应不能返回为新生成结果。
- `HierarchicalJourneyPlanner`：显式首次生成或全局重优化预览入口，连接 M2 的真实步行数据与 M3 全局评估。普通编辑直接评估现有 clusters，不调用全局生成。重优化提案改变锁定簇时保留既有安排并返回 reoptimisationAccepted=false；没有静默应用。

没有商业公交 API、GTFS、Google API Key、SwiftData 字段或新依赖。旧生产页面继续使用既有步行流程。新数据和 SDK 结果仅保留于当前计算／明确复用的同一会话内，不写磁盘或持久缓存。

## 时间推进与全局验证

`行程起点 → 首簇连接 → 到达／等开门／访问／步行 → 簇实际末站 → 缓冲 → 按真实计划出发时刻查询交通 → 下一簇实际首站 → … → 行程终点`

- 起终连接可选 walking 或 transit；空簇行程支持直达。相同坐标移动为零，不产生公交查询或额外缓冲。
- 时间轴以显式绝对 referenceDate 为分钟零点，所有访问窗口和截止使用同一条经过分钟轴；ETA 抵达向上取整到分钟，保持现有分钟语义。timeZoneIdentifier 用于记录行程上下文。UI 墙钟与夏令时转换适配尚未接入，不能把任意当地墙钟分钟直接当经过分钟。
- 缓冲单列，在查询交通前加入；ETA 内部的步行、等待、乘车没有拆成虚构明细。开门等待、停留、纯步行、交通总时间和缓冲分别统计。
- 延误立即改变后续实际 Query 的时间与访问；后续仍能落在同一班次时允许最终抵达不变。已知窗口／步行预算／必访遗漏／截止冲突指明相关地点或簇。
- 缺失、临时失败、覆盖待验证和不可靠结果保留段落状态；在无法给出下一时刻的位置停止传播，finish 为 nil，下游不补零或虚构时间。已知部分访问仍保留，未计算的成员在 input.clusters 中保持原安排。
- 手动时长按真实有向坐标匹配，异地须大于零。同一查询时刻确认的手填成本可用于校验；时刻变化保留计算但标 needsConfirmation，结果 partial。端点或模式变更后未附着的旧手填成本有明确 notes。
- 数据齐备且已通过来源验证的估时为 validated；包含已确认手填值为 validatedWithManualCosts；包含合成交通为 simulated；数据缺失／来源未验证／几何成本待刷新为 partial；已知约束冲突为 conflicts。isComplete 与状态分开，供区分完整但违反截止和数据不足。任何状态都不是全局最优性的证明。

M2 的几何不一致进入 changedGeometry，使相关步行段不能被标为完全校验。这里没有忽略 M2 风险，也没有在网络循环中重新设计步行求解器。

## 请求策略、局部重算与限制

缺省研究保护参数为最大 12 条逻辑 Query、每敏感腿最多 2 个额外采样、偏移 ±1 分钟；均可配置，尚未校准成生产限额。broker 默认并发 1（最多 4）、最小间隔 1 秒、超时 15 秒、额外重试 1 次（最多 2）。这些是客户端保护值，不是 Apple 公布配额。收到节流后该 broker 停止后续请求，显式稍后重试创建新 broker；不会密集自动重试。

实际计划出发时刻的查询优先于采样。两侧样本只报告观察到的抵达差异，不代替该时刻成本、不重建时刻表。MapKit allowsDepartureSampling 默认 false，只有相关线路类别获得设备证据后才能打开。参数开关由适配调用方负责限定验证范围，不能以一条路线成功覆盖所有日本线路。

最多逻辑 Query 数包含诊断；providerAttempts 包含重试后的提供方调用次数，最坏为 Query 上限×(重试数+1)。它不是 Apple 内部 HTTP 请求数。去重调用的物理尝试只计入一个等待者。中途取消且没有返回结果的操作不提供最终调用统计。

普通重算保持成员和顺序。只有显式传入 previous，且行程 session、绝对时间基准、时区、providerID 及 broker 会话一致，才复用完全相同方向和时刻的已知 ETA；临时失败与不可靠响应不复用。上游时刻不变则可复用，下游新时刻重新查询。更换 broker／供应商或行程会话会重新请求，不做跨会话长期缓存。锁定安排改变会保留当前编辑并报告冲突；显式解锁之后不再受该锁限制。

全局候选仍由 M1 的显式注入转场成本生成，再由真实时刻 ETA 校验。没有将网络查询注入递归分支，也未声称按真实公交成本找到最优分簇。实际 ETA 造成冲突时返回冲突，普通重算不会为修复冲突而擅自重排。带锁的全局候选被拒绝时，walking 输出可能属于未采纳的候选；schedule.input 是保留下来的安排，后续消费层不能混用其几何。

M1 尚不主动舍弃可选站；手工给出的安排可明确省略可选站并返回 omittedOptionalIDs，必访遗漏仍是冲突。复杂时刻表感知的可选站选择与联合出入口优化继续延后。

## 低频离线基准

[原始 JSON](m3-offline-benchmark.json)由 [M3Benchmark.swift](M3Benchmark.swift)及 [复跑脚本](run_m3_benchmark.py)生成，共 12 场景，每场景独立运行 5 次。全部是合成班次与固定响应，真实 API 请求为 **0**。时间数字是相对显式基准的分钟，不是日本线路的实际班次。

基准设 A 访问后到 B：合成服务在第 10、70、130 分钟出发，乘车 20 分钟，B 停留 5 分钟。原始 A 停留 9 分钟，默认缓冲为零；增加缓冲、访问或窗口用于配对。到达相同班次的等待只在模拟模型中已知，真实 MapKit 不据此推断。

| 场景 | 结束分钟 | 状态 | 查询／调用 | 中位 ms（5 次） |
|---|---|---|---|---|
| before | 35 | simulated | 1／1 | 0.060 |
| extend_same_service | 35 | simulated | 1／1 | 0.038 |
| miss_departure | 95 | simulated | 1／1 | 0.029 |
| buffer_misses_service | 95 | simulated | 1／1 | 0.030 |
| window_delay | 95 | conflicts | 1／1 | 0.027 |
| overall_deadline | 95 | conflicts | 1／1 | 0.030 |
| last_service | 未知 | conflicts | 1／1 | 0.029 |
| temporary_failure | 未知 | partial | 1／1 | 0.029 |
| manual | 24 | validatedWithManualCosts | 0／0 | 0.015 |
| unvalidated_eta | 24 | partial | 1／1 | 0.041 |
| sensitivity | 35 | simulated | 3／3 | 0.099 |
| budget | 未知 | partial | 1／1 | 0.063 |

其中两个不同停留值均在第 35 分钟结束；错过班次与加入 2 分钟缓冲均推迟至第 95 分钟。窗口／截止冲突明确报告，末班后保留 unavailable 而不编造下一班。敏感采样观察到 3600 秒抵达跨度，但实际方案仍按第 10 分钟出发查询得到的结果推进。

纯整日推进每次 O(n²) 构造评估输入并遍历路线；有 q 次实际补齐请求时约 O(q n²)，未建立时间展开图。M1／M2 的有界复杂度不变。基准用时是本机优化编译、模拟异步任务的量级观察，不含真实服务延迟，不能预测手机端网络体验。

## MapKit 验证状态

**已验证：** 原生适配器与通用 iOS 测试目标编译，独立诊断工具 macOS 编译、七组公共坐标清单、14 个控制地图链接、depart／arrive／walkDepart 的 UTC 转换，以及 iPhoneOS SDK 类型检查。探查页新增 walkDepart／walkArrive、20 秒取消超时、取消按钮、请求标识、SDK 调用数与 JSON Lines 导出。

**未验证：** M3 没有执行真实 MapKit 请求，也未运行 Simulator 或 iPhone。日本公交覆盖、未来日期和指定抵达是否有可重复效果、低频敏感性、末班／次日处理与真实限流恢复，仍需 [iPhone 执行步骤](m3-mapkit-validation.md)。此前 macOS 公交和步行均失败的记录继续保留，不能推断日本 Transit 不支持。

[Apple departureDate](https://developer.apple.com/documentation/mapkit/mkdirections/request/departuredate)、[arrivalDate](https://developer.apple.com/documentation/mapkit/mkdirections/request/arrivaldate)提供请求参数；[expectedDepartureDate](https://developer.apple.com/documentation/mapkit/mkdirections/etaresponse/expecteddeparturedate)会在出发请求中复制所请求的日期，因此不能作为列车发车时刻。原生公共交通使用 [ETA 模式](https://developer.apple.com/documentation/mapkit/mkdirectionstransporttype/transit)，不请求 transit polylines。

真机步骤给出 JR 氷見线、大糸线和北铁官方入口。执行时对照有效运行日、增班巴士、Apple Maps 的相同坐标和门到门出发时间，保留原始 JSON 与人工对照记录；官方时刻表不导入本求解器。

## 验收与审阅

| 要求 | 证据与状态 |
|---|---|
| Dense-first、保留原有 M1／M2 算法与替代策略 | PASS：仅改变新管线默认策略，原 M1、M2 测试保留通过；生产入口未切换。 |
| 有向查询、绝对日期、depart／arrive、模拟与手动来源 | PASS：TransitScheduleTests 的方向、arrive-by 和手动回归；MapKit 参数编译通过，实际能力 NOT VERIFIED。 |
| 低频错车、访问延长、延误、缓冲、窗口、截止、末班 | PASS：固定时刻表测试及 60 次离线基准；不是真实铁路测试。 |
| 缺失／失败／不可靠估时不补零，后续保持未知 | PASS：部分状态、nil finish、明确 walkingState 与交通 State 回归。 |
| 同时刻复用、局部安排、锁定、显式全局重优化 | PASS：固定顺序、下游新时刻、M2→M3、锁定提案拒绝、可选站显式省略测试。 |
| 去重、取消、超时、有限重试、节流与旧结果 | PASS：注入 provider 的确定性测试；真实 SDK 取消与限流恢复 NOT VERIFIED。 |
| 真机覆盖与时刻敏感性、实际行程精度 | NOT VERIFIED：明确由开发者按独立指南执行。 |

最终主机验证：**182 项／27 套通过**；通用 iOS build-for-testing 通过，未启动 Simulator。独立 iPhoneOS SDK 类型检查及 macOS 探查编译通过。Git 差异与文档链接检查通过。开发中修正了旧 macOS 部署目标的 MapKit 构造器、错误码类型，以及独立类型检查命令缺失 parse-as-library 的问题；最后收尾还修正了候选簇数组被推断为 [Any] 的编译错误，显式指定领域类型后重跑主机测试与 iOS 编译通过；最终检查无失败遗留。

静态审阅重点核对：不可靠覆盖不能被当成已知无班次；预算耗尽不填零；ETA 不跨 broker 会话复用；实际查询优先于诊断；未采纳重优化不覆盖锁定簇。开发者人类审阅仍待完成，本记录不代替审阅或真机验收。

## 复跑与代码导读

~~~sh
python3 scripts/test_host.py
python3 changes/route-planning-redesign/run_m3_benchmark.py --output /private/tmp/seichitabi-m3-offline.json
~~~

1. [TransitRouting.swift](../../SeichiTabi/Services/RoutePlanning/TransitRouting.swift)：Query / Timing、Estimate.applies、来源／可靠性／失败与 ManualCost。先确认门到门时间及不补零规则。
2. [MapKitTransitProvider.swift](../../SeichiTabi/Services/RoutePlanning/MapKitTransitProvider.swift)：原生 Request、Job.run、验证标记和错误映射。calculateETA 不提供详细班次。
3. [TransitCostBroker.swift](../../SeichiTabi/Services/RoutePlanning/TransitCostBroker.swift)：estimate、pump、request、cancel／finish，关注精确 Query 键、超时子任务和订阅者取消。
4. [GlobalScheduleEvaluator.swift](../../SeichiTabi/Services/RoutePlanning/GlobalScheduleEvaluator.swift)：validate、move、访问推进和状态汇总。区分已知冲突、未完成、来源未验证和模拟结果。
5. [TransitSchedulePipeline.swift](../../SeichiTabi/Services/RoutePlanning/TransitSchedulePipeline.swift)：按需查询循环、previous 复用条件、预算和采样优先级，及 Coordinator 的 generation 保护。
6. [HierarchicalJourneyPlanner.swift](../../SeichiTabi/Services/RoutePlanning/HierarchicalJourneyPlanner.swift)：M2 接续、显式重优化和锁定提案拒绝；随后读 [TransitScheduleTests.swift](../../SeichiTabiTests/TransitScheduleTests.swift) 的低频、手动与锁定案例。

## M4 前置与剩余限制

- 开发者审阅 M1／M2／M3 核心逻辑。M3.0 按真机指南采集覆盖、时间敏感性与错误证据；没有证据的类别继续部分验证、手填或外部地图。
- 明确 UI 墙钟、旅行日期／时区与本管线经过分钟轴的转换，尤其夏令时；更改行程上下文要建立新会话，不能复用旧 ETA。
- 对外展示清楚 validated 的来源含义、手填待重确认、模拟、部分结果及预算耗尽；供应商未暴露的候车、班次不拆成事实。
- 主动可选站选择、真实交通成本对多候选质量的影响、锁定粒度和最终步行端点预算与评分衔接仍有已记录限制，不应直接替换旧生产生成。
- reoptimisationAccepted=false 的候选步行输出与保留安排不能混用；产品接入前需为最终被采用的安排复查几何与成本。
- M4 才接入转场卡与 Apple／Google Maps 跳转，当前没有导航 UI、详细换乘或公交轨迹。SwiftData 及后续持久化不在本轮。
