# 三模块增强 Round 1 独立增量盲审与第 2 轮收敛复审报告

## 评审元信息

| 项目 | 结果 |
| --- | --- |
| 评审类型 | T3 重 · A 档实测返修 Round 1 独立增量盲审 |
| 对比基线 | `feat/three-modules-enhancement` @ `ace68c6` |
| 送审头 | `feat/three-modules-enhancement` @ `1e5ccd7` |
| 实际评审分支 | `zulinliu/qa-rework-r1` @ `1e5ccd7` |
| 评审人 | 测试经理 |
| 评审日期 | 2026-12-25 |
| 第 2 轮复核头 | `feat/three-modules-enhancement` @ `b151661` |
| 第 2 轮日期 | 2026-12-26 |
| 最新裁决 | **PASS**（第 2 轮收敛复审，`P0-1` 已闭环） |
| Round 1 裁决 | **REVISE** |

本报告基于完整检出代码树、Round 1 契约、指定差异和实际命令输出独立核验，不引用开发者自评或聊天记录。报告不记录密钥、工作邮箱、私有模型配置、内网标识或本地绝对路径。

## Round 2 收敛复审

**PASS。** 第 2 轮按收敛规则仅复核 `P0-1` 闭环与 `e8227c6..b151661` 增量回归。返修将遮罩测试帧横坐标从 `-100000` 调整为 `-100200`，差异只落在指定测试文件且未触碰任何断言；无过滤全量中 `BrightnessTests` 12/12 通过，原先 `BrightnessTests.swift:324` 失败未复现。剩余失败仅为两处已登记基线，未发现新增失败或新增 `P0`。

### 边界与机器校验

| 核验项 | 退出码 | 实测结果 |
| --- | ---: | --- |
| `git diff e8227c6..b151661` | 0 | 仅 `Tests/ShoubianTests/BrightnessTests.swift` 变更，1 行新增、1 行删除；差异空白检查无发现。 |
| `git log --format='%h %ae %ce %s' e8227c6..b151661` | 0 | 仅 1 个返修提交；作者与提交者均为 GitHub 数字编号型匿名 `noreply` 身份。 |
| 断言变化核查 | 通过 | 差异仅调整测试合成帧横坐标，第 324 行的可见性断言与其余断言均未放宽或删除。 |
| `./scripts/validate.sh` | 0 | 工作树初筛通过；123 个 Swift 源文件注释检查通过；构建与定向校验完成，19 项测试全部通过。 |
| `./scripts/validate.sh --scan` | 0 | 完整工作树初筛通过：文本 2601、二进制仅计数 113、OOXML 3、已有指纹文件 27。 |
| `./scripts/validate.sh --full` | 1 | 无过滤 XCTest 执行 465 项、37 项显式跳过、2 个已登记基线用例失败；失败断言事件共 7 处，失败集合与登记基线完全一致。 |

### `P0-1` 闭环表

| 项目 | 第 1 轮结果 | 第 2 轮结果 | 结论 |
| --- | --- | --- | --- |
| 缺陷位置 | `BrightnessTests.swift:324` 的 `shade.isVisible` 在无过滤全量中断言失败 | 同一位置断言保持不变，本轮未复现失败 | **已闭环**。 |
| 返修范围 | 未登记测试之外的临时绕过或业务改动 | 仅把测试软件帧横坐标从 `-100000` 改为 `-100200`，消除与全量前置窗口状态的重叠 | 通过。 |
| 全量验证 | `--full` 新增该用例失败 | 无过滤全量中该用例通过；`BrightnessTests` 套件 12/12 通过、0 失败 | 通过。 |
| 断言强度 | 原断言要求遮罩配置后可见、断开后隐藏 | 断言强度未降低；返修只调整测试帧坐标以避免碰撞 | 通过。 |

### `--full` 对照表

