# 题库（content/）

题库以文件形式放在仓库里：改动有版本记录，可以用 PR 审核。后端启动时导入数据库，并为每个知识点生成向量（用来把面试中的临时追问匹配到知识点）。

## 目录结构

```
content/
  README.md              本文件：格式说明
  backend/
    _track.yaml          方向定义：技能领域 → 知识点清单（含优先级和编写状态）
    <knowledge-point>.yaml   每个知识点一个文件
  ai-engineer/           （待建）
  behavioral/            行为面试：STAR + 信号评分，自动混入每个技术方向
```

## 知识点文件格式

评分要点挂在**知识点**上，不挂在题目上。所以 AI 临时追问到这个知识点时，也能直接用这套要点打分（见 docs/08 第 7.1 节）。

| 字段 | 说明 |
|---|---|
| `id` | 唯一 ID，和文件名一致，发布后不改 |
| `title` | 显示名称（英文，首发欧美） |
| `domain` | 所属技能领域，对应 `_track.yaml` |
| `level` | 适用级别：`junior` / `mid` / `senior` |
| `importance` | 面试出现频率：1–3，3 最高 |
| `prerequisites` | 前置知识点 ID |
| `card` | 知识卡片：`summary` 一句话、`key_points` 要点、`example` 例子 |
| `rubric` | **评分要点**：`id`、`text`、`weight`（1–3）。`core: true` 表示没提到就不可能高分。`keywords`：回答里说到这些词组之一，就算“提到了”这一点（离线反馈用），同时作为语音识别热词，写用户真会说出口的说法，至少 2 个。校验会用离线评分算法检查：参考答案必须覆盖题目引用的每个要点，几段无关回答（tools/content/scoring.mjs 的 OFF_TOPIC）一个都不能命中，所以别用 test、team、depends 这类泛词；多词短语按“每个词都出现”匹配，常见词组成的短语同样会误中 |
| `common_mistakes` | 常见错误。裁判发现后要在反馈里点出 |
| `follow_ups` | 常见追问。AI 面试官可以参考，不是固定脚本 |
| `questions` | 题目：`id`、`prompt`、`difficulty`（1–3）、`time_sec` 建议作答时长、`rubric` 本题重点考的要点 ID、`reference_answer` 参考答案（口语化，约 1–2 分钟能说完） |
| `sources` | 参考来源，至少 2 个权威来源（官方文档、知名书籍或工程博客） |
| `status` | `draft` → `reviewed` → `published`。只有 `published` 的会被导入 |

## 编写规则

1. 参考答案写成**能说出口的话**，不是文章。目标是用户能模仿的结构。
2. 每条评分要点必须能从回答原文里判断有没有讲到，不能写成「理解深刻」这种模糊说法。
3. 涉及具体数据库或中间件行为时，要写明是哪个产品（PostgreSQL 和 MySQL 的行为经常不同），并以官方文档为准。
4. 每个知识点至少 2 道题：1 道基础题，1 道场景题。
5. 改动 `rubric` 之后，要重新跑评分校准集（docs/08 第 7.1 节）。
