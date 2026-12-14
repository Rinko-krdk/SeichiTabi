# SeichiTabi 数据与开源说明

更新日期：2026-12-14。SeichiTabi 是个人使用项目，不计划 App Store 发行或公开生产服务。本页保留许可证、数据来源、隐私和交接所需事项；Phase 5 结束主动开发。

## 开源与项目标识

- 原创代码、文档和现有 App 图标采用 MIT，版权署名为 Vincent Li。外部内容与服务继续适用各自条款。 [许可证](../LICENSE) · [来源说明](../README.md#license-and-data-sources)
- 项目、应用反馈和 Bangumi 请求统一使用 `Rinko-krdk/SeichiTabi` 标识。 [项目标识](../SeichiTabi/Utilities/AppProject.swift)
- 个人 xcuserdata 已从 Git 索引移除；共享 scheme 与 CI 保留。托管 CI 执行仍待确认。 [CI](../.github/workflows/ci.yml)

## 数据与网络边界

- 用户数据保存在新的 SwiftData store：Guide、GuidePlace、SavedPlace、VisitLog；照片存储在 SavedPlace 的 external-storage 属性中。旧 store 保留在磁盘，并复制为 `LegacyStoreBackup/snapshot-<id>/` 快照（含 manifest），不自动迁移。
- Atlas 目录保持外部缓存，不将全量目录写入 SwiftData。SavedPlace 只保存名称、坐标、作品标题、来源和远程图片 URL 等必要快照。
- Atlas 收藏从旧 UserDefaults 一次性导入，之后统一由 `SavedPlace.isFavorite` 管理。
- 备份为本地 JSON 文件（`SeichiTabiLibrary` v1），包含 guides、places、guide order、notes、favorites、photos 和 visits；不包含应用偏好或 Atlas 全量目录。
- 外部请求用于 Anitabi 目录/详情、Bangumi 封面、Apple Maps 链接解析和 MapKit 显示。Check In 仅在前台主动请求 When In Use 定位，位置用于本机 100 米验证，不上传到 SeichiTabi 服务。Debug 的公共截图路径仍为可选开发能力。

## 发布与数据授权

| ID | 当前状态 | 后续 |
|---|---|---|
| OSS-01 | MIT 与来源说明已加入工作区。 | 交接时确认最终提交包含许可证。 |
| OSS-02 | 项目地址、CI、共享 scheme 已处理。 | 个人 GitHub 托管前复核公开历史与附件。 |
| DATA-01 | Atlas 全量目录和截图仍受第三方条款约束；Release 不包含本地目录。 | 保持个人使用；如扩大分发，另行核对授权、署名和缓存范围。 |
| PRIV-01 | 无公开隐私政策；个人使用，不上传个人数据。 | 如公开分发，再准备隐私说明。 |
| MAP-01 | Apple Maps 只解析用户粘贴的链接并显示 MapKit；不使用应用内搜索或逆地理编码。 | 保持现有边界。 |

## 验证

- 2026-12-14：69 个 macOS host 测试、17 个套件通过（1 个本地样本测试跳过）；通用 iOS Debug build-for-testing 通过。
- 覆盖：Atlas 收藏导入幂等性、SavedPlace 去重、多 Guide 引用、Guide/地点/VisitLog 删除语义、到访派生、照片持久化、备份往返与失败回滚。
- 未验证：真机交互、旧 store 的实际备份/新库启动、Atlas live 数据、正式签名或商店流程。

## 后续

Phase 5 完成设备验收和必要文档后结束主动开发。不增加 App Store 发布、公共后端、云同步或全量 Atlas 数据分发。