| 项目 | 第 1 轮 @ `1e5ccd7` | 第 2 轮 @ `b151661` | 结论 |
| --- | ---: | ---: | --- |
| XCTest 总用例 | 465 | 465 | 总数不变。 |
| 显式跳过 | 37 | 37 | 全部保持显式环境或外部依赖前提。 |
| 通过用例 | 425 | 426 | `BrightnessTests` 失败闭环后通过数增加 1。 |
| 失败用例 | 3 | 2 | 仅剩已登记的录屏浮窗与阅读视图基线失败。 |
| 失败断言事件 | 8 | 7 | `RecordingLayoutTests.swift:64` 5 处；`Wave4QualityAndIntegrationTests.swift:415`、`:417` 共 2 处。 |
| `BrightnessTests` | 12 项中 1 项全量失败 | 12/12 通过 | `P0-1` 闭环，零新增失败。 |

### 第 2 轮裁决与发现

| 级别 | 结论 |
| --- | --- |
| `P0` | 无。 |
| `P1-1` | `RecordingLayoutTests.swift:64` 与 `Wave4QualityAndIntegrationTests.swift:415`、`:417` 基线失败继续由独立基线修复任务跟踪，不纳入本轮新增回归。 |
| `P1-2` | 推荐键真实按键投递、Finder 扩展实际打开、真实多屏布局与视觉形态仍需授权候选包人工复测。 |

### 待老板 DMG 与真机复测要点

1. 使用本轮候选 DMG 安装后复核推荐键：真实系统快捷键提交与点击均可生效，失败时保留旧键，应用内重复能给出明确提示。
2. 启用 Finder 扩展后验证右键菜单：`openWith` 关闭时一级固定软件仍可打开，未固定软件与选择入口不可达；重启后固定状态与顺序保留。
3. 在真实多屏、不同程序坞方向和缩放下复核录屏浮窗、窗口布局避让、阅读视图排版与深色/浅色、桌面/窄宽视觉；同步核对两处已登记基线是否在实机上消失。

## 裁决与发现

**REVISE。** 三项返修的业务实现、关联测试和 A 档敏感扫描均通过；但两次无过滤 `--full` 都新增了 `BrightnessTests/testSoftwareOnlyDisplayReachesZeroAndClearsShadeOnDisconnect` 失败，违反零新增失败门禁，构成 `P0-1`。

| 级别 | 明细 |
| --- | --- |
| `P0-1` | `--full` 在 2026-12-25 连续两次于 `BrightnessTests.swift:324` 断言 `shade.isVisible` 失败；该用例不在已登记基线失败集合中。同一用例单独过滤复跑通过，说明存在全量顺序/环境下的不稳定问题，但门禁要求的是无过滤全量零新增失败，不能以单例通过豁免。 |
| `P1-1` | 已登记的录屏浮窗与阅读视图基线失败仍在无过滤全量中复现，应继续由独立基线修复任务闭环。 |
| `P1-2` | 推荐键真实按键投递、Finder 扩展实际打开、19 项布局与深色分段控件视觉仍需老板在授权真机候选包复测。 |

## 边界与身份核查

| 核验项 | 退出码 | 实测结论 |
| --- | ---: | --- |
| `git log --format='%h %ae %ce %s' ace68c6..1e5ccd7` | 0 | 3 个提交的作者与提交者均一致，且都是 GitHub 数字编号型匿名 `noreply` 身份；提交消息无敏感命中。 |
| `git diff --stat ace68c6..1e5ccd7` | 0 | 17 个文件，530 行新增、409 行删除。变更仅限 Round 1 契约文档、窗口热键/避让、Finder 菜单/设置及对应测试。 |
| 禁改路径差异检查 | 0 | 截图模块、`README.md`、既有 `script/` 与其他无关模块均无差异。 |
| 当前业务树遗留标识 | 0 | `ShortcutPreflight`、`refreshRecommendedConflicts` 在 `Sources/` 与 `Tests/` 均无残留；`showOpenWithInMenu` 在 `Sources/` 零残留，仅测试样例保留旧 JSON 键。 |

## 机器校验

