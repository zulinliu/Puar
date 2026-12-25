# 三模块增强终审汇总盲审报告

## 评审元信息

| 项目 | 结果 |
| --- | --- |
| 评审类型 | T3 重 · A 档全量终审 + 模块 3 `P0-1` 第 2 轮复审 |
| 对比基线 | `main` @ `2a95274` |
| 送审提交 | `feat/three-modules-enhancement` @ `a5553b5` |
| 实际评审分支 | `zulinliu/qa-three-modules` |
| 评审人 | 测试经理 |
| 评审日期 | 2026-12-25 |
| 裁决 | **PASS**（逻辑终审；实机与发布项待老板验收） |

本报告基于完整检出代码树、冻结契约、指定差异和实际命令输出独立核验。报告不引用开发者自评、实施计划或聊天记录，也不记录密钥、令牌、工作邮箱、内网标识、本地路径或私有运行配置。提交身份仅记录核验结论。

## 终审结论

模块 3 `P0-1` 已闭环，编译宿主源清单补齐后安全 `typecheck` 与二进制构建均退出 0；三模块契约逻辑、跨文件调用点、资源确定性、源码白名单和敏感信息扫描未发现新的阻断缺陷。`--full` 仍按设计退出 1，失败只落在已登记的阅读视图基线用例，相较基线没有新增失败。

本轮候选环境未复现已登记的录屏浮窗基线失败，但按契约要求单独记录，不与既有失败总数互相抵消。该现象未关联本分支差异，不构成阻断；仍列为基线环境复现任务，不应解释为基线用例已修复。

## 本轮机器校验表

| 核验项 | 退出码 | 实测结果 |
| --- | ---: | --- |
| `git log --format='%h %ae %ce %s' 2a95274..a5553b5` | 0 | 16 个提交的作者与提交者一致，均为 GitHub 数字编号型对外匿名 `noreply` 身份；提交消息无敏感命中。 |
| `git diff --stat 2a95274..a5553b5` | 0 | 42 个文件，3103 行新增、80 行删除。变更限于三模块、必要共享入口、测试、契约文档和统一校验；无代理、翻译、录屏、剪贴板、Android/H5 或 `README.md` 变更。 |
| `bash -n script/verify_capture_app.sh` | 0 | 脚本语法通过。 |
| 截图宿主安全 `xcrun swiftc ... -typecheck` | 0 | 使用与脚本完全相同的 source 清单、目标参数和 Swift 版本；未生成二进制、未启动 GUI。 |
| 截图宿主二进制编译 | 0 | 输出到系统临时目录，产物存在且可执行；临时目录使用后清理，未拉起 GUI。 |
| `./scripts/validate.sh` | 0 | 工作树初筛通过：文本 2601、二进制仅计数 113、OOXML 3、已有指纹文件 27；123 个 Swift 文件注释检查通过；两次构建分别 25.41 秒和 31.63 秒；定向测试 19 项、0 跳过、0 失败。 |
| `./scripts/validate.sh --scan` | 0 | 初筛计数与默认校验一致；无新增敏感信息命中。 |
| `./scripts/validate.sh --full` | 1 | 无过滤 `swift test` 执行 461 项：423 通过、37 按显式前提跳过、1 个基线用例含 2 处断言失败；相较基线零新增失败。 |
| 三模块新增与关联测试定向复核 | 0 | 84 项：80 通过、4 按显式环境前提跳过、0 失败；34 个新增测试方法全部通过。 |
| 模板重建复核 | 0 | 生成器连续两次输出三份模板，均与仓库逐字节一致。 |
| 源码 ZIP 复核 | 0 | 临时干净检出中生成 2611 项归档；无重复路径，必备白名单齐全，权限正确，三份模板与仓库逐字节一致。 |
| 完整树敏感扫描 | 0 | `--scan` 覆盖已跟踪与未忽略新文件；无新增密钥、令牌、邮箱、主目录、内网地址或私有模型配置命中。 |
| 报告提交前 `git status --short` | 0 | 无未预期改动。 |

## `--full` 基线对照表

