# 10 · 开发待办（按顺序做，做完一项提交一次）

规则：
- 从上往下做。做完一项：勾掉、提交（一个功能一个 commit）。
- 体验优先：参考优秀 iOS App 的组件和动效（Apple 原生 App、Things、Duolingo、Headspace、Speak、Elevate），界面上不放解释性文案。
- 每个页面都有：加载中、空状态、出错、浅色 / 深色、动态字体、减弱动态效果。

## A. 基础设施

- [x] A1 iOS 壳子 + TestFlight 流水线
- [x] A2 题库校验脚本（schema 检查 + 来源 + 引用的 rubric id 存在）并加入 CI
- [x] A3 题库打包：YAML → JSON，打进 App（离线可用，后端没好之前 App 就能跑）
- [x] A4 后端骨架：Python 3.12 + FastAPI 模块化单体，Postgres + Alembic，健康检查，CI 构建镜像（2026-12 从 Java 迁移）
- [x] A5 后端 catalog：启动时导入题库

## B. 题库（content/）

- [x] B1 Backend 前 3 个知识点（草稿）
- [x] B2 Backend p0：databases、caching
- [x] B3 Backend p0：messaging、resilience
- [x] B4 Backend p0：distributed、api、concurrency
- [x] B5 Backend p0：networking、security、observability
- [x] B6 Backend p0：system design（语音版）
- [x] B7 AI 工程师方向：_track.yaml + p0 知识点（LLM 基础、RAG、Agent / 工具调用、评测、生产化）（p0 9 个已写，p1 8 个待写）
- [x] B8 行为面试方向：_track.yaml + 话题（冲突、失败、影响力、优先级……），评分维度用 STAR + 信号（p0 8 个已写；所有方向自动混入，模拟面试以自我介绍开场）
- [x] B9 其余方向的 _track.yaml（前端、iOS、数据工程、SRE、产品经理）：先列知识点，内容后补（已列 61 个知识点；没有内容的方向在引导里显示 Soon）

## C. iOS 体验（按用户路径）

- [x] C1 设计系统补全：字体层级、间距、触感反馈、转场、按钮 / 卡片 / 进度组件、骨架屏
- [x] C2 题库接入：从打包的 JSON 读 Track / 知识点 / 题目，替换示例数据
- [x] C3 单题练习：题目 → 免手持作答（端侧识别 + 实时字幕 + 声波）→ 文字确认 → 反馈 → 参考答案
- [x] C4 知识卡片和路线详情：领域 → 知识点 → 卡片 → 练这题
- [x] C5 引导流程：欢迎 → 方向 → JD → 比例 → 日期 → 自评 → 计划（诊断题待办）
- [x] C6 本地存储（SwiftData）：作答记录、掌握度、计划
- [x] C7 掌握度 + 计划引擎（OfferboundCore，确定性、带测试）
- [x] C8 模拟面试间：面试官说话 / 用户作答、免手持轮次、追问、计时、结束（打断待 D 阶段）
- [x] C9 面试报告：总分、强项、短板、逐题回看、每个得分点引用原话、漏掉的点给参考答案原句、再答一次（AI 改写版待 D 阶段）
- [x] C10 进度页：准备度趋势、各领域、连续天数
- [ ] C11 付费墙（StoreKit 2）+ 免费额度
- [x] C12 设置：级别、面试日期、目标、免手持 / 按完成结束、朗读题目、语速、触感、重新设置、删除数据（记忆管理待 D 阶段）
- [ ] C13 小组件 + 每日提醒（提醒已做：按计划写内容、练过当天不打扰；小组件待做，需要 App Group）

## D. AI 服务（server/）

施工顺序和细节以 [12 AI 接入设计](12-ai-integration.md) §10 为准；下面是原始条目。

- [x] D1 ai 包：ChatModel 协议 + new-api 网关客户端（档位、失败切换、流式）、结构化输出校验与重试、prompt 注册表、调用记账（STT / TTS 随实时语音阶段）
- [x] D2 单题评分 Judge：带锚点、证据、3 次采样中位数（SSE）
- [x] D2b Coach：改写版流式 + 三条针对性建议，同一 SSE 流；失败时只丢 Coach 不丢分数
- [x] D2c 账号：匿名设备账号 + App Attest（注册证明、每次 AI 请求断言、防重放）+ 每日免费点评额度（失败退还）
- [ ] D3 实时面试 WebSocket：流式 STT、轮次判断、Speaker 流式 TTS、打断
- [ ] D4 面试官大脑：Planner / Listener / Conductor / Speaker
- [ ] D5 报告与 Coach：分阶段推送
- [ ] D6 个人资料库（P1、P2、P3 已完成，P5 混题已完成；剩 P4 JD→路线重排）：简历 / JD / 项目文档上传 → 档案 → 个性化出题与路线（见 docs/13）
- [ ] D7 评测：校准集、模拟候选人、CI 回归
- [ ] D8 iOS 接入后端（登录、同步、实时面试）— 已完成：设备注册（App Attest）+ 单题 AI 点评流式接入

## E. 上线

- [x] E1 隐私政策、数据删除、AI 数据告知（docs/11-privacy.md、App 内隐私页、PrivacyInfo.xcprivacy、导出回答；AI 数据告知随 D 阶段补）
- [ ] E2 商店素材（截图、预览视频）
- [ ] E3 内测反馈循环
