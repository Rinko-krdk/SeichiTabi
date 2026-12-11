# SeichiTabi 开源与步行路由发布就绪审计

更新日期为 2026-12-10（上海时间）。本页反映 `1784c60` 之后的当前工作区，包含尚未提交的开源材料和精简改动。源码、构建配置与实际验证记录共同作为依据。空间规划行为见 [SP-1～8](../changes/spatial-pilgrimage-planning/proposal.md#行为与验收标准)，验收状态见[路线图](ROADMAP.md#release-work-and-verification)。

## 已完成的开源准备

- 开发者确认原创代码、文档和现有浅色／深色 App 图标一起采用 MIT，版权署名为 Vincent Li。外部内容与服务继续适用各自条款。 [许可证](../LICENSE) · [来源说明](../README.md#license-and-data-sources)
- README、应用反馈、Bangumi User-Agent 和 Valhalla X-Client-Id 统一使用 `Rinko-krdk/SeichiTabi`。Bangumi 的 User-Agent 使用包版本；两种 Valhalla 请求的 X-Client-Id 为 `github.com/Rinko-krdk/SeichiTabi`，尚未显式设置应用 User-Agent。 [项目标识](../SeichiTabi/Utilities/AppProject.swift) · [Bangumi 请求](../SeichiTabi/Services/AnitabiAPIService.swift) · [矩阵请求](../SeichiTabi/Services/RoutePlanning/ValhallaMatrix.swift) · [轨迹请求](../SeichiTabi/Services/RoutePlanning/ValhallaWalkingProvider.swift)
- 个人 xcuserdata 已从 Git 索引移除，本地副本由忽略规则保留。共享 scheme 包含应用、单元测试和 UI 测试目标。CI 配置为 Xcode 26.6，执行通用 iOS 编译及 macOS 主机测试，托管执行仍待确认。 [忽略规则](../.gitignore) · [共享 scheme](../SeichiTabi.xcodeproj/xcshareddata/xcschemes/SeichiTabi.xcscheme) · [CI](../.github/workflows/ci.yml)
- 无入口的相机／对比图、应用内地图选点和批量 Anitabi 导入实现及专用测试已移除。当前保留 PhotosPicker 普通照片、Apple Maps 链接导入、手动坐标、Anitabi 单点选择、签到与备份。历史实验通过 Git 索引查阅，当前空间基准继续维护。 [历史索引](../changes/archive/route-planning-history.md) · [当前架构](ARCHITECTURE.md)

## 当前路由与数据流

Plan Detail 打开 SpatialRouteView，由 SpatialRouteModel 协调选择、当前安排、推荐预览及会话成本。SpatialRoutePlanner 使用有向步行成本、有界候选顺序和连续切分，保留严格预算、锁簇和稳定输出。保存写入地点 ID、次序、锁、偏好与锚点，供应商响应留在会话内。 [求解器](../SeichiTabi/Services/RoutePlanning/SpatialRoutePlanner.swift) · [协调模型](../SeichiTabi/ViewModels/SpatialRouteModel.swift) · [保存](../SeichiTabi/Services/PlanSaveService.swift)

Debug 默认接 FOSSGIS 的 Valhalla 演示矩阵和 route 端点，Release 两项为空。构建时可分别设置 `SEICHITABI_VALHALLA_MATRIX_URL` 和 `SEICHITABI_VALHALLA_ROUTE_URL`，应用内尚无端点切换设置。缺少服务时仍可手动组织与保存地点、签到和打开外部地图，真实步行估时和轨迹依赖配置的服务。 [项目配置](../SeichiTabi.xcodeproj/project.pbxproj) · [配置注入](../Config/SeichiTabi-Info.plist) · [构建说明](../README.md#environment)

矩阵和轨迹通过 HTTPS GET 的 json 查询参数发送精确坐标。默认 HTTP client 并发为 1、启动间隔 1.1 秒、额外重试 1 次，支持 429 冷却和订阅者取消。限速与缓存按规划会话维护。默认矩阵批次上限为 64 元素，只为采用的簇内腿加载轨迹。跨簇通过 Apple Maps 或 Google Maps 核对交通。 [HTTP client](../SeichiTabi/Services/RoutePlanning/WalkingHTTPClient.swift) · [provider](../SeichiTabi/Services/RoutePlanning/ValhallaWalkingProvider.swift) · [地图跳转](../SeichiTabi/Services/RoutePlanning/RouteMapLink.swift)

## 尚待处理的发布事项

下表描述当前缺口，实施范围与方案需结合选定发行渠道决定。历史工期、流量、供应商价格和自建资源估计已退出本页的当前结论，容量以实际服务约定和受控测量为依据。

| ID | 当前状态与证据 | 后续验收 |
|---|---|---|
| OSS-01 | 代码、文档与现有图标的 MIT 授权已确认，许可证已加入工作区。 | 正式发布前确认交付提交包含许可证及来源说明。 |
| OSS-02 | 项目地址、API 标识、个人 Xcode 状态、共享 scheme 和最小 CI 已处理。项目仍有开发者 Team／Bundle ID，README 已说明自行配置。历史身份记录未改写。 | 在最终发布提交做干净克隆验证，确认托管 CI 结果并复核公开历史与附件范围。 |
| RT-01 | Release 两个路由地址为空，生产服务及公开推荐上限待确认。 | 决定首发路由范围。启用真实步行服务时核对端点、覆盖、容量、日志及退出方式。 |
| RT-02 | 两个适配器已有统一 X-Client-Id，路线结果未补 OSM/provider 署名和纠错入口，路由请求未显式设置应用 User-Agent。 | 对照所选运营方条款补齐标识、署名和联系信息，核对发布通知要求。 |
| DATA-01 | 当前单点导入携带来源，旧库／恢复数据仍可能含缺来源的远程图片 URL。原创图标授权已解决，外部作品与媒体授权仍需核对。 | 核对实际内容、存储、备份和发行用途的权限及署名，对来源不完整的数据明确展示策略。 [候选映射](../SeichiTabi/Models/AnitabiSpotCandidate.swift) · [卡片展示](../SeichiTabi/Components/UnifiedSpotCard.swift) |
| PRIV-01 | 路由查询包含精确点对，运营方日志保留未知。工作区尚无隐私清单及公开隐私政策。 | 核对地点、照片、偏好、备份与外部请求的数据流，按发行渠道准备政策、清单和隐私声明。 [偏好](../SeichiTabi/Utilities/AppPreferences.swift) · [备份](../SeichiTabi/Services/BackupService.swift) |
| RT-03 | 强制刷新仍可能以失败状态覆盖旧成本并清除旧几何，未知与暂时失败常合并显示为 Pending。 | 弱网／429／轨迹失败时提示准确，保留适用的已有结果及草稿，并验证重试和取消。 [刷新](../SeichiTabi/ViewModels/SpatialRouteModel.swift) · [结果 UI](../SeichiTabi/Views/PlanDetail/SpatialRouteView.swift) |
| RT-04 | 10 点约束在推荐入口，手工合并及已保存安排刷新没有同等点数约束，也没有操作级网络预算。 | 大安排仍可编辑保存，为网络刷新设定可解释的请求和等待边界，并验证连续失败停止条件。 |
| MAP-01 | 应用内 MapKit 搜索和逆地理编码已删除。当前仍解析用户粘贴的 Apple Maps 链接，并将确认后的坐标／地址保存及备份。 | 根据当前链接输入、存储和备份用途核对 Apple Maps 条款。 [链接解析](../SeichiTabi/Services/AppleMapsLinkService.swift) · [Spot 保存](../SeichiTabi/Services/SpotSaveService.swift) |
| RT-05 | provider 与 HTTP client 仍按页面会话创建，重开页面会重建冷却与会话成本。 | 有实际需求时再评估同源 client 复用及缓存生命周期。 |
| RT-06 | host 与离线基准覆盖正确性，真实日本步行质量、生产容量和端到端延迟尚无充分证据。 | 使用获准端点做少量典型行程验收，避免在公共服务压测。 |
| RT-07 | 离线路网属于后续研究。当前缺成本的方向不会被当作已知步行连接。 | 有明确离线需求后再研究图包授权、设备资源、更新和区域边界。 |

## 验证证据与边界

| 检查 | 结果与适用范围 |
|---|---|
| 清理后的 macOS 主机测试 | 已通过 85 项、22 套，包含当前导入、照片、签到、保存失败恢复、备份、迁移、删除及路由回归。 [测试命令](../README.md#environment) |
| 清理后的通用 iOS Debug build-for-testing | Xcode 27.0 无签名编译通过，包含应用及两个测试目标。未运行 Simulator。 |
| 当前空间离线基准 | 180 个配置除 median_ms 外与仓库结果逐项一致。构造矩阵验证算法，真实网络容量仍待测。 [基准结果](../changes/spatial-pilgrimage-planning/benchmark-results.md) |
| 开源材料阶段的隔离源码副本 | 当时通过 131 项／25 套主机测试及通用 Debug 编译，副本不含个人 xcuserdata。后续精简删除了退出功能的测试，当前基线为上述 85 项。 |
| 早期 Release 和配置注入 | 清理前曾完成无签名 Release 构建及两个独立 HTTPS 地址的产物检查。当前清理后的 Release 最终包尚未重新验收。 |
| 当前文档更新 | 只修改文档，复核源码、配置、本地链接及锚点，并沿用上述有效运行证据。 |
| 未验证 | 托管 CI 执行、当前 live API／生产服务容量、真机交互与 iOS 升级、正式分发签名、最终包及商店审核。既有 iPhone 规划验收缺设备／系统和逐项记录。 |

早期凭证扫描覆盖当时本地 refs 可达的 43 提交与 512 个不同 blob，未命中当时使用的常见密钥模式。该结果只适用于扫描时的历史和规则。新增材料、最终公开 refs、附件及构建产物仍应在正式发布时核对。当前 Google 探查脚本已删除，历史入口见[索引](../changes/archive/route-planning-history.md)。

## 发布时的轻量检查

### GitHub 源码

- [x] 确认原创代码和图标授权，加入许可证与来源说明。
- [x] 统一项目地址和 API 标识，移除个人 Xcode 状态的跟踪，加入共享 scheme 与最小 CI。
- [x] 验证清理后的主机测试、通用编译及当前空间基准。
- [ ] 核对最终提交、公开历史／附件、干净克隆和托管 CI。
- [ ] 由开发者验收空路由配置下的建计划、加点、保存、签到与备份，以及启用服务后的提示和来源。

### TestFlight 或 App Store

- [ ] 明确服务覆盖、容量、署名、隐私与故障恢复，核对外部媒体和数据的发行用途。
- [ ] 核对最终包的两个路由配置、版本、Bundle ID、签名、支持与隐私入口，以及当时适用的上传要求。
- [ ] 在目标 iPhone／iPad 检查空计划、单点、5／10 点、超推荐规模编辑、锁定重算、断网恢复、地图跳转返回、旧库升级与备份恢复。
- [ ] 清楚说明首次升级清除旧 Spot Note、Camera Reference 和旧签到记录的行为，普通照片和 Visited 状态会保留。

## 外部资料与后续决策

以下官方入口在本次更新中确认可访问。生产服务约定、内容权利和最终审核结果仍需结合实际发行方案确认。

- Valhalla 文档说明演示服务的公平使用、应用发布通知与 X-Client-Id 要求，具体使用同时核对运营方条款。 [公共实例说明](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server) · [FOSSGIS 条款源文件](https://github.com/fossgis/fossgis-webseite/blob/master/content/arbeitsgruppen/osm-server/nutzungsbedingungen.md)
- Anitabi API 文档提供来源与内容使用说明，实际引用的外部作品权限继续逐项核对。 [Anitabi API](https://github.com/anitabi/anitabi.cn-document/blob/main/api.md)
- TestFlight／App Store 的隐私、第三方内容及审核材料按最终包核对。 [Apple 审核指南](https://developer.apple.com/app-store/review/guidelines/)

后续需要决定的是生产步行服务与预算、外部媒体策略，以及正式发行渠道。共享 client、运行时高级端点、自建扩张或离线路网在出现实际需求时再评估。
