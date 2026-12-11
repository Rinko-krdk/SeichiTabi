# 计划创建与编辑

本文件是已有功能的行为基线，依据现有实现、测试和[路线图中的既有验收记录](https://github.com/Rinko-krdk/SeichiTabi/blob/1784c60/docs/ROADMAP.md#previous-milestone--plan-metadata-editing-and-reliable-saves)整理，不提出新功能，也不追补历史批准。历史验证不代表本轮重新执行或所有设备场景已验证。

## 范围

覆盖手动创建计划及编辑名称、目的地、旅行日期和备注。待开始、进行中和已完成计划都可从详情进入 Edit Plan，详情显示旅行日期。计划状态转换、删除、地点管理、导入与访问记录的编辑不在本规范范围。

编辑页的当前自动保存增量见[编辑自动保存](../changes/editor-autosave.md)。下列显式保存与取消描述保留为该增量之前的基线，尚待该变更验收后同步。

## 行为要求与验收场景

| 编号 | 当前预期行为与场景 |
|---|---|
| PE-1 字段 | 名称和目的地去除首尾空白与换行后必须非空；无效时保存按钮不可用，尝试保存也不得写入。给定名称为纯空白，尝试创建或编辑时不应产生相应数据变化。 |
| PE-2 日期与备注 | 旅行日期允许过去日期；备注不必填写，保存时保留原始空白。清空备注后保存为空文本。已有缺失备注在表单中显示为空；保存失败仍保留原有数据。 |
| PE-3 草稿与取消 | 新建表单以空名称、空目的地、当前日期、空备注开始；编辑表单从计划当前值初始化独立草稿。修改草稿不修改持久化模型；Cancel 或滑动关闭丢弃未保存输入，重新打开从新的初始值开始。 |
| PE-4 明确保存 | 点击有效的 Create Plan / Save 后明确持久化，成功才关闭表单。创建得到待开始、无地点的新计划。成功后防止同一表单再次保存；重新加载后保留保存字段。 |
| PE-5 编辑保留数据 | 对任一计划状态编辑并保存四个字段后，计划 ID、状态标志、封面及已有地点、照片、来源和访问记录保持原状。相关数据保存重开后仍存在。 |
| PE-6 失败恢复与重试 | 保存失败时显示错误、保留输入并保持表单可重试。创建失败只移除此次新建计划；编辑失败只恢复目标原来的四个字段。不回滚其他待保存编辑。失败后立即重试或中间发生保存后再重试，不遗留失败创建产生的重复计划。 |
| PE-7 目标不可用 | 给定编辑中的原有计划已被删除，当尝试保存时，拒绝更新并反馈不可用原因，不把已删除计划重新创建。 |

## 持久化边界

本基线不改变模型或迁移策略。表单输入在明确保存前属于临时草稿；成功保存也会包含共享编辑上下文中的其他待保存修改。失败恢复只针对本次操作，不能承诺其他修改与此次保存隔离。存储兼容字段、上下文校验及技术数据流见[架构文档](../docs/ARCHITECTURE.md#manual-planning)。

## 实现与验证证据

| 要求 | 实现/测试入口 | 证据边界 |
|---|---|---|
| PE-1、PE-2、PE-4 | [PlanDraft / PlanSaveService](../SeichiTabi/Services/PlanSaveService.swift)、[共享字段](../SeichiTabi/Components/PlanFormFields.swift) | 代码包含必填校验、trim、无日期范围限制、原样备注及明确保存；按钮行为仍需 UI 检查。 |
| PE-3、PE-4、PE-6 | [创建表单](../SeichiTabi/Views/Home/CreatePlanView.swift)、[编辑表单](../SeichiTabi/Views/PlanDetail/EditPlanView.swift) | 草稿、成功后关闭、防重复保存及错误保留输入可静态核对；实际 Cancel、滑动、重开和错误提示未由这些单元测试覆盖。 |
| 详情入口、PE-5 | [计划详情](../SeichiTabi/Views/PlanDetail/PlanDetailView.swift) | 日期展示及编辑入口不按状态限制；布局与交互需开发者检查。 |
| PE-1、PE-2、PE-3、PE-4、PE-5 | [PersistenceIntegrityTests](../SeichiTabiTests/PersistenceIntegrityTests.swift)：`planMetadataPersistsWithoutChangingOwnedData`、`invalidPlanDraftsAndUnavailableTargetsCannotBeSaved` | 覆盖独立草稿、字段规范化、三种状态、清空备注、关联数据及磁盘重开；不验证真实表单关闭或所有日期 UI 行为。 |
| PE-6 | 同一测试文件：`planSaveFailureRestoresOnlyTargetAndRetryDoesNotDuplicate` | 注入保存失败，检查原值（含 nil 备注）、无关编辑、立即/稍后重试和计划数量；不验证真实错误提示。 |
| PE-7 | 同一测试文件：`planMetadataSaveRejectsDeletionInAnotherContext`、`invalidPlanDraftsAndUnavailableTargetsCannotBeSaved` | 覆盖跨上下文删除、本上下文删除与上下文不匹配。服务还允许当前上下文中合法的未落盘对象进入更新，此内部校验分支仅有代码核对，不声称已有专项测试。 |

历史构建、自动测试及开发者验收结果统一见[路线图对应里程碑](https://github.com/Rinko-krdk/SeichiTabi/blob/1784c60/docs/ROADMAP.md#previous-milestone--plan-metadata-editing-and-reliable-saves)。其设备/runtime、逐项布局及人工检查结果未记录，不能推定全覆盖。以上入口用于追踪要求与证据，不表示测试已在当前版本重新运行。

## 开发者回归清单与限制

- 创建、取消；编辑三种状态；Cancel/滑动关闭并重开，确认草稿丢弃。
- 清空备注、选择过去日期、保存后重启，确认字段保留；检查日期排序及 History 搜索反映编辑结果。
- 可行时检查可见保存错误、输入保留和重试；编辑期间目标被删除时检查提示。
- 检查大字体、深色外观和 iPad 布局。

以上是保留的回归场景，不代表本轮已执行或撤销既有功能验收。命令与 Simulator 限制以[项目 README](../README.md#environment) 和 [AGENTS](../AGENTS.md) 为准；macOS 测试不证明 iOS runtime、迁移或交互表现。