| 核验项 | 退出码 | 实测结果 |
| --- | ---: | --- |
| `./scripts/validate.sh` | 0 | 工作树初筛：文本 2601、二进制仅计数 113、OOXML 3、已有指纹文件 27；123 个 Swift 文件注释检查通过；构建 24.35 秒与 33.73 秒；定向测试 19 项、0 跳过、0 失败。 |
| `./scripts/validate.sh --scan` | 0 | 初筛计数与默认校验一致，输出「工作树初筛通过」。 |
| `./scripts/validate.sh --full`（第 1 次） | 1 | 执行 465 项：425 通过、37 按显式前提跳过、3 个失败用例共 8 处断言失败。 |
| `./scripts/validate.sh --full`（第 2 次复跑） | 1 | 执行 465 项：425 通过、37 按显式前提跳过，失败用例集合与第 1 次完全相同。 |
| 返修影响测试类定向复跑 | 0 | 55 项中 54 通过、1 项为既有显式跨进程环境跳过、0 失败。 |
| `BrightnessTests` 单例复跑 | 0 | 全量新增失败用例单独过滤运行通过，不能证明全量门禁通过，但可排除该用例在隔离执行下稳定失败。 |
| 差异空白检查与敏感模式扫描 | 0 | `git diff --check` 无发现；指定差异中凭据、令牌、口令、个人路径、邮箱和私有模型名模式均无命中；`--scan` 完整树扫描通过。 |

## `--full` 对照表

| 项目 | 已登记基线 | `1e5ccd7` | 结论 |
| --- | ---: | ---: | --- |
| XCTest 总用例 | 前一轮候选 461 | 465 | Round 1 新增 4 个测试方法，总数差异一致。 |
| 显式跳过 | 37 | 37 | 全部有代码内环境、授权、外部核心、长测或输出目录前提；无静默失败。 |
| 通过用例 | — | 425 | 由 465 减 37 跳过、3 失败得出。 |
| 失败用例 | 2 | 3 | `RecordingLayoutTests` 与 `Wave4QualityAndIntegrationTests` 已登记；`BrightnessTests` 为本轮新增。 |
| 失败断言事件 | 3 | 8 | 新增事件为 `BrightnessTests.swift:324` 的 1 处。 |
| 三模块返修与关联测试 | — | 0 失败 | 6 个受影响测试类 54 通过、1 显式环境跳过。 |

### 失败集合

| 用例 / 位置 | 登记状态 | 两次全量结果 | 裁决 |
| --- | --- | --- | --- |
| `BrightnessTests/testSoftwareOnlyDisplayReachesZeroAndClearsShadeOnDisconnect` @ `BrightnessTests.swift:324` | **未登记，新增失败** | 两次各 1 处 `XCTAssertTrue failed`；单例复跑通过 | `P0-1`，阻断 `--full` 门禁。 |
| `RecordingLayoutTests/testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows` @ `RecordingLayoutTests.swift:64` | 已登记基线 | 两次各 5 处断言失败，两次显示换算值不同 | 既有基线失败，另开任务跟踪。 |
| `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns` @ `Wave4QualityAndIntegrationTests.swift:415`、`:417` | 已登记基线 | 两次均复现代码/空行/缩进与表格文字失败 | 既有基线失败，另开任务跟踪。 |

### 37 项跳过明细