| 项目 | 基线 `2a95274` | 候选 `a5553b5` | 结论 |
| --- | ---: | ---: | --- |
| XCTest 总用例 | 427 | 461 | 候选新增 34 个测试方法，总数差异一致。 |
| 显式跳过 | 37 | 37 | 全部有代码内前提；候选新增测试无跳过。 |
| 失败用例 | 2 | 1 | 候选未出现新增失败。 |
| 失败断言事件 | 7 | 2 | 基线直跑复现了登记的 2 个用例；候选仅复现阅读视图用例。 |
| 录屏浮窗基线失败 | 复现于 `RecordingLayoutTests.swift:64` | 本轮候选环境未复现 | 单独记录为环境复现差异；禁止作为产品修复结论。 |
| 阅读视图基线失败 | `Wave4QualityAndIntegrationTests.swift:415`、`:417` | 相同位置与原因 | 既有基线失败，另开任务修复。 |

候选 `--full` 的唯一失败为 `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns`：第 415 行代码行、空行和缩进断言失败；第 417 行未找到表格文字「一左」。这与登记的基线既有缺陷一致。

### 37 项跳过明细

| 前提类别 | 数量 | 明细 |
| --- | ---: | --- |
| 专属 GUI / 跨进程宿主 | 15 | `CaptureApplicationTests/testSystemSaveAndBatchPinConfirmation`、`CaptureRoundTwoTests/testOpeningLanguageManagerKeepsTranslatedDraftAndReturnsOnlyWhenClosed`、`CaptureRoundTwoTests/testSelectorToAnnotationPinAndTranslation`、`CaptureWindowSelectionTests/testWindowServerDetectsOwnedOverlappingWindowsOnEveryDisplay`、`CaptureWindowServerTests/testOriginalRegionOnEveryDisplayUsingOnlyOwnedWindows`、`ClipboardAXHostTests/testFocusedSyntheticEditorAXRangeSetsRealPanelOnCaretDisplay`、`PinWindowTests/testEdgeStripClickRestoresOnlyCollapsedPins`、`ShellHostTests/testLiveMenuPassivelyOpensAndReceivesShortEscapeWhenRequested`、`SignedMenuHostTests/testIsolatedNativeSubscriptionConfirmationAndQueueEditing`、`SignedMenuHostTests/testMenuOpensClipboardAndEscapeReturnsToEditor`、`SignedMenuHostTests/testMenuOpensLocalDirectProxyAndReleasesIt`、`SignedMenuHostTests/testSettingsAndMenuRoundTrip`、`SignedMenuHostTests/testSignedConcurrentNoteAndCompletedHistory`、`SignedMenuHostTests/testSignedRecordingRecoveryAndEmptyQueue`、`WindowManagementTests/testApplyAcrossProcessesAndRestore`。 |
| 性能 / 录制长测 | 6 | `RecordingHostTests/testRecoveryAfterWriterProcessTerminates`、`RecordingHostTests/testShortWindowAndInterruption`、`RecordingHostTests/testThirtyMinuteWindowAndInterruption`、`ShellPerformanceTests/test1080pOCRAndOverlayFootprintAfter60Seconds`、`ShellPerformanceTests/testMenuVisibleFirstRefresh30Times`、`ShellPerformanceTests/testSelectionFromReadySnapshotToFirstInteractiveFrame30Times`。 |
| 外部核心 / 订阅联调 | 15 | `DeepSeekTranslationTests/testConfiguredRelayForTextAndRecognizedImage`、`ProxyCoreIntegrationTests/testOrderedFailoverThroughRealMixedPort`、`ProxyCoreIntegrationTests/testRealTimeControllerFailoverOnLoopback`、`ProxyLaunchTests/testControllerStartsAndStopsIsolatedLocalCore`、`ProxyLaunchTests/testCoreExitDuringLocalSessionReclaimsPortAndReconnects`、`ProxyLaunchTests/testImmediateCancelLeavesNoSessionAndReconnectHandlesWake`、`ProxyLaunchTests/testPreparingToQuitRestoresOnceAndPreservesPreferenceIfUpdaterCannotLaunch`、`ProxyLaunchTests/testWatcherExitsBeforeCoreStartupLeavesNoPrivateConfig`、`ProxyPreferencesTests/testLiveAccessSwitchKeepsCoreAndCommitsOnlySuccessfulChanges`、`ProxySubscriptionTests/testLiveSubscriptionForwardsHTTPSOnAnIsolatedPort`、`ProxyTunTests/testCancelledTunSwitchRestoresSystemAndAllowsReconnect`、`ProxyTunTests/testChinaCommonPresetPassesInstalledMihomoValidation`、`ProxyTunTests/testDisconnectedProbeMeasuresLatenciesAndAutoSortsWithRealCore`、`ProxyTunTests/testSystemProxyAutomaticallyFallsBackWhenConfiguredPortIsTemporarilyOccupied`、`ProxyTunTests/testTunConfigUsesFakeIPAndPassesInstalledMihomoValidation`。 |
| 设计审计输出 | 1 | `DesignShowcaseSnapshotTests/testExportDesignShowcase`。 |

