# 三模块增强 · 状态

| 项目 | 当前值 |
| --- | --- |
| 定标 | T3 重 · A 档（公网 / 开源发布） |
| 阶段 | 设计前置评审第 2 轮 [PASS](REVIEW_REPORT.md)。老板已拍板，进入开发阶段 |
| 基线 | 简报基线 `46b9f91`，全量测试对照 `main` @ `2a95274` |
| 当前集成分支 | `feat/three-modules-enhancement`，本次契约修订基于 `d4b6d00` |
| 活跃子工作区 | `codex`〔CTO〕 · `design-stage-manager-tristate` |
| 提交身份（P1-2） | 本分支与集成分支已改为对外匿名提交邮箱 |

## 开发范围与拍板结论

- 窗口管理增加独立「窗口全屏」与可选热键。「避开台前调度区域」默认关闭，仅用于新动作。
  - **P0-2 已定稿**。「台前调度位置」提供「自动（按程序坞推断） / 左侧 / 右侧」，默认值为 `auto`。
  - macOS 15+ 未提供台前调度左右侧公开偏好。自动模式每次执行按程序坞方向推断（左→右、右/底/未知→左），用户可手选固定侧。
  - 旧配置位置缺失、null、错型或未知值均回退 `.auto`。关闭时位置和宽度置灰并保留原值，恢复默认回到关闭、`.auto`、110 pt（宽度范围 80–360 pt）。
- 右键助手增加三种内置 Office 空白文档及独立菜单显隐偏好。
- 截图增加聚焦贴图单张关闭、编辑器分级退出与双入口矩形偏好。

## 三模块合入门禁（P0-1 已批准）

`./scripts/validate.sh`（定向测试、注释检查、构建）与 `./scripts/validate.sh --scan` 均须退出 0。`./scripts/validate.sh --full` 无过滤运行，保留原始输出和退出码，按用例与断言逐条比对，要求相较基线零新增失败，三模块新增与关联测试 100% 通过。

**基线既有失败（与三模块解耦、另开任务跟踪）**。首轮评审在 `main` @ `2a95274` 与设计分支复现 `--full` 退出 1，427 项中 37 项跳过，以下 2 用例共 3 处断言失败。整仓全绿由基线修复任务闭环。

- `RecordingLayoutTests/testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows`（第 64 行）
- `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns`（第 415、417 行）

第 2 轮在隔离 Git 工作树复测 `./scripts/validate.sh --scan`。LF 样包与仓内可读链接退出 0，输出「工作树初筛通过」。CRLF 和单独 CR 均退出 1，输出「OOXML 部件含 CR，换行仅允许 LF」。相对、绝对及不可读仓外链接均退出 1，输出「符号链接越出仓库，已拦截，未读取目标内容」。

**Finder 实现合入前必须扩充 `script/package_source.py` 白名单**，纳入 `scripts/`（含校验入口和 OOXML 生成器）、根 `LICENSE`，核对三份模板随 `Resources/Finder/Templates/` 入包。源码 ZIP 须在净室解包、重建模板和应用、复核签名与载荷并验证重新归档一致性。详见[技术契约](API_CONTRACT.md)。

## 下一步

由〔CEO〕安排本次契约修订进入集成队列，按[技术契约](API_CONTRACT.md)协调三模块开发与串行合入。终审按[产品需求](PRD.md)验收，基线既有失败另开任务修复。
