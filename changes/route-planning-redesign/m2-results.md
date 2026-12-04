# M2 步行路由实现与评估

状态：awaiting acceptance，实施与自动验证完成，停在 M2 审阅点。2026-12-04（Asia/Shanghai）。开发者已授权以 M1 为基线继续 M2，人类 M1 代码审阅仍待完成，不阻塞本轮独立实施。现有 App 生成入口、UI、持久化及 M3 未改动。

## 实现及复用

- 复用 `WalkingTravelTime.Leg`、`SpotCoordinate` 和 `WalkingTravelTimeService.Matrix` 的坐标去重、pedestrian 请求、索引映射与容错单元解码。新增 `costs(from:)` 保留秒与米；旧 `estimates(for:)` 仍由生产页面调用。JSON 键稳定排序以支持请求合并，原 GET 协议、端点配置及分钟进位语义保留。
- 新增 `WalkingRouting` 领域值与可替换 `WalkingRoutingProvider`。有向边状态分别为 known、unknown、unreachable、temporaryFailure，部分响应不填成不可达。DTO 留在 Valhalla 适配器里。每段保留原始秒、米与进位后的分钟。
- `ValhallaWalkingProvider` 获取矩阵和原生 JSON / polyline6 路线。矩阵按相同目标集分批；当合并矩形最多增加 25% 元素时允许合并。该阈值是可解释的初始请求策略，尚未完成跨规模校准。每请求默认上限 64 元素，可配置至 256；GET URI 超 8000 字节返回明确失败。这些是客户端保护值。
- 继续使用 M1 的 `multiOrderSequential`；M1 只增加值类型的 Sendable 声明，无新聚类算法。`RouteEvaluator.advance` 仍负责窗口推进。单簇 `recalculate` 复用 `RouteEvaluator.evaluate`，按指定入簇时间、成员、顺序、出入口和截止重算，并返回 `localItinerary`。它不会重新排列其他簇。
- `WalkingHTTPClient` 为新管线提供有界并发（默认 1、最多 4）、默认 1.1 秒请求间隔、在途 GET 去重、订阅者独立取消、URLSession 超时及有界重试。默认额外重试 1 次，最多 2 次；429 尊重秒数或 HTTP-date 的 Retry-After，超过 5 秒交还失败而不无限等待；同一客户端在服务要求的冷却期内不继续发送后续批次。超时、限流、HTTP 状态和网络失败分别映射。
- `WalkingClusterCoordinator` 在 detached Task 中运行新管线，新生成取消前一代并检查 generation，旧结果不能作为新生成的结果返回。纯求解调用间检查取消；一次同步有界求解内部尚不支持即时中断。

未替换已工作的旧页面协调器。新网络层与旧服务的 URLSession 生命周期暂时并存：旧路径维持既有行为，新层承担分批、重试和几何的独立验证。后续切换入口时再考虑合并网络职责。源码和项目配置中仍未发现 Google Routes SDK、Google API 端点或 Key 依赖，本轮没有新增 Google 依赖。

## 数据流与状态规则

`Request + 显式起终点 → 空间候选边／原始序必要腿 → 分批真实成本 → ClusterPlanner → 有界补查 → 最终步行约束验证 → 只查选定腿几何 → Output`

