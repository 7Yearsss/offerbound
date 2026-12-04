# 04 · 数据模型

目标：**从第一天起按多职业设计**。程序员只是其中一个 Track，扩展新职业只需要加内容数据，不改代码。

## 1. 内容层级

```
Track（职业方向）          例：software-engineering
 └─ Path（子方向）          例：backend、ai-engineer、behavioral
     └─ SkillNode（技能节点，可以多层，形成技能树）
         └─ KnowledgePoint（知识点）
             ├─ Card（知识卡片：要点、常见追问、易错点）
             └─ Question（题目）
                 ├─ Rubric（评分标准：维度 + 要点 + 权重）
                 └─ FollowUpChain（追问链）
```

`InterviewerProfile`（面试官配置）挂在 Track / Path 上：人设、语气、追问风格、评分维度权重。

## 2. 核心表（简化版）

```sql
track(id, slug, name, locale, status)
path(id, track_id, slug, name, level_range)
skill_node(id, path_id, parent_id, slug, name, sort_order)
knowledge_point(id, skill_node_id, slug, title, importance, version)
card(id, knowledge_point_id, content_md, version)
question(id, knowledge_point_id, type, difficulty, prompt, reference_answer, version)
  -- type: concept | scenario | design | behavioral | code_review
rubric(id, question_id, dimensions_json, key_points_json, version)
follow_up(id, question_id, trigger, prompt, sort_order)
interviewer_profile(id, track_id, path_id, persona_json, style_json, scoring_weights_json)

app_user(id, apple_sub, email, locale, created_at)
user_goal(id, user_id, path_id, target_level, interview_date)

practice_attempt(id, user_id, question_id, mode, transcript, score_json, created_at)
interview_session(id, user_id, path_id, status, started_at, ended_at, cost_json)
interview_turn(id, session_id, seq, role, text, audio_url, question_id, created_at)
interview_report(id, session_id, overall_score, report_json)

mastery(user_id, knowledge_point_id, score, confidence, last_practiced_at, next_review_at)
entitlement(user_id, plan, expires_at, free_interviews_left)
```

要点：
- 内容表都带 `version`。报告引用的是当时的版本，内容更新后历史报告不会被改乱。
- `rubric.dimensions_json` 按职业不同而不同：技术岗看重准确性和深度，产品岗看重结构化思考。所以评分维度放在数据里，不写进代码。

## 3. 内容文件格式（/content）

```yaml
# content/software-engineering/backend/cache/redis-cache-consistency.yaml
knowledge_point:
  slug: redis-cache-consistency
  title: 缓存与数据库一致性
  importance: high
card:
  key_points:
    - Cache-Aside 的读写流程
    - 先更新数据库还是先删缓存：各自的问题
    - 延迟双删、订阅 binlog 异步删除
  common_follow_ups:
    - 删除缓存失败怎么办？
    - 强一致性真的需要吗？业务上怎么取舍？
questions:
  - type: scenario
    difficulty: 3
    prompt: "Your service caches user profiles in Redis. After an update, some users still see stale data. How would you diagnose and fix it?"
    rubric:
      dimensions: { correctness: 0.4, depth: 0.3, tradeoffs: 0.2, communication: 0.1 }
      key_points:
        - 识别出并发下的读写时序问题
        - 给出至少一种可行方案并说明代价
        - 能讨论一致性级别和业务取舍
    follow_ups:
      - "What if the cache delete fails?"
      - "Would you ever choose write-through instead? When?"
```

面向用户的题目、卡片内容用英文（首发欧美）；内部注释可以用中文。

## 4. 掌握度算法（MVP 版）

每个 `(user, knowledge_point)` 维护：

- `score`（0–100）：指数移动平均 `score = α·本次得分 + (1−α)·旧分`，其中 α = 0.4；模拟面试中的得分权重更高（α = 0.6）。
- `confidence`：练习次数越多越高，用来区分“只练过一次碰巧答对”和“稳定掌握”。
- 遗忘衰减：长时间不练习时，显示分数按时间衰减；`next_review_at` 按间隔重复（SRS）计算。

状态划分：

| 状态 | 条件 |
|---|---|
| 未学 | 没有练习记录 |
| 薄弱 | score < 60 |
| 熟悉 | 60 ≤ score < 80 |
| 掌握 | score ≥ 80 且 confidence 达标 |

**下一步推荐** = 重要度高 × 掌握度低 × 到了复习时间 × 离目标面试日期越近权重越高。

## 5. 首发内容范围（草案）

### Backend（语言中立的通用部分，约 60 个知识点）
- 数据库：索引、事务与隔离级别、锁、慢查询优化、分库分表
- 缓存：缓存模式、一致性、击穿 / 穿透 / 雪崩
- 消息队列：可靠投递、幂等、顺序、积压处理
- 分布式：CAP、分布式锁、分布式事务、限流熔断
- API 设计：REST、幂等、分页、版本管理
- 系统设计：短链、Feed 流、秒杀、通知系统、限流器
- 可观测性与线上排障

### AI 应用工程师（约 40 个知识点）
- LLM 基础：token、上下文窗口、采样参数、幻觉
- Prompt 工程与结构化输出
- RAG：切分、Embedding、检索、重排、评测
- Agent：工具调用、规划、记忆、多智能体
- 评测体系：离线评测、线上监控、LLM-as-judge
- 推理服务：延迟、成本、缓存、模型路由、限流
- 安全：Prompt 注入、数据泄露、内容审核

### 行为面试（约 15 个话题）
- STAR 框架、冲突处理、失败经历、主导项目、跨团队协作、为什么离职
