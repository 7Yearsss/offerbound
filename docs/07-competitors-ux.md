# 07 · 竞品体验调研（2026-12）

目的：看清楚竞品**页面怎么排、一次练习怎么走、反馈长什么样、怎么收钱**，为我们的页面规划提供参照。

> 资料来源是 App Store 介绍页、官网和测评文章（见文末）。**没有看到截图，也没有实际安装体验**，很多描述来自厂商自己的宣传，可信度有限。截图级的细节需要实际下载来补（见第 7 节）。

## 1. 竞品分组

### A. iOS 上专做程序员面试的小 App（和我们最直接竞争）

| App | 形态 | 一次练习怎么走 | 反馈 | 进度追踪 | 价格 |
|---|---|---|---|---|---|
| **StackReady** | 不用注册，选岗位（Java 后端、iOS、React、Python、Go、系统设计、行为面试）+ 级别（初级 / 中级 / 高级） | AI 出题 → 语音或文字作答 → 立即评分；可以重答、跳过、看参考答案、点赞或点踩题目 | 分数 + 等级 + 优点 + 改进建议 | 历史记录、分数趋势、连续打卡、最强 / 最弱岗位、13 个成就、可分享的成绩卡片；能根据薄弱项**生成学习笔记和小测验** | 已改成完全免费（之前是每月 4.99 / 每年 29.99 美元） |
| **LoopPass / Voice Interview AI – SWE** | 主打语音、基本不用动手，像真实的电话面试 | 按轮次划分：系统设计、编程、核心技术、低层设计（LLD）、行为面试；每轮一个聚焦的题目 + 实时指导 | 针对系统设计和 LLD 有专门的反馈逻辑 | 不明 | 免费 + 内购 |
| **Interview Genie**（只做 iOS / Swift 方向） | Google / 邮箱登录 → 个性化设置 → 仪表盘首页 | 多种模式：AI 模拟面试、限时练习、不限时练习、**每日间隔复习（SRS）**、找 Bug 代码评审 | 三个维度：清晰度、正确性、深度 | 历史中心（正确率、速度图表）、桌面小组件（每日复习、连续打卡）、Game Center 排行榜 | 一堆一次性购买和点数包（3.99–14.99 美元），定价很乱；AI 评分放在设备端（Apple Foundation Models） |
| **DevPrep** | 按方向分：系统设计、数据结构与算法 | 模拟面试压力，录下回答，设备端 AI 评分 | — | — | 部分方向（如系统设计包）单独收费 |
| **Tech Interview Prep（DSA Prep）** | 闪卡，没有 AI | 左右滑动：会 / 不会 | 无 | 三种状态：已掌握 / 待复习 / 未学 | 免费 |

**观察**：
- 这一类全是个人开发者的小产品，评分人数个位数，**还没有出现强势玩家**。
- 大多停留在“出题 → 作答 → 打分”。**StackReady 和 Interview Genie 已经开始往“学习”方向走**（根据薄弱项生成笔记、间隔复习），说明“只练不学”确实不够用，但它们都没有把“学习路径 → 验收 → 掌握度”串成闭环。
- 题目大多由 AI 实时生成，而不是人工审核过的题库 + 评分标准，题目质量和追问深度没有保证。

### B. iOS 上的通用面试练习 App