1. 使用局部平面投影筛选候选。经纬度和地点 ID 先校验；相同 ID 不允许指向不同坐标，相同坐标移动为零。空间距离只用于初筛，绝不冒充真实步行成本。
2. 初始稀疏请求保留原始访问顺序相邻腿，并查询可能成为首末站的实际出入边。初次生成保留 M1 的原始、空间、多起点和时间窗候选顺序。
3. 补查优先选定候选缺失的必要边及直径点对，再按距离探索预分组之外的未知连接。默认最多两轮，每轮 24 腿；参数有显式边界，不会在递归搜索里发请求。临时失败可在有限轮次内再查，已知成本和已知不可达在同次操作中保持不变。
4. `settings.evaluationLimit` 为整个操作的候选评估总预算，各轮共享；`solverEvaluations` 为合计，`run` 中的搜索次数与完成状态描述最近一轮。保留此前成本完整、可行且评分更优的方案，后续轮次不会用缺失成本得出的乐观评分覆盖它。穷尽固定站序也不等于全局最优。未知连接数单列，零未知也不保证预算内已找到最佳顺序。
5. 选定实际行走边的不可达、单腿预算、簇累计预算、停留、窗口和截止均参与最终检查。行程起终步行分别计入首末簇预算；单簇重算含显式出入步行。未实际走的反向不可达边不会误报硬冲突；这类非路径点对仍使直径评分不完整，见 `unknownPairs`，不能宣称完整直径。
6. 缺少验证选定候选所需成本时输出 incompleteData；已知冲突为 constraintConflicts；几何成本变化为 routeCostsChanged；其余为 walkingValidated。`issues` 同时保留具体冲突，部分数据不代表无解。
7. 几何按有向选定腿去重获取。矩阵与 route 的进位分钟有差异，或秒／米偏差超过明确阈值时提示重算，不静默替换已评分成本。几何失败单列在 geometryFailures，保留矩阵校验结果。`pedestrianMetres` 仅汇总选定纯步行连接，不包含模拟转场的接驳距离。
8. 领域数据只在当前操作内保留，不写磁盘、不持久化、不使用 HTTP URLCache。在途同请求只算一次；跨操作无长期结果缓存或过期复用，供应商条款未确认前不增加。

**范围限制：** 所有纳入新管线的站仍保留，包括标记为可选的站；不能通过主动省略可选点恢复可行性。既有 RoutePlanner 支持可选站精确取舍，但其九点全排列搜索没有本管线的累计步行预算和固定安排契约，本轮不盲目并接。已加回归固定此限制，不改变已确认的 HR-3 最终要求。局部重算保持给定顺序；自动簇内顺序仍来自 M1 候选生成。

`transportationVerified` 始终为 false。簇间用实际首末站索引的注入成本，基准明确为模拟。局部步行有效不能作为整日真实交通可行的证明。

## 离线对照

[原始数据](m2-offline-benchmark.json)由 [M2Benchmark.swift](M2Benchmark.swift)及 [复跑脚本](run_m2_benchmark.py)产生。六组公共地点附近坐标分别代表秋叶原密集、金泽分离区域、沼津城郊、富山稀疏、障碍和孤点；每组五站。成本为地理距离加构造绕行／有向差异，障碍与不可达均为模拟，不是这些地点的实测通行结论。运输含模拟等候和乘车，mock HTTP 每次人为延迟 2 ms。没有真实 API 请求。

比较 dense、最近一邻居且保留原始序的 sparse，以及同样初筛加最多两轮、每轮 12 腿的 refined。源目标矩形的额外元素和重试计入元素数；HTTP 数为实际调用模拟 transport 的次数，不是 M1 的投影估算。几何请求单列。network_ms 是 transport 等待时间合计，不含限速和重试退避；端到端包含这些等待。下表由同一次复跑数据生成。

| 场景 | 策略 | 矩阵元素 | 矩阵／几何 HTTP | 端到端 ms | 状态 |
|---|---|---|---|---|---|
| akihabara | dense | 25 | 1／4 | 17.1 | walkingValidated |
| akihabara | sparse | 11 | 5／0 | 13.2 | incompleteData |
| akihabara | refined | 20 | 8／4 | 37.2 | walkingValidated |
| kanazawa | dense | 25 | 1／2 | 9.8 | walkingValidated |
| kanazawa | sparse | 12 | 4／0 | 12.6 | incompleteData |
| kanazawa | refined | 20 | 8／2 | 30.7 | walkingValidated |
| numazu | dense | 25 | 1／2 | 10.1 | walkingValidated |
| numazu | sparse | 12 | 5／2 | 22.0 | walkingValidated |
| numazu | refined | 20 | 8／2 | 32.7 | walkingValidated |
| toyama | dense | 25 | 1／1 | 6.9 | walkingValidated |
| toyama | sparse | 12 | 5／1 | 19.8 | walkingValidated |
| toyama | refined | 20 | 8／1 | 28.1 | walkingValidated |
| barrier | dense | 25 | 1／4 | 16.3 | walkingValidated |
| barrier | sparse | 12 | 5／0 | 15.3 | incompleteData |
| barrier | refined | 20 | 8／4 | 35.5 | walkingValidated |
| isolated | dense | 25 | 1／1 | 6.5 | walkingValidated |
| isolated | sparse | 13 | 5／1 | 15.7 | walkingValidated |
| isolated | refined | 20 | 9／1 | 29.4 | walkingValidated |