所有跳过原因均为显式环境、授权、外部核心或输出目录门禁，不属于静默失败；对应实机项已列入终审待办。

## 模块 3 `P0-1` 第 2 轮闭环表

| 核验点 | 实测结论 | 结论 |
| --- | --- | --- |
| 修复边界 | `5ab64d2..a5553b5` 仅修改 `script/verify_capture_app.sh`，为 1 行 source 清单变更。 | 通过。 |
| 清单补齐 | 新增共享 App 组件、Clipboard 组件和 Recording 的两个输入文件；原截图宿主缺失符号的来源均已纳入。 | 通过。 |
| 语法检查 | `bash -n script/verify_capture_app.sh` 退出 0。 | 通过。 |
| 安全 typecheck | 按脚本 source 清单与参数执行，退出 0，未生成产物。 | 通过。 |
| 二进制编译 | 按同一清单编译到系统临时目录，退出 0，产物存在且可执行。 | 通过。 |
| GUI 隔离 | 本轮只做编译门禁，未运行签名、AX、保存面板或批量关闭交互。 | 通过。 |
| 回归检查 | 默认校验、扫描、全量测试、模块 3 测试类和跨模块复核均未发现新增失败。 | 通过。 |

**`P0-1` 状态：已闭环。**

## 三模块历史结果精简汇总

| 模块 | 历史裁决 | 关键结论 |
| --- | --- | --- |
| 窗口管理 | PASS | 19 项动作、偏好读写与回退、程序坞方向矩阵、热键冲突预检、录键失败回滚、启动重试和恢复默认通过；53 项定向测试中 50 通过、3 按环境跳过、0 失败。 |
| 右键助手 | PASS | 七种新建格式、旧配置兼容矩阵、菜单显隐与功能开关隔离、固定状态和顺序保留、OOXML 结构与固定摘要通过；19 项定向测试全部通过。 |
| 截图与贴图 | 初审 REVISE → 本轮闭环 | 偏好键严格 Bool、双入口同源、默认矩形激活、状态保留、贴图焦点与单张 Esc、编辑器五级优先级通过；初审仅因宿主编译清单不完整阻断，本轮 `P0-1` 已修复。 |

## 终审契约与跨模块核验表

| 核验项 | 实测结论 | 客观依据 |
| --- | --- | --- |
| 窗口穷举无遗漏 | 通过 | `SettingsView.swift` 的窗口分组与图标 switch 对全部 `WindowCommand` 显式穷举；`windowFullScreen` 归入「调整」，图标独立，无泛化回退。 |
| 窗口偏好同源与复位 | 通过 | 设置与布局网格共用 `WindowCommand`；`WindowManager.resetFullScreenPreferences()` 回到关闭、自动和 110 pt，并在 `AppDelegate.reset()` 调用。 |
| 热键预检与回滚 | 通过 | 推荐键、系统冲突、应用冲突、注册失败、保存键重试和恢复默认路径由完整测试覆盖；全量运行无失败。 |
| Finder 设置页完整 | 通过 | `PreferencePage.finder` 继续渲染 `FinderSettings`；搜索词覆盖旧能力、显隐开关和三种 Office 后缀。 |
| Finder 显隐语义 | 通过 | 总开关关闭整块、功能开关关闭操作、菜单显隐只隐藏入口；常用软件、固定状态与排序保留，恢复入口只改对应布尔。 |
| Finder 模板确定性 | 通过 | 生成器两次输出 `.docx`、`.xlsx`、`.pptx`，三份与仓库逐字节一致；固定 SHA-256 与实现一致。 |
| Finder 源码 ZIP | 通过 | `LICENSE`、可执行 `scripts/validate.sh`、可执行生成器和三份模板均在 2611 项归档中；无重复路径，模板逐字节一致。 |
| 截图双入口同源 | 通过 | `PreferencePage.capture` 与 `WorkspaceCapture` 都渲染 `CaptureDefaultBoxRow`，使用同一持久化键，没有第二份缓存。 |
| 截图状态与复位 | 通过 | 普通选区首次工具栏读取偏好，重裁、微调、重排和工具切换不清状态；`AppDelegate.reset()` 精确移除截图键，同时保留窗口、滚轮反转和剪贴板复位。 |
| 贴图焦点与 Esc | 通过 | 新贴图只对新增对象请求 key 与 first responder；贴图、编辑器、输入法候选、sheet 和自动打码按唯一优先级路由，长按不重复关闭。 |
| 共享文件合并 | 通过 | `SettingsView.swift`、`AppDelegate.swift`、`WorkspaceFeatureTools.swift`、`WorkspaceCommandPalette.swift` 的三模块增量彼此独立；命令面板继续自动枚举设置页，无覆盖或孤立调用点。 |
| 发布装配边界 | 通过 | `stage_release.py` 增加三模板存在性检查并复制固定目录；候选树中目标目录只含三份模板，打包内容正确。 |
| A 档边界 | 通过 | 差异文件、完整树扫描、提交身份和提交消息核验通过；仓库内无未授权敏感命中。 |