| App | 特点 | 反馈形式 | 价格 |
|---|---|---|---|
| **Resignal** | 设备端转写，只把文本发到服务器（隐私卖点） | 文字分析：总结、优点、待改进、关键观察、“录用信号”判断；可以针对分析结果继续追问；**没有分数** | 每周 9.99 / 每月 19.99 / 每季 49.99 美元；免费每月 3 次分析 |
| **LockedIn AI** | 模拟面试 + 面试时实时提示（作弊方向）；多个面试官人设、各自不同声音；能根据岗位预测可能的问题 | 面试后报告 + 每场“好感度分数”，可以看历次趋势 | 很贵：每月 69.99–139.99 美元 |
| **Proba（AI Interview Coach）** | 行为 / 技术 / 案例 / 压力面试；粘贴招聘链接即可生成针对性题目；简历打分 | 实时转写和评分；语气词、语速、停顿、自信度分析；**每场只给一条最重要的改进建议**；“准备度分数” | 基础版 6.99 / 专业版 14.99 美元每月；7 天免费试用 |
| **Loop AI** | 手机号登录；上传简历生成个性化问题 | 分数 + 改进建议 | 每月 4.99 / 每年 49.99 美元 |
| **Huru** | 5 万+ 题库、视频练习 | STAR 结构评分、准确度、自信度、语气词 | 对求职者免费 |
| **Yoodli** | 偏“表达能力”：自定义角色扮演、多人面试官 | 表达分析（语气词、语速、眼神接触、用词）+ AI 改写建议；可以设定及格线，反复练到达标；支持人工教练在视频时间轴上批注 | 每月 8–20 美元（年付）；免费 5 次 |
| **Big Interview** | 课程 + 视频模拟 | 表达分析；测评指出它**不会像对话式 AI 那样追问** | 30 天 39 美元 / 终身 299 美元 |

**观察**：
- 反馈大致分两派：**内容派**（答得对不对、全不全）和**表达派**（语气词、语速、自信度）。程序员面试更看重内容，表达分析可以作为附加项。
- 用户评价里反复出现的好评是**“会根据我的回答追问，而不是念固定题单”**、**“反馈具体，不空泛”**。
- 反复出现的需求是**看到历次进步**（Resignal 的用户在评论里直接提了这个需求）。

### C. Web 端技术备考平台（“先学再练”的参照）

| 平台 | 做法 |
|---|---|
| **Educative** | 选目标岗位、目标公司、**面试日期** → 生成会随进度调整的备考路线；AI 模拟面试覆盖编程 / 系统设计 / 行为面试；面试后的评估会**推荐接下来该补哪些知识点**；免费试用一场 15 分钟的模拟面试 |
| **Hello Interview** | 系统设计的“引导式练习”：**把一道大题拆成几步，每一步按评分标准给反馈**，每步约 5 分钟，整题约 30 分钟；支持白板绘图；另有完整的 AI 模拟面试；每年 99 美元或终身 399 美元 |
| **Aced（原 Exponent / Pramp）** | 课程 + 题库 + 和真人互相模拟面试 + 观看录好的示范面试（附点评）；每年约 134–149 美元 |

**观察**：Educative 的“面试日期 → 路线 → 模拟面试 → 推荐补什么”和我们的闭环最像，但它在 Web 上，偏重阅读课程，**没有手机端的语音练习**。Hello Interview 的“大题拆小步、每步给反馈”很适合搬到手机上做。

### D. 面试实时提示类（不做）

Final Round AI、LockedIn 的 Copilot 功能、Interview Sidekick 等：在真实面试中实时给出答案提示，有作弊争议，价格也高。我们明确不做。

## 2. 共同的页面模式

| 环节 | 常见做法 | 值得注意的 |
|---|---|---|
| 首次打开 | 选岗位 + 选级别；部分要求上传简历或粘贴招聘链接；Educative 会问面试日期 | StackReady **不用注册就能开始**，门槛最低 |
| 首页 | 仪表盘：连续打卡、最近成绩、快速开始按钮 | Interview Genie 把“每日复习”放在首页最显眼的位置，还做了桌面小组件 |
| 单题练习 | 题目 → 语音 / 文字作答 → 分数和建议 → 重答 / 下一题 / 看参考答案 | **重答**和**看参考答案**几乎是标配 |
| 模拟面试 | 选类型 → 连续多题 + 追问 → 结束后出报告 | 面试官人设（不同声音、不同风格）是卖点 |
| 报告 | 总分 + 维度分（清晰度 / 正确性 / 深度最常见）+ 优点 / 改进点 + 文字记录 | Proba“每场只给一条最重要的建议”，避免信息过载 |
| 进度 | 历史列表、分数趋势、最强 / 最弱领域、成就、准备度分数 | 大部分只到“岗位”这个粒度，**没有细到知识点** |
| 变现 | 周订阅 9.99、月订阅 5–20、年订阅 30–80 美元；也有按次数或点数收费 | 周订阅专门抓“马上要面试”的用户 |