dense 与 refined 各 6／6 例达到步行校验，sparse 为 3／6；其余三例为 incompleteData。全部组内优化耗时范围约 0.12–0.48 ms，模拟网络等待合计约 5.8–36.0 ms。详细评分、步行、簇数、未知数和实际候选数见 JSON。

各组 dense 与 refined 在相同可行样本上步行分钟、簇数和目标代价相同。仅 sparse 中已完整校验的样本才可做质量配对；不能把其余 incompleteData 的乐观代价纳入均值。孤点仍可通过模拟转场到达，并不代表有真实公交可达。

小规模下 dense 的一次矩形请求明显更少，稀疏再补查的元素节省并未转化为请求／延迟优势。建议在已验证的少量候选上优先 dense，将 sparse/refinement 保留为显式实验策略；不要根据本次五点样本确定大规模策略或改动现有生产入口。省略边仍可能影响最优解质量，有限补查没有完备性保证。

## 真实 API 能力与部署边界

2026-12-04 在 macOS 执行独立小探查，四组地点各一个 1×2 矩阵和一条选定路线，共 **8 次实际 HTTP 请求**，串行、1.1 秒最小间隔、无重试。四组均成功，见 [原始记录](m2-live-probe.json)。这不是 dense / sparse 真实网络性能对照，也不是整日行程验收。

| 地点 | 第一目标矩阵秒／米 | route 秒／米 | 几何点数 |
|---|---|---|---|
| 秋叶原 | 248／332 | 248.070／332 | 27 |
| 金泽 | 1606／2129 | 1606.321／2129 | 94 |
| 沼津 | 666／904 | 666.553／904 | 42 |
| 富山 | 718／966 | 718.961／966 | 50 |

矩阵请求约 375–1559 ms，route 约 360–474 ms，单次未预热且没有重复采样。仅验证 GET、pedestrian、秒／公里、索引和原生 polyline6 解析在这些小样本可用；未测试服务器极限、429、不可达或大矩阵的真实返回。沙箱初次网络失败，沙箱外重跑成功，不能把首次失败视为供应商不可用。