| 前提类别 | 数量 | 明细 |
| --- | ---: | --- |
| 专属 GUI / 跨进程宿主 | 15 | `CaptureApplicationTests/testSystemSaveAndBatchPinConfirmation`；`CaptureRoundTwoTests/testOpeningLanguageManagerKeepsTranslatedDraftAndReturnsOnlyWhenClosed`、`testSelectorToAnnotationPinAndTranslation`；`CaptureWindowSelectionTests/testWindowServerDetectsOwnedOverlappingWindowsOnEveryDisplay`；`CaptureWindowServerTests/testOriginalRegionOnEveryDisplayUsingOnlyOwnedWindows`；`ClipboardAXHostTests/testFocusedSyntheticEditorAXRangeSetsRealPanelOnCaretDisplay`；`PinWindowTests/testEdgeStripClickRestoresOnlyCollapsedPins`；`ShellHostTests/testLiveMenuPassivelyOpensAndReceivesShortEscapeWhenRequested`；`SignedMenuHostTests/testIsolatedNativeSubscriptionConfirmationAndQueueEditing`、`testMenuOpensClipboardAndEscapeReturnsToEditor`、`testMenuOpensLocalDirectProxyAndReleasesIt`、`testSettingsAndMenuRoundTrip`、`testSignedConcurrentNoteAndCompletedHistory`、`testSignedRecordingRecoveryAndEmptyQueue`；`WindowManagementTests/testApplyAcrossProcessesAndRestore`。 |
| 性能 / 录制长测 | 6 | `RecordingHostTests/testRecoveryAfterWriterProcessTerminates`、`testShortWindowAndInterruption`、`testThirtyMinuteWindowAndInterruption`；`ShellPerformanceTests/test1080pOCRAndOverlayFootprintAfter60Seconds`、`testMenuVisibleFirstRefresh30Times`、`testSelectionFromReadySnapshotToFirstInteractiveFrame30Times`。 |
| 外部核心 / 订阅联调 | 15 | `DeepSeekTranslationTests/testConfiguredRelayForTextAndRecognizedImage`；`ProxyCoreIntegrationTests/testOrderedFailoverThroughRealMixedPort`、`testRealTimeControllerFailoverOnLoopback`；`ProxyLaunchTests/testControllerStartsAndStopsIsolatedLocalCore`、`testCoreExitDuringLocalSessionReclaimsPortAndReconnects`、`testImmediateCancelLeavesNoSessionAndReconnectHandlesWake`、`testPreparingToQuitRestoresOnceAndPreservesPreferenceIfUpdaterCannotLaunch`、`testWatcherExitsBeforeCoreStartupLeavesNoPrivateConfig`；`ProxyPreferencesTests/testLiveAccessSwitchKeepsCoreAndCommitsOnlySuccessfulChanges`；`ProxySubscriptionTests/testLiveSubscriptionForwardsHTTPSOnAnIsolatedPort`；`ProxyTunTests/testCancelledTunSwitchRestoresSystemAndAllowsReconnect`、`testChinaCommonPresetPassesInstalledMihomoValidation`、`testDisconnectedProbeMeasuresLatenciesAndAutoSortsWithRealCore`、`testSystemProxyAutomaticallyFallsBackWhenConfiguredPortIsTemporarilyOccupied`、`testTunConfigUsesFakeIPAndPassesInstalledMihomoValidation`。 |
| 设计审计输出 | 1 | `DesignShowcaseSnapshotTests/testExportDesignShowcase`。 |

## 返修 1：`⌃⌥Space` 直接绑定与普通模式重试

| 核验点 | 实测结论 | 结论 |
| --- | --- | --- |
| 预检移除 | 当前 `Sources/` 与 `Tests/` 不存在 `ShortcutPreflight` 或 `refreshRecommendedConflicts`；设置页不再维护系统表冲突状态或橙色预警。 | 通过。 |
| 只读系统表 | `Shortcuts.systemBindings` 仅经 `CopySymbolicHotKeys` 读取；全仓无写入 `com.apple.symbolichotkeys` 的调用。 | 通过。 |
| 直接提交 | 推荐键渲染为独立可点击按钮，录制提交与点击推荐键都进入同一 `commit`；设置页不再要求录制后才提交。 | 通过。 |
| 独占后重试 | `49/6144` 且「窗口全屏」先独占注册；仅在独占返回 `eventHotKeyExistsErr` 时用 `options = 0` 重试一次。 | 通过。 |
| 成功与回滚 | 只有 `noErr` 且引用非空才采纳；否则显示占用错误，不注销旧引用、不改键位或保存数据。应用内重复在注册前拦截，零注册调用。 | 通过。 |
| 测试与实测 | 冲突、普通重试、二次失败、回滚和应用内查重测试通过。临时 Carbon 检查读取系统表无启用精确命中，独占返回 `-9878`，普通返回 `0`，且检查后注销引用。 | 通过。 |

## 返修 2：Finder 单开关、固定软件放行与旧键忽略

