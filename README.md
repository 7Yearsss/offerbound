# Offerbound

> AI 面试陪跑 App：先告诉你该学什么，再陪你练，最后用一场 AI 模拟面试验收你到底准备好了没有。

**状态**：规划阶段（2026-12）｜名称已选定，待完成商标与域名核查

## 一句话定位

市面上的 AI 面试 App 大多只做“练几次 + 给反馈”。Offerbound 做的是 **备考闭环**：

```
选方向 → 学习路径 → 语音练习 → AI 模拟面试（验收）→ 掌握度追踪 → 推荐下一步
```

## 关键决策

| 项 | 决策 |
|---|---|
| 平台 | iOS 先行（SwiftUI） |
| 市场 | 首发欧美（iPhone 渗透高、愿意订阅），东南亚为第二梯队 |
| 首发方向 | 程序员：后端工程师 + AI 应用工程师 |
| 扩展 | 底层按“多职业”设计，后续扩展数据、产品经理等方向 |
| 核心交互 | 语音 + 文本；数字人以后作为附加功能 |
| 模型层 | 优先看价格和延迟，主流模型的能力已经足够 |

## 文档

- [产品规划](docs/01-product.md)：定位、用户、竞品、MVP 范围、变现
- [命名](docs/02-naming.md)：候选名和撞名检查
- [技术架构](docs/03-architecture.md)：iOS、后端、语音链路、模型层、部署
- [数据模型](docs/04-data-model.md)：职业方向、技能树、题目、评分标准、掌握度
- [路线图](docs/05-roadmap.md)：里程碑和待决问题
- [iOS 开发](docs/06-ios.md)：无 Mac 开发方式、CI、TestFlight
- [竞品体验](docs/07-competitors-ux.md)：竞品的交互拆解
- [流程和页面](docs/08-flows-pages.md)：引导流程和各页面
- [AI 架构](docs/09-ai-architecture.md)：AI 环节、评分、评测、成本
- [开发待办](docs/10-backlog.md)：按顺序的功能清单

## 仓库结构（计划）

```
/docs      规划与设计文档
/ios       SwiftUI 客户端（待建）
/server    Python 3.12 + FastAPI 后端（题库 API、AI 评分）
/content   技能树、题库、评分标准（YAML，进版本控制）
```