## 3. 值得借鉴

1. **低门槛开始**：先让用户完成一道题，再引导注册（参考 StackReady）。
2. **每题都能重答、能看参考答案**：已经是用户预期的标配。
3. **反馈要具体、要排优先级**：给出维度分，但重点突出“最该改的一条”（参考 Proba）。
4. **大题拆小步**：系统设计这类大题按步骤引导，每一步单独给反馈（参考 Hello Interview）。
5. **面试日期驱动计划**：用倒计时和“今天该做什么”带动每天打开（参考 Educative，也对应我们文档里的 `interview_date`）。
6. **每日复习 + 打卡 + 桌面小组件**：提升留存的现成手段（参考 Interview Genie）。
7. **可分享的成绩卡片**：低成本的传播渠道（参考 StackReady）。
8. **隐私卖点**：设备端转写、只上传文本（参考 Resignal）。如果我们的 STT 选择苹果设备端识别，可以顺带作为卖点。

## 4. 竞品的空白（我们的机会）

1. **没有人把“学习路径 → 练习 → 模拟面试验收 → 知识点级掌握度 → 推荐下一步”串起来**。小 App 只练不学；Web 平台有学习路径，但不在手机上、也没有语音。
2. **进度只看到“岗位”粒度**：没有人告诉用户“你 Redis 一致性还是薄弱项”。知识点级别的掌握度是明显的差异点。
3. **题目质量没有保证**：大多是 AI 现场出题，追问浅。人工审核过的题库 + 评分标准 + 追问链，是可以长期积累的内容壁垒。
4. **AI 应用工程师方向几乎没人做**：竞品的岗位列表里基本只有传统的后端、前端、移动端。
5. **“讲清楚取舍”和“评审 AI 写的代码”这类新题型**：只有 Interview Genie 做了找 Bug，规模也很小。

## 5. 风险提示

- 小 App 很容易抄“出题 + 打分”，**真正的壁垒是内容（题库和评分标准）和闭环体验**，不是功能清单。
- StackReady 已经免费，价格压力存在；我们要靠“帮你准备好”的结果感来支撑订阅，而不是靠练习次数。
- 有测评称 Google Interview Warmup 已于 2026 年 4 月下线（未核实）。如果属实，免费的入门级工具少了一个。

## 6. 对页面规划的启发（待讨论，非定稿）

- 首次打开：选方向 → 选级别 → 填面试日期（可以跳过）→ **直接做一道诊断题** → 再引导注册。
- 首页围绕“距离面试还有 N 天 + 今天的计划 + 薄弱知识点”，而不是一堆功能入口。
- 单题练习页：作答 → 追问 → 反馈（维度分 + 最重要的一条建议 + 参考答案）→ 重答 / 下一题。
- 模拟面试：作为“验收”，从首页计划进入；报告**按知识点**展示，并直接链接回对应的知识卡片和练习。
- 掌握度：技能树 + 知识点状态（未学 / 薄弱 / 熟悉 / 掌握），这是竞品都没有的页面。

## 7. App Store 截图拆解

逐张看了 11 个 App 在 App Store 上的宣传截图，共约 55 张：7 个面试类，4 个学习 / 语音类标杆。宣传截图展示的是各家最想炫耀的页面，**首次打开流程和订阅页基本看不到**。

### 7.1 面试类

**StackReady**（程序员方向，紫色系，偏工具感）
- 首页就是开始练习的地方：岗位按钮网格（Java Backend、iOS、React、System Design…）→ 难度三选一（Junior / Mid / Senior）→ 一个大的「Start Session」按钮 → 下面是最近练习的列表（分数用圆形标记）。顶部有一条“剩余 N 次免费”和 Upgrade 入口。
- 单题反馈页从上往下依次是：**字母等级 + 分数（B 78/100）+ 一段总评** → 原题 → Strengths（绿色卡片）→ Improve On（橙色卡片，逐条列出）→ Ideal Answer。
- 进度页：三个数字卡片（练习次数 / 平均分 / 连续天数）→ 最强 / 最需加强（按岗位）→ 分数趋势折线图 → 按岗位的平均分。
- 观察：结构清晰，但粒度只到“岗位”，**看不到具体哪个知识点弱**。

