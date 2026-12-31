# Puar v1.9.4（Build 35）· 定音

| 项目 | 当前状态 |
| --- | --- |
| 定标 | [立项单](00-IDEA-BRIEF-v1.9.4.md) · 单个 T2（中）· A 档（公网 / 开源发布） |
| 基准 | `main` @ `f4ae58f`，当前应用 1.9.3（Build 34） |
| 阶段 | 设计与契约待入队 · 活跃子工作区 `design-mic-pin` · [003 增量变更单与契约](changes/003-mic-pin.md) |
| 已定交互 | 单个指定麦克风 +「自动保持固定」。目标不可用时临时回退到 Mac 内建麦克风，保留离线目标，重连自动切回。 |
| 版本 | 后端开发阶段单点更新 `Resources/Info.plist` 至 1.9.4（35），收口核对主应用、访达扩展和隔离 arm64 候选。 |

## 下一步

由〔CEO〕按串行队列推进。各分支同步最新 `main`，运行 `./scripts/validate.sh` 通过后依次合入。

1. [定音契约](changes/003-mic-pin.md) 入队。后端提交简短计划，经〔CTO〕核技术、〔CEO〕准开工后实现 HAL、状态机、注册、版本与模拟测试。
2. 后端合入后前端对接真实控制器，补齐菜单、工作台、搜索和设置页，提交关联测试与明暗双宽自查。
3. 全新独立工作区在完整代码树上做 T2 增量与关联盲审。要求 `PASS`、零 P0、零新增回归，返修上限一次。收口复核 A 档门禁，交老板隔离候选实测及终审。

## 校验门禁与历史失败（待本次复验）

`./scripts/validate.sh` 与 `./scripts/validate.sh --scan` 均须退出 0，初筛零未核准命中。另跑 `swift test --filter MicPin`，新增模拟 HAL、界面及关联测试须通过。按契约另跑双宽设计快照。

v1.9.3 [阻止休眠盲审](REVIEW_REPORT.md)记录 `./scripts/validate.sh --full` 退出 1，506 项、跳过 37 项、2 个用例共 3 次断言失败。以下为历史对照，`f4ae58f` 与本次实现均待同环境无过滤复验。

- `RecordingLayoutTests/testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows`，`RecordingLayoutTests.swift:64`，浮窗上方按钮所在窗口编号断言。
- `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns`，`Wave4QualityAndIntegrationTests.swift:415,417`，代码空白、缩进及表格文字断言。

更早两轮分别录得 465、488 项，均跳过 37 项，同两用例共 7 次失败事件（第 64 行重复 5 次）。保留原始输出、退出码、跳过原因和失败明细，逐用例、逐位置及原因对照并解释频次差异。禁止按数量放行或以单例重跑抵消全量失败。新增失败、构建失败、关联项跳过未补验均阻断。亮度遮罩失败已闭环，复现按新增处理。

## 开源与候选验收

按[技术契约](API_CONTRACT.md)复核源码 ZIP 白名单、三份 Office 模板、仓外受限词表扫描、README 净室重建、许可、签名与归档一致性。按[定音验收口径](changes/003-mic-pin.md)隔离打包 `Puar-1.9.4-arm64-mic-pin-candidate.dmg`，附 `hdiutil verify`、验签、架构、版本及 SHA-256 结果。保留已安装的 Puar，实机验证蓝牙抢麦、回退、重连及退出清理。
