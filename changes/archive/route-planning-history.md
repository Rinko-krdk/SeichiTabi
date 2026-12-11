# 已退役的路线规划与实验

旧单日时刻表流程已由空间优先巡礼规划替代。当前行为见[巡礼规划契约](../spatial-pilgrimage-planning/proposal.md)，当前算法对照与规模验证见[空间基准](../spatial-pilgrimage-planning/benchmark-results.md)。

旧实现涵盖访问窗口、出发与截止时刻、班次成本、M1 分簇、M2 步行获取、M3 转场和 M4 分层时间表。空间入口在 `bfe1b5b` 切换，旧运行代码在 `1784c60` 退役。旧时间字段仍用于保存和备份兼容。

历史资料保存在 Git，复跑旧实验时使用对应提交及当时的工具链。历史结果只代表当时模型与样本。

- [旧单日原型与交互约定](https://github.com/Rinko-krdk/SeichiTabi/tree/f578a33/changes)
- [M1–M4 提案、设计、验收记录、脚本及原始结果](https://github.com/Rinko-krdk/SeichiTabi/tree/f578a33/changes/route-planning-redesign)
- [旧相机、导入、地图与持久化里程碑](https://github.com/Rinko-krdk/SeichiTabi/blob/1784c60/docs/ROADMAP.md)

历史 M2 探查使用八次公共服务请求。旧离线基准包含构造矩阵和模拟转场，不能据此证明当前生产容量或真实交通质量。当前空间基准继续在仓库中维护。
