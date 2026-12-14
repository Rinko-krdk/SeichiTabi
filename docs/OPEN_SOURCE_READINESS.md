# SeichiTabi 数据与开源说明

SeichiTabi 是个人使用项目，不计划 App Store 发行或公开生产服务。本页保留许可证、数据来源、隐私和交接所需事项。

## 开源与项目标识

- 原创代码、文档和现有 App 图标采用 MIT，版权署名为 Vincent Li。外部内容与服务继续适用各自条款。 [许可证](../LICENSE) · [来源说明](../README.md#license-and-data-sources)
- 应用反馈和网络请求标识沿用 `Rinko-krdk/SeichiTabi` 标识。 [项目标识](../SeichiTabi/Utilities/AppProject.swift)
- 个人 xcuserdata 已从 Git 索引移除；共享 scheme 与 CI 保留。托管 CI 执行仍待确认。 [CI](../.github/workflows/ci.yml)

## 数据与网络边界

- 用户数据保存在新的 SwiftData store：Guide、GuidePlace、SavedPlace、VisitLog；照片存储在 SavedPlace 的 external-storage 属性中。旧 store 保留在磁盘，并复制为 `LegacyStoreBackup/snapshot-<id>/` 快照（含 manifest），不自动迁移。
- Atlas 目录保持外部缓存，不将全量目录写入 SwiftData。SavedPlace 只保存名称、坐标、作品标题、来源和远程图片 URL 等必要快照。
- Atlas 收藏从旧 UserDefaults 一次性导入，之后统一由 `SavedPlace.isFavorite` 管理。
- 备份为本地 JSON 文件（`SeichiTabiLibrary` v1），包含 guides、places、guide order、notes、favorites、photos 和 visits；不包含应用偏好或 Atlas 全量目录。
- 外部请求用于 Anitabi 目录/详情、Bangumi 封面、Apple Maps 链接解析和 MapKit 显示。Check In 仅在前台主动请求 When In Use 定位，位置用于本机 100 米验证，不上传到 SeichiTabi 服务。Debug 的公共截图路径仍为可选开发能力。

## 分发前需确认

- 当前 Release 无法在空缓存中取得 Atlas 目录。分发前需确认目录、截图、封面、缓存与再分发权限，保留来源和署名。参见 [Atlas 数据说明](../changes/map-first-atlas.md#data-and-permissions)。
- 比较照片按用户操作写入系统照片库。备份由用户选择存储位置，文件包含原始照片。Guide 的步行导航可把起终点交给 Apple Maps 或 Google Maps。
- 如考虑公开分发，需核对项目反馈地址、公开隐私说明、第三方服务条款、签名和真机验收。当前进度见[路线图](ROADMAP.md)。
