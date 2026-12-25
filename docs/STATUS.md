# 三模块增强 · 状态

| 项目 | 当前值 |
| --- | --- |
| 定标 | T3 重 · A 档（公网 / 开源发布） |
| 阶段 | 设计前置评审首轮 REVISE → 第 2 轮待复审，业务实现待启动 |
| 基线 | 简报基线 `46b9f91`，本次检出 `main` @ `2a95274` |
| 活跃子工作区 | `codex`〔CTO〕 · `design-three-modules`，本地分支含工作区工具前缀 |
| 集成 | 设计骨架先入 `main`，随后从最新 `main` 建 `feat/three-modules-enhancement` 汇总三模块 PR，终验后单队列回主干 |

- 窗口管理增加独立「窗口全屏」与可选热键。「避开台前调度区域」默认关闭，手选「台前调度位置」左侧 / 右侧（默认左侧），宽度默认 110 pt（80–360）。关闭时位置与宽度置灰并保留值。仅新动作使用这组设置。
- 右键助手增加三种内置 Office 空白文档及独立菜单显隐偏好。
- 截图增加聚焦贴图单张关闭、编辑器分级退出与双入口矩形偏好。

## 设计阶段与三模块合入门禁（暂定）

`./scripts/validate.sh`（定向测试、注释检查、构建）与 `./scripts/validate.sh --scan` 均须退出 0。`./scripts/validate.sh --full` 保留原退出码，要求相较基线零新增失败，三模块新增与关联测试 100% 通过。

**基线既有失败（与三模块解耦、另开任务跟踪）**。首轮评审在 `main` @ `2a95274` 与设计分支复现 `--full` 退出 1，427 项中 37 项跳过，以下 2 用例共 3 处断言失败。整仓全绿由基线修复任务闭环。

- `RecordingLayoutTests/testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows`（第 64 行）
- `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns`（第 415、417 行）

第 2 轮在隔离 Git 工作树复测 `./scripts/validate.sh --scan`。LF 样包与仓内可读链接退出 0，输出「工作树初筛通过」。CRLF 和单独 CR 均退出 1，输出「OOXML 部件含 CR，换行仅允许 LF」。相对、绝对及不可读仓外链接均退出 1，输出「符号链接越出仓库，已拦截，未读取目标内容」。

**Finder 实现合入前必须扩充 `script/package_source.py` 白名单**，纳入 `scripts/`（含校验入口和 OOXML 生成器）、根 `LICENSE`，核对三份模板随 `Resources/Finder/Templates/` 入包。源码 ZIP 须在净室解包、重建模板和应用、复核签名与载荷并验证重新归档一致性。详见[技术契约](API_CONTRACT.md)。

## 待老板确认

- 设计定稿时确认上述全量基线门禁及台前调度位置改为用户手选的语义变更。
- 推送/开 PR 前由老板确认 Git 提交作者邮箱是否符合 A 档对外发布身份。

下一步由〔CEO〕安排全新 `qa-design-three-modules-r2` 复核首轮 P0 与回归。方向确认后排队合入骨架，验收矩阵见[产品需求](PRD.md)。