| 核验点 | 实测结论 | 结论 |
| --- | --- | --- |
| 旧字段清除 | `FinderPreferences` 无 `showOpenWithInMenu` 属性或编码键；`FinderMenu`、`FinderSettings` 与设置页无该字段；当前 `Sources/` 零残留。 | 通过。 |
| 旧 JSON 忽略 | 解码只读取新键；缺失、`true`、`false`、`null`、字符串和嵌套对象均由未知键处理覆盖。读取不回写，正常保存不写出旧键。 | 通过。 |
| 菜单语义 | `enabled == true && openWith == false` 时，一级菜单仍按原顺序展示全部 `pinned == true` 应用；未固定应用、指定软件子菜单、「其他软件…」和独立选择入口均不出现。 | 通过。 |
| 命令授权 | 已固定 ID 放行；未固定 ID、未知 ID 和 `.chooseApplication` 拒绝；`enabled == false` 全部拒绝。 | 通过。 |
| 设置页 | 只保留一个 `openWith` 开关；旧「已从右键菜单隐藏」分支删除。关闭时提示明确包含「已固定常用软件仍在一级菜单可用」。 | 通过。 |
| 测试 | JSON 往返、固定/未固定矩阵、总开关关闭、常用软件提示、桌面/窄宽与明暗渲染均通过。 | 通过。 |

## 返修 3：台前调度矩阵、深色分段控件与技术小字

| 核验点 | 实测结论 | 结论 |
| --- | --- | --- |
| 动作互斥且完整 | `WindowCommand.allCases` 中 14 项避让 = 4 半屏 + 4 四分屏 + 5 三分屏 + `windowFullScreen`；剩余 5 项 = `maximize`、`center`、`restore`、`nextDisplay`、`previousDisplay`。测试显式核对两个集合。 | 通过。 |
| 执行路径 | `WindowManager.execute` 只在开关开启且命令属于 14 项时计算一次避让区，再传给 `destination`；`windowFullScreen` 约束到避让区，原区动作不受影响。 | 通过。 |
| 拖动一致 | 预览与落点都通过同一 `WindowDrag.tile(avoidedArea:)` 和 `stageManagerArea` 结果；`destination` 只接收已扣除后的区域，不重复扣减。 | 通过。 |
| 图标一致 | 预览图标在已给定的目标 frame 内再次调用 `destination`，结果等于该 frame 自身；不额外传入避让区，因此不扣减图标。 | 通过。 |
| 界面形态 | 设置与工作台共用 `WindowOptions`；分组标题「台前调度避让」，位置使用深色 `HandworkSegmentedPicker`，选项为「自动 / 左侧 / 右侧」；关闭时位置和宽度置灰并保留原值；底部技术小字无残留。 | 通过。 |
| 测试 | 14/5 集合、双侧三种宽度、程序坞方向矩阵、极窄屏、偏好回退、复位、明暗与双宽渲染均通过。 | 通过。 |

## A 档敏感信息终核

`--scan` 对完整检出树退出 0；指定差异的空白检查退出 0。对指定差异另行检查凭据、令牌、口令、个人路径、邮箱和私有模型名模式，无命中。提交身份核查确认全部为 GitHub 数字型匿名 `noreply`，报告不写入具体邮箱。未修改系统快捷键偏好；临时热键检查即时注销应用内引用。

## 实机复测要点

| 待老板确认 | 要点 |
| --- | --- |
| 返修 1 | 在真实系统热键组合与输入源切换开启/关闭状态下，分别验证录制提交与点击推荐键；确认无注册前橙色警告、真实按键触发、失败保留旧键、应用内重复提示与辅助功能兜底。 |
| 返修 2 | 启用 Finder 扩展后在文件夹背景、单文件和多选右键验证：`openWith` 关闭时一级固定软件可打开、未固定与选择入口不可达；总开关关闭全拒；重启后应用、固定状态与顺序保留。 |
| 返修 3 | 在真实多屏、不同程序坞方向和缩放下验证 14 项避让、5 项原区、拖动预览/落点/图标、双入口同步、关闭置灰保值、重启与恢复默认。 |
| 视觉 | 深色/浅色、桌面/窄宽核对分段控件、提示语、无技术小字和焦点可访问性；Finder 常用软件页确认无多余子开关或旧提示条。 |

## 教训建议

1. `--full` 顺序相关的 GUI 用例应隔离窗口状态、显式等待系统窗口消失或改为合成宿主验收；单例通过不能作为全量门禁豁免。
2. 新增或偶发的失败必须立即登记为独立缺陷，禁止用「与送审差异无关」解释为可忽略。
3. 涉及真实 Carbon 注册的验收应保留临时检查结论与注销记录，同时将真实按键投递转成授权真机 GUI 证据。
