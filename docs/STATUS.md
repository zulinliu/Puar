# 三模块增强 · 状态

| 项目 | 当前值 |
| --- | --- |
| 定标 | T3 重 · A 档（公网 / 开源发布） |
| 阶段 | **实测返修 Round 1 进行中**。首版[逻辑终审](REVIEW_REPORT.md)通过，老板体验候选 DMG 后确认三项返修 |
| 基线 | 候选包 `feat/three-modules-enhancement` @ `ace68c6`，全量测试对照 `main` @ `2a95274` |
| 活跃子工作区 | `codex`〔CTO〕 · `design-rework-r1`，同步[产品需求](PRD.md)与[技术契约](API_CONTRACT.md) |
| 提交身份（P1-2） | 本分支与集成分支已改为对外匿名提交邮箱 |

## 实测返修范围

1. 窗口全屏支持录制或点击 `⌃⌥Space`。取消系统表预警与硬拦截，保留应用内查重，注册失败保留旧绑定。优先 Carbon 独占注册，推荐键独占冲突时重试普通模式，确有占用且重试失败或确认吞键时提供辅助功能兜底。系统快捷键偏好只读。
2. Finder「指定软件打开」仅保留 `openWith`。总开关开启时，关闭此项仍允许点击一级固定软件打开文件。总开关关闭拒绝全部操作。读取旧配置忽略 `showOpenWithInMenu`，下次保存移除旧键。
3. 台前调度避让覆盖 13 个分屏动作与窗口全屏。最大化、居中、还原及双向跨屏使用原始区域。两入口统一为「台前调度避让」与深色分段按钮，删除技术备注。默认关闭、自动、110 pt，宽度 80–360 pt，关闭时位置与宽度置灰保值。

**热键实测**。本轮临时程序读取到 ID 60 开启、ID 61 关闭。`⌃⌥Space` 普通注册和注销均返回 `0`，独占注册返回 `-9878`。ID 61 开启时的注册结果、真实按键投递及输入源变化待补验。

## 三模块合入门禁（P0-1 已批准）

`./scripts/validate.sh`（定向测试、注释检查、构建）与 `./scripts/validate.sh --scan` 均须退出 0。`./scripts/validate.sh --full` 无过滤运行，保留原始输出和退出码，按用例与断言逐条比对，要求相较基线零新增失败，三模块新增与关联测试 100% 通过。

**基线既有失败（与三模块解耦、另开任务跟踪）**。首轮评审在 `main` @ `2a95274` 与设计分支复现 `--full` 退出 1，427 项中 37 项跳过，以下 2 用例共 3 处断言失败。整仓全绿由基线修复任务闭环。

- `RecordingLayoutTests/testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows`（第 64 行）
- `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns`（第 415、417 行）

第 2 轮在隔离 Git 工作树复测 `./scripts/validate.sh --scan`。LF 样包与仓内可读链接退出 0，输出「工作树初筛通过」。CRLF 和单独 CR 均退出 1，输出「OOXML 部件含 CR，换行仅允许 LF」。相对、绝对及不可读仓外链接均退出 1，输出「符号链接越出仓库，已拦截，未读取目标内容」。

发布前按[技术契约](API_CONTRACT.md)复核源码 ZIP 的白名单与三份 Office 模板，完成净室重建、签名、载荷及重新归档一致性验收。

## 下一步

由〔CEO〕协调契约入队、窗口与 Finder 返修及独立复审。候选包实测覆盖推荐键注册与实际触发、固定应用打开、19 项布局和两个设置入口，视觉交老板确认。
