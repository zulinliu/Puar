# Puar v1.9.3（Build 34）进度

| 项目 | 当前状态 |
| --- | --- |
| 定标 | [立项单](00-IDEA-BRIEF-v1.9.3.md) · A 档（公网 / 开源发布）· 两个独立 T2 串行 |
| 基线 | `main` @ `311bb92`（1.9.2 Build 33），集成分支 `feat/v1.9.3-clean-awake` @ `8ce46ca` |
| [T2 #1 清洁模式](changes/001-clean-mode.md) | [独立盲审](REVIEW_REPORT.md) **PASS**（0 P0 / 4 P1），已合入集成分支 `8ce46ca`。四项建议另案跟踪 |
| T2 #2 阻止休眠 | **设计阶段** · 活跃子工作区 `design-keep-awake` · [增量变更单与契约](changes/002-keep-awake.md) |
| 版本 | `be-keep-awake` 单点更新 `Resources/Info.plist` 至 1.9.3（34），收口核对应用、访达扩展及隔离 arm64 DMG |

## 下一步

由〔CEO〕依次安排 #2 契约入队、后端计划核准与实现、前端对接、全新工作区增量盲审和集成。#2 须独立取得 `PASS`、零 P0、零新增回归，并附 `pmset -g assertions` 实证。两项集成后按串行队列同步最新主干并复验，最终交老板实机验收和终审。

## 校验门禁与既有失败

每个 T2 的 `./scripts/validate.sh`（初筛、注释、构建、定向测试）和 `./scripts/validate.sh --scan` 均须退出 0。无过滤运行 `./scripts/validate.sh --full`，保留原始输出、退出码、跳过原因及失败明细。新增与关联测试须通过，逐用例、逐断言核对下列历史失败。新增失败即阻断，单例重跑通过不能抵消全量失败。

首轮在 `main` @ `2a95274` 与当时设计分支复现 `--full` 退出 1，427 项中跳过 37 项，2 个用例共 3 处断言失败。基线修复另案跟踪，整仓全绿由该任务闭环。

- `RecordingLayoutTests/testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows`，`RecordingLayoutTests.swift:64`，浮窗上方按钮所在窗口编号断言。
- `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns`，`Wave4QualityAndIntegrationTests.swift:415`、`:417`，代码空白、缩进及表格文字断言。

历史终审录得 465 项，[#1 盲审](REVIEW_REPORT.md)录得 488 项，两次均跳过 37 项、同两用例共 7 次失败事件（第 64 行重复 5 次）。#1 快速组 19 项、清洁模式 23 项均通过。#2 另附实测输出，按位置和失败原因核对并说明次数差异，禁止按数量直接放行。亮度遮罩失败已闭环，复现按新增处理。

## 开源发布复核

延续上轮隔离工作树扫描结论。LF 样包与仓内可读链接通过，CRLF、单独 CR 和越界链接（相对、绝对或不可读）均被拦截。发布前按[技术契约](API_CONTRACT.md)复核源码 ZIP 白名单和三份 Office 模板，配合仓外受限词表检查解包内容，完成净室重建、签名、载荷和重新归档一致性验收。