**Interview Genie**（只做 iOS 方向，内容最“学习化”）
- **Study Guide**：按分类排列的知识点目录（Core Swift → Data Type、Closures…）。
- **知识点详情页**：Explanation → Examples（代码块）→ Best Practices → Common Pitfalls → Interview Questions（入口）。**这和我们的知识卡片设计几乎一样**，说明这个结构是成立的。
- AI 练习的反馈：圆环分数（4/5）+ 一句总评 → **维度标签**（Correctness 5/5、Clarity 4/5、Completeness 4/5、Technical 4/5）→ 展开说明 → AI Answer（参考答案）→ Suggestions → 底部大按钮 Next Question。
- 限时练习：顶部倒计时 + 第几题、文本框 + 麦克风按钮、Skip / Submit & Next。
- 练习配置页：难度、题型（选择题 / 开放题）、时长、手动选主题还是随机主题、是否开启 AI 反馈、剩余 AI 点数。
- 每日额度：首页大数字显示“今天还剩 5 题”。
- 观察：功能很全，但页面堆得多、视觉不统一，像一个功能合集。

**Proba / AI Interview Coach**（深色 + 橙色点缀，视觉最“精致”）
- 首页是四张大卡片：Practice Interview / Resume Analysis / Interview Readiness / Career Dashboard，底部 4 个 Tab（Dashboard / Practice / Library / Profile）。
- **准备度**：圆环（78）+ 文字状态 **“Confident”** + 连续天数 / 练习分钟数 / 徽章数 + 分数趋势 + AI 洞察（一段话告诉你接下来重点练什么）。
- 练习页：顶部分段式进度条（Question 3/8）→ 题目卡片（类型标签 + 建议用时 2 分钟）→ **中间一个大麦克风按钮，两侧是声波** → AI Tips（例如“用 STAR 结构”）→ 底部 Finish Answer。
- 结果页：大圆环分数 + 一句话总结 → 分类评分（每项都有进度条和 Great / Good 标签）→ AI 反馈（带图标的要点）。
- 观察：**“准备度”用文字状态（Confident）比单纯一个数字更有感觉**；练习时给出“建议用时”和“答题提示”，降低开口压力。

**Huru**（老牌，最近加了实时 AI 面试）
- **实时面试页**：像视频通话。面试官有名字和角色（Maya · Hiring Manager），中间是她的头像和发光的圆形“说话中”指示，显示“Your turn”，底部是面试官这句话的字幕（会引用你刚才说的内容来追问），再往下是三个按钮：麦克风 / 挂断 / 重来。右上角显示剩余时间。
- 单题评分：圆环总分 84 + 「Strong」标签 + 一行小字 **“Scores are coaching signals, not hiring decisions.”** → 5 个维度，每个都有**一句话解释这个维度看什么**（Relevance：是否回答了问题本身；Structure：情境、行动、结果是否有序…）。
- 反馈页：Coach summary（一句话）→ What worked（打勾列表）→ What to work on（可展开的条目）→ **A stronger structure（给出更好的回答结构，1、2、3 步）**。
- **Skills 页**：Level 8 · Very strong + 滚动分数 + 距离下一级还差几分 + 1–10 级的柱状阶梯（已解锁的有颜色）+ 技能雷达图。
- 观察：反馈的**语气克制、可执行**（“补一个具体数字”“说明你放弃的那个方案”）；等级阶梯比单纯分数更有成长感。