[矩阵协议](https://valhalla.github.io/valhalla/api/matrix/)与 [route 协议](https://valhalla.github.io/valhalla/api/route/api-reference/)支持成本与几何。最大位置数、距离等由服务配置限制；64 元素客户端上限不是已核实的公共实例配额。本轮不通过压测公共实例探测上限。429、超时和不完整响应的恢复以确定性测试验证，尚未获得生产端点上的实测证据。

[官方演示服务说明](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server)要求公平使用和识别请求；[维护者讨论](https://github.com/valhalla/valhalla/discussions/3373)曾公布每用户每秒一次，不能视作当前 SLA 或授权的大规模吞吐。面向用户发布需与运营方确认使用方式，或选择受控部署。新旧请求均有 X-Client-Id，Release 原矩阵端点依旧为空，新 provider 的 matrixURL / routeURL 也必须显式配置。

自建需准备区域或全球路网切片、更新流程、服务限额、HTTPS 及容量监控；[官方安装文档](https://valhalla.github.io/valhalla/start/installation/)推荐容器途径。本轮未部署、未量化机器资源，也未取得发布服务的缓存许可和容量承诺。没有永久保存路由数据；未来展示仍须遵循 [数据署名要求](https://valhalla.github.io/valhalla/contributing/data/attribution/)，产品接入时落实 OpenStreetMap attribution。

## 验收证据

| 范围 | 结果与限制 |
|---|---|
| 有向成本、秒／米、缺项、不可达、临时失败、部分响应、批次元素上限 | PASS：WalkingRoutingTests 固定 DTO 和注入网络响应；旧 WalkingTravelTimeTests 继续通过。 |
| 在途去重、独立取消、成功请求计数、有界并发、超时映射、有限重试和 429 | PASS：注入 transport 的确定性测试。真实限流恢复 NOT VERIFIED。 |
| 稀疏补查、选定直径缺边、原始序与 M1 搜索、总预算 | PASS：新测试加完整 M1 测试；补查轮数和总候选限额有边界。 |
| 显式端点、入簇时刻、局部成员与顺序、开闭窗、步行预算、重复坐标 | PASS：固定局部 itinerary、有向不可达回归和现有窗口／预算测试。 |
| 可选站主动取舍 | NOT VERIFIED／已知未实现：保留所有输入站，不改变最终规格。 |
| 选定腿几何、成本变化、几何失败独立处理 | PASS：固定 polyline6 和失败／差异测试，四城市小型实测成功。 |
| 旧响应不覆盖新生成、现有生产路径 | PASS：协调器取消回归及旧 ViewModel 测试；未切换 UI 入口。 |
| iOS 设备运行、真实障碍及孤点、全量场景在线对照、发布容量 | NOT VERIFIED：未执行，归开发者后续验证。 |

最终 macOS host：**168 项／26 套通过**。通用 iOS Simulator 目标 build-for-testing 通过（退出码 0），未启动 Simulator。Git diff --check 通过。开发期间修正了测试可见性及 actor 隔离编译错误，最终无失败检查遗留。

## 复跑及代码审阅

~~~sh
python3 scripts/test_host.py
python3 changes/route-planning-redesign/run_m2_benchmark.py --output /private/tmp/seichitabi-m2-offline.json
# 以下命令会发送真实网络请求，仅用于低量人工验证。
python3 changes/route-planning-redesign/run_m2_benchmark.py --live --output /private/tmp/seichitabi-m2-live.json
~~~

建议按以下顺序读核心代码：

1. [WalkingRouting.swift](../../SeichiTabi/Services/RoutePlanning/WalkingRouting.swift)：Cost、四种 State、Metrics 和 provider 输入输出。确认距离口径与未知状态不丢失。
2. [ValhallaWalkingProvider.swift](../../SeichiTabi/Services/RoutePlanning/ValhallaWalkingProvider.swift)：batches、matrix、geometry、decodePolyline6。重点区分实际矩形成本、DTO 映射和几何有效性。
3. [WalkingHTTPClient.swift](../../SeichiTabi/Services/RoutePlanning/WalkingHTTPClient.swift)：data、pump、cancel、complete。理解共享请求的订阅者取消、队列槽位、迟到 worker 与重试计数。
4. [WalkingClusterPipeline.swift](../../SeichiTabi/Services/RoutePlanning/WalkingClusterPipeline.swift)：Request／Output、acquire、makeInput、solve、select、补查循环、incumbent 和最终 validation。评估预算是跨轮共享；几何处理发生在选定方案之后。
5. 同文件 recalculate 和 WalkingClusterCoordinator：固定安排评估、明确入簇时间、detached 运算及 generation 替换边界。
6. [WalkingRoutingTests.swift](../../SeichiTabiTests/WalkingRoutingTests.swift)：阅读缺项／不可达／失败的区别、不可达反向点对、补查、并发取消与几何差异回归。再看原 M1 的 partition 和 RouteEvaluator.advance，二者算法职责未扩大。

静态审阅已修正把非路径反向不可达点对当硬冲突的问题，并增加回归。未发现继续阻碍本轮独立研究管线交付的明确缺陷；尚待开发者审阅。没有提交、推送或迁移用户数据。

## M3 前置与已知债务

- 开发者先审阅 M1／M2 核心逻辑和输入输出；本轮停在 M2 审阅点。
- 确定新管线保留全部已选站的限制如何与最终可选点价值语义衔接；未解决前不替换现有生产生成。
- 明确最终步行出入边预算与 M1 候选评分的衔接。目前选定方案后完整校验，可能因端点预算而拒绝方案，不能证明不存在其他可行候选。
- 明确簇入口／出口与人工固定顺序在交通接续时的契约；处理局部重算引起的下游失效。
- 选定发布端点并确认限额、数据更新、署名、缓存和故障恢复。更大规模上再校准 dense / sparse、矩形合并阈值和补查参数。
- MapKit 的设备覆盖、低频时刻敏感性保持独立验证；M2 没有接入 Transit ETA，也没有真实公交优化。
- 几何不一致要提示刷新成本／重算，不能将过期矩阵的可行状态直接用于导航；目前只返回状态，由后续消费层处理。
- 手工检查：开发者可在 iPhone 上运行相同小探查，确认网络返回、坐标对齐及取消；另选熟悉的跨河／铁路和乡村路线核对通行。iOS 单元测试命令仍见 README。因本轮无 UI 接入，没有新增交互验收流程。