## 裁决与发现

**PASS。** 逻辑终审未发现 `P0` 阻断缺陷或新增业务回归；模块 3 `P0-1` 修复闭环，默认、扫描和新增/关联测试门禁全部通过。

| 级别 | 明细 |
| --- | --- |
| `P0` | 无。 |
| `P1-1` | 授权实机 GUI、跨进程 AX、多屏、Finder 扩展和 Office/WPS 兼容证据尚未在本轮产生；逻辑通过不能替代这些人类验收。 |
| `P1-2` | `stage_release.py` 当前仍按目录复制模板。候选目录目前干净，但建议改为固定三文件白名单复制，并同步校验固定 SHA-256。 |
| `P1-3` | 基线 `RecordingLayoutTests` 的浮窗层级失败在本轮候选环境未复现，而直接基线复跑可复现；需在统一屏幕、权限、工具链和运行方式下另开基线复现任务，禁止据此宣称修复。 |
| `P1-4` | 阅读视图基线失败仍存在，应另开任务修复；不得计入三模块结果。 |

## 实机与发布前待办

| 待办 | 老板验收要点 |
| --- | --- |
| 授权桌面 GUI 三宿主 | 使用同一提交签名候选包运行 `scripts/validate.sh --gui`；窗口宿主、截图宿主和设置宿主必须逐项留通过证据。 |
| 窗口实机 | 验证 `⌃⌥Space`、多屏、移动程序坞、台前调度自动/手选、极窄屏、恢复默认、菜单键帽、AX 拒绝和布局键盘导航。 |
| Finder 实机 | 启用 Finder 扩展后核对背景/单文件/多选右键、隐藏与恢复、重名递增和选中；三种模板 × Microsoft Office/WPS 打开、编辑、保存、重开均不得报损坏。 |
| 截图实机 | 验证双屏多张贴图、焦点切换、中文输入法候选、长按 Esc 只关一张、保存面板确认、批量关闭和默认矩形偏好双入口同步。 |
| 发布装配 | 将 `stage_release.py` 模板复制改为固定三文件白名单并校验 SHA-256。 |
| 基线修复 | 另开任务处理两个已登记基线失败，并在统一环境复现与修复后全量复测。 |
| 净室发布 | 在临时目录仅解包源码 ZIP，按 README 重建模板与应用，复核归档一致性；完成双架构原生构建、签名、安装与启动验收。 |

## 教训建议

1. 独立宿主编译脚本应在新增模块时同步维护 source manifest，或在合入门禁早期执行只读 typecheck；GUI 后半段不能掩盖编译依赖缺失。
2. 基线对比必须在同一系统、屏幕、权限、工具链和命令方式下保留候选与基线原始输出；既有失败消失时必须单独记录，不能按失败数量抵消。
3. 人类视觉、跨进程 AX、Office/WPS 和多屏验收必须显式转成 `--gui` 通过记录或老板实机证据，避免 XCTest 成功退出码掩盖未执行项。
4. 发布资源复制优先使用固定文件白名单和摘要门禁；目录级复制只有在候选目录严格受控时才可接受。