**Oriora Interview**（深色 + 绿色，极简、偏高级感）
- 首页：一句跨练习的总结洞察（“8 个回答里‘我’和‘我们’的混用问题反复出现”）→ 当前进行中的练习卡片（岗位 · 级别 · 模式标签 + 题目原文 + Continue / Review）→ **Best answers**（收藏的最佳回答，可复制，标注“仅存在设备上”）→ 过往练习列表（进行中 / 已完成，进度条）。
- 两种模式：**Prepare**（准备）和 **Simulate**（模拟）。模拟模式下答题页明确写着 **“模拟过程中不给辅导——答完继续，结束后统一复盘”**。
- 答题页：题目大字居中 + Listen（朗读题目）+ 倒计时 2:00 + 文本框（也支持语音输入）+ Skip / Save & next。
- 右下角悬浮一个 Chat 按钮，可以随时和教练对话。
- 观察：**“练习时有辅导、模拟时不打断”正是我们“单题练习 vs 模拟面试验收”的区分**，而且已经有人这样做了，说明用户能理解。

**Resignal**（米白色、衬线字体，杂志感）
- 首页没有练习时是空状态：麦克风图标 + 一句说明 + 一个黑色圆形“+”按钮。
- 录音页：大号计时 00:08 + 红点 Recording + 声波 + 实时转写框 + 暂停 / 停止。
- 结果页分三个 Tab：**Feedback / Transcript / Ask**。Feedback 里是可折叠的卡片：Hiring Signal（Strong Hire）、Summary、Strengths、Areas for Improvement、Key Observations。
- 观察：**“Ask”Tab（针对这次反馈继续追问 AI）**和“录用信号”的说法都值得参考；整体极简，信息靠折叠控制密度。

### 7.2 学习 / 语音类标杆

**Speak**（AI 语音口语练习，语音交互做得最好）
- 练习卡片：顶部 Lesson 进度条 → 中间一张大卡片，顶部是醒目的「**Speak now…**」提示，句子大字显示，已经说对的部分高亮 → 下方是重听和暂停按钮。
- 对话练习：聊天气泡形式，用户说完后，**在用户的气泡下方直接给出更正版本 + 一句解释**（为什么这样说更好），右下角有 Suggestion 按钮。
- 个性化：先让用户随便说一段话，再用卡片展示 **“What I heard”**（我听到的是……），可以“点击重来”。
- 场景练习：卡片网格（Meet a New Friend、At a Taco Truck…）。
- 观察：**“我听到的是…”确认卡**能解决语音识别出错带来的不信任；**反馈直接贴在用户回答下面**，不需要跳到别的页面。

**Duolingo**
- 练习页：左上角 X、顶部一条进度条、右上角能量值；题目在上，选项在中间，**大号的“检查 / 继续”按钮固定在底部**。
- 观察：一屏只做一件事，底部按钮位置永远固定，单手操作方便。

**Brilliant**
- AI 讲解员以小角色形象出现，用对话气泡给提示（“我把图形分好了，再试一次”）。
- 答对时底部弹出绿色横条：「Correct! +15 XP」。
- 观察：**错了不直接给答案，而是给一个提示让你再试一次**，对“学习”环节很合适。

**Mimo**（编程学习）
- 学习路径：一条蜿蜒的节点路线（已完成的打勾），顶部显示当前路径名（Python Developer）和**本单元完成度圆环 75%**；顶部还有爱心 / 金币 / 连续天数。
- 底部 5 个 Tab：Learn / Practice / MAX / Leaderboard / Profile。
- 观察：**路线图式的技能树在手机上非常直观**，比层层列表更有“前进感”。

## 8. 截图带来的设计结论

1. **练习和模拟要分成两种模式**（参考 Oriora 的 Prepare / Simulate）：单题练习时给提示、立即反馈、可以重答；模拟面试时不打断，结束后统一出报告。
2. **答题页的标准布局**：顶部进度（第几题、分段条）→ 题目卡片（类型标签 + 建议用时）→ 中间大号录音按钮 + 声波 → 可折叠的答题提示 → 底部固定的主按钮。
3. **语音识别结果要让用户确认**：答完先展示“我听到的是……”，允许修正或重说（参考 Speak），再提交评分。
4. **反馈页结构**（综合 Huru、Interview Genie、StackReady 三家）：
   总分圆环 + 一句话总结 → 维度分（每个维度附一句“看什么”的解释）→ 做得好的 → 最该改的 1–3 条 → 更好的回答结构 / 参考答案 → 「针对这次反馈继续问 AI」。
