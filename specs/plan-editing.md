# Guide 创建与编辑

本文件是 Guide 创建与编辑的当前行为基线。Guide 只保存名称、可选备注、创建时间和有序地点关系；地点、照片和到访记录属于 SavedPlace 与 VisitLog。旧计划字段不再存在于新模型。

## 范围

覆盖从 Collection 创建 Guide、编辑名称和备注。Guide 内地点添加/移除/排序、地点编辑和到访记录另有实现，不在本规范展开。

编辑页的自动保存行为见[编辑自动保存](../changes/editor-autosave.md)。

## 行为要求与验收场景

| 编号 | 当前预期行为与场景 |
|---|---|
| PE-1 名称 | 名称去除首尾空白与换行后必须非空；无效时创建不可用，尝试创建也不得写入。 |
| PE-2 备注 | 备注可选；清空后保存为 `nil`。已有缺失备注显示为空。 |
| PE-3 草稿与取消 | 新建从空名称、空备注开始；编辑从 Guide 当前值初始化独立草稿。修改草稿不修改持久化模型；Cancel 或关闭丢弃未保存输入。 |
| PE-4 明确保存 | 点击 Create Guide 后明确持久化，成功才关闭。创建得到无地点的 Guide；成功后防止同一表单再次保存。 |
| PE-5 编辑保留数据 | 编辑名称或备注后，Guide ID、创建时间、地点关系、位置、照片和 VisitLog 保持原状。保存重开后仍存在。 |
| PE-6 失败恢复与重试 | 保存失败时显示错误、保留输入并保持可重试。创建失败只移除此次新建 Guide；编辑失败只恢复目标字段。不回滚其他待保存编辑。 |
| PE-7 目标不可用 | 给定编辑中的 Guide 已被删除，尝试保存时拒绝更新并反馈不可用原因，不把已删除 Guide 重新创建。 |

## 持久化边界

Guide 与 SavedPlace 通过 GuidePlace 连接；删除 Guide 只 cascade 删除连接，不删除 SavedPlace 或 VisitLog。Guide 名称与备注的字段级保存通过 GuideService 和 EditorAutosave 完成；成功保存也包含共享上下文中的其他待保存修改。失败恢复只针对本次操作。完整关系与删除规则见[架构文档](../docs/ARCHITECTURE.md#persisted-data)。

## 实现与验证证据

| 要求 | 实现/测试入口 | 证据边界 |
|---|---|---|
| PE-1、PE-2、PE-4 | [GuideDraft / GuideService](../SeichiTabi/Services/GuideService.swift)、[共享字段](../SeichiTabi/Components/GuideFormFields.swift) | 名称必填、备注可选、创建空 Guide；按钮行为需 UI 检查。 |
| PE-3、PE-4、PE-6 | [创建表单](../SeichiTabi/Views/Collection/CreateGuideView.swift)、[编辑表单](../SeichiTabi/Views/Guide/EditGuideView.swift) | 草稿、成功后关闭、错误保留输入可静态核对；真实提交、关闭和错误提示需开发者检查。 |
| PE-5 | [Guide 详情](../SeichiTabi/Views/Guide/GuideDetailView.swift)、[Collection](../SeichiTabi/Views/Collection/CollectionView.swift) | Collection 查询全部 Guide；编辑保留地点的关系由服务层保证。 |
| PE-1、PE-2、PE-4、PE-6 | [GuideTests](../SeichiTabiTests/GuideTests.swift)、[BackupTests](../SeichiTabiTests/BackupTests.swift) | 覆盖空名称拒绝、地点顺序、Guide 往返和关系保留；不验证 UI 关闭行为。 |
| PE-7 | [GuideService](../SeichiTabi/Services/GuideService.swift) | 服务拒绝已删除或跨上下文的 Guide；未单独模拟所有删除路径。 |

历史验证见[路线图](../docs/ROADMAP.md#regression-checks)。测试结果不代表所有设备场景。

## 开发者回归清单

- 从 Collection 创建 Guide、填写名称与备注、取消；重新打开确认草稿丢弃。
- 编辑名称、清空备注、保存后重启，确认字段保留。
- 在 Guide 中添加/移除地点、排序，确认地点和照片仍在 Collection。
- 删除 Guide，确认地点、照片和 VisitLog 仍可通过 All Places 访问。
- 检查大字体、深色外观和 iPad 布局。