5. **准备度要用文字状态表达**：例如“还没准备好 / 接近 / 准备好了”，配合圆环和距离面试的天数（参考 Proba 的 Confident、Huru 的等级阶梯）。
6. **技能树用路线图样式展示**（参考 Mimo），每个节点显示知识点的掌握状态；这是我们区别于所有面试竞品的核心页面。
7. **知识卡片结构已经有人验证过**（参考 Interview Genie）：讲解 → 例子 → 最佳实践 → 常见坑 → 相关面试题。
8. **面试官要有人设**：名字、角色、头像，说话时有动效，追问时引用用户刚才说的内容（参考 Huru 的实时面试页）。
9. **措辞上做降压**：例如“分数只是练习参考，不代表录用结果”（参考 Huru）。
10. **视觉方向参考**：深色 + 单一强调色（Proba、Oriora）显得专业、适合晚上备考；浅色 + 衬线字体（Resignal）显得安静高级。两种都比“紫色渐变 + 一堆卡片”更有辨识度。

## 9. 仍然缺的信息

宣传截图里看不到：**首次打开的引导流程、注册方式、订阅页（价格怎么展示、免费试用怎么设计）、额度用完时的提示**。这些在规划 Onboarding 和付费墙时才需要，到时可以下载 StackReady（免费）、Huru 和 Proba 实际走一遍。

## 来源

- [StackReady – App Store](https://apps.apple.com/us/app/stackready-interview-practice/id6760689462)
- [LoopPass: AI Coding Interview – App Store](https://apps.apple.com/app/id6759455848)
- [Interview Genie – App Store](https://apps.apple.com/app/id6746021462)
- [Loop AI – App Store](https://apps.apple.com/us/app/loop-ai/id6741345907)
- [Tech Interview Prep – App Store](https://apps.apple.com/us/app/tech-interview-prep/id6757340798)
- [Resignal – App Store](https://apps.apple.com/us/app/resignal-mock-interview/id6780698444)
- [LockedIn AI – App Store](https://apps.apple.com/us/app/lockedin-ai-interview-prep/id6776813183)
- [AI Interview Coach: Mock Prep（Proba）– App Store](https://apps.apple.com/us/app/ai-interview-coach-mock-prep/id6759859234)
- [EchoPitch：Best AI Mock Interview Apps 2026](https://echopitch.io/best-ai-mock-interview-app)（厂商自评）
- [CoPilot Interview：Best Mock Interview App for Your Phone](https://copilotinterview.com/blog/best-mock-interview-app-for-phone)（厂商自评）
- [FavTutor：14 Best AI Mock Interview Tools 2026](https://favtutor.com/best-ai-mock-interview-tools-2026/)
- [Educative – AI Mock Interview](https://www.educative.io/mock-interview?aff=BP8Z)
- [Hello Interview – System Design Guided Practice](https://www.hellointerview.com/practice/system-design)
- [Exponent / Aced – Practice](https://tryexponent.com/practice)
- [Yoodli – Interview Preparation](https://yoodli.ai/use-cases/interview-preparation)
- [Google Interview Warmup 使用介绍（MakeUseOf）](https://www.makeuseof.com/how-to-use-googles-interview-warmup/)
- [Final Round AI Reviews – G2](https://www.g2.com/products/final-round-ai/reviews)
- [Huru – App Store](https://apps.apple.com/us/app/huru-ai-mock-interview-prep/id1549599609)
- [Oriora Interview – App Store](https://apps.apple.com/us/app/oriora-interview/id6786962134)
- [Prep AI: Interview Practice – App Store](https://apps.apple.com/us/app/prep-ai-interview-practice/id6742364023)
- [Speak – App Store](https://apps.apple.com/us/app/speak-language-learning/id1286609883)
- [Duolingo – App Store](https://apps.apple.com/us/app/duolingo-learn-languages/id570060128)
- [Brilliant – App Store](https://apps.apple.com/us/app/brilliant-learn-math-coding/id913335252)
- [Mimo – App Store](https://apps.apple.com/us/app/mimo-learn-python-coding-ai/id1133960732)
