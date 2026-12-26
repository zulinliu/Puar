# 002 · 阻止休眠（Keep Awake / Prevent Sleep）

v1.9.3（Build 34）· T2 #2 · A 档（公网 / 开源发布）· 基于 `feat/v1.9.3-clean-awake` @ `8ce46ca`。范围见[立项单第 2.2–4 节](../00-IDEA-BRIEF-v1.9.3.md)，串行顺序及既有失败见[状态页](../STATUS.md)。

## 用户行为与边界

模块默认可用，每次启动应用均处于**已关闭**。用户可直接一键开启，再按一次关闭。首次默认「仅防系统空闲休眠」和「持续开启」，让长时间后台或远程任务运行，屏幕仍可自动熄灭。工作台和设置共用两组选择，空闲时记住下次选择，运行时立即生效。浏览页面、收起菜单、关窗、重新启用模块均不触发开启。

| `KeepAwakeMode: String, CaseIterable` | 用户选择 | 唯一持有的断言类型 |
| --- | --- | --- |
| `.system = "system"` | 仅防系统空闲休眠 | `kIOPMAssertionTypePreventUserIdleSystemSleep`，允许显示器闲置熄灭 |
| `.display = "display"` | 同时保持屏幕常亮 | `kIOPMAssertionTypePreventUserIdleDisplaySleep`，阻止闲置熄屏，同时阻止系统空闲休眠 |

`KeepAwakeDuration: Int, CaseIterable` 按下表顺序展示，原始值以秒为单位。持续开启的截止时间为 `nil`。

| 选项 | 持续开启 | 30 分钟 | 1 小时 | 2 小时 | 4 小时 |
| --- | --- | --- | --- | --- | --- |
| 枚举 | `.continuous` | `.minutes30` | `.hour1` | `.hours2` | `.hours4` |
| 原始值 | 0 | 1800 | 3600 | 7200 | 14400 |

仅 GUI 主进程以普通用户身份调用 IOKit `IOPMAssertionCreateWithName` 和 `IOPMAssertionRelease`。零特权、零 root，无授权弹窗、辅助进程或系统电源配置写入。常亮模式只持有一条显示器断言，不点亮已关闭的屏幕。主动睡眠、低电量和合盖由 macOS 处理，原生合盖外接显示器场景沿用系统行为。禁止 `pmset -a disablesleep 1`，`pmset` 仅用于验收时只读观察。

`PuarHelper` 及代理/TUN 特权通道完全隔离。范围外包括代理（Mihomo）、翻译、录屏、剪贴板、窗口管理、右键助手、截图、Android（Flutter）、移动端 H5 业务逻辑及 `README.md` 旧 Releases 链接。清洁模式的[四项 P1](../REVIEW_REPORT.md)另案跟踪，本轮不改 CleanMode 源码，不增加仅锁键盘、长按 Esc 3 秒等变体。

## 共享注册点与交接

Swift 路径相对 `Sources/Shoubian/`。`be-keep-awake` 先交付可构建的核心、注册、展示接口、版本和单测，集成后 `fe-keep-awake` 接管展示与前端测试。契约变更由〔CEO〕批准、〔CTO〕先更新。

| 归属 | 文件与符号 | 接入约定 |
| --- | --- | --- |
| 后端 | `KeepAwake/KeepAwake.swift`、`KeepAwake/KeepAwakeAssertion.swift` | 控制器、枚举、偏好、时钟、计时及断言协议和 IOKit 适配器。仅控制器拥有断言。 |
| 后端 | `App/Shortcuts.swift` 的 `ToolAction`、`tools`、`allCases`、`rawValue`、`title`、`module`、`symbol`、`initial` | 末尾追加 `.keepAwake`，`allCases` 从 `tools` 和窗口动作派生。标识 `keepAwake`，标题与模块名「阻止休眠」，图标 `cup.and.saucer`，默认键 `nil`。 |
| 后端 | 同文件 `Shortcuts.handle(_:isDown:)`、`pressedToggleActions`、`unregister(_:)` | 纳入按下去重，长按只切换一次，抬起后可再切换，注销清按下标记。录制快捷键时沿用 `pressed(_:)` 的录制分流。 |
| 后端 | `App/AppDelegate.swift` 的 `init`、`modules`、`applicationDidFinishLaunching(_:)`、`enabled(_:)`、`hotKeyEnabled(_:)`、`invoke(_:)` | 在 `init(organizer:cleanMode:)` 末尾追加 `keepAwake: KeepAwake? = nil`，持有唯一 `let keepAwake: KeepAwake`。模块末尾追加 `ToolAction.keepAwake.module`。读取禁用表后同步控制器并装配回调。所有切换经 `app.invoke(.keepAwake)` 的启用守卫调用 `toggle()`，运行中热键仍可关闭。 |
| 后端 | 同文件 `changeModule(_:on:)`、`reset()`、`systemWillSleep(_:)`、`systemDidWake(_:)`、`screensDidSleep(_:)`、`screensDidWake(_:)`、`applicationShouldTerminate(_:)`、`applicationWillTerminate(_:)` | 按下文同步启用、重置、到期复核和退出。补充 `NSApplication.didChangeScreenParametersNotification` 观察，沿用 `windowObservers` 回收。 |
| 后端 | 同文件 `StatusItemSnapshot`、`refreshItem()` 与 `App/MenuBarIcon.swift` 的 `MenuBarIcon.update` | 快照纳入运行模式（空闲为 `nil`），模式或启停变化刷新。`update` 末尾加 `keepAwakeMode: KeepAwakeMode? = nil`，激活时在现有提示和辅助功能值追加「阻止休眠 · 仅系统」或「阻止休眠 · 屏幕常亮」。保持录制/暂停计时、代理速率、品牌图标及名称的显示优先级与宽度。秒数仅在展开的界面刷新。 |
| 后端 | `App/WorkspaceView.swift` 的 `WorkspacePage`、`section`、`action`、`symbol`、`subtitle`、`shortcutKey`、`WorkspaceView.pageContent` | 与 `modules` 同提交，在 `.cleanMode` 后追加 `.keepAwake = "阻止休眠"`，归 `.system`，映射同名动作和图标，短副标题说明用途。接 `KeepAwakePresentation.workspace(app:)`，复用停用空态。新页无数字快捷键，保留原 ⌘1–9 及回工作台的 ⌘0。 |
| 后端声明 → 前端实现 | `App/KeepAwakePresentation.swift` 的 `@MainActor enum KeepAwakePresentation` | `static func workspace(app: AppDelegate) -> some View`、`static func settingsSection(app: AppDelegate) -> some View`、`static func present(_ issue: KeepAwakeIssue)`。后端先用可编译占位视图及可见错误提示，前端交付真实内容和去重提示。 |
| 后端 | `Resources/Info.plist`（仓库根目录起） | 在 #2 后端提交中单点将 `CFBundleShortVersionString` 从 `1.9.2` 改为 `1.9.3`，`CFBundleVersion` 从 `33` 改为 `34`，均为字符串。 |
| 前端 | `App/MenuContent.swift` 的 `toolboxActions`、`toolsView`、`results`、`toolCell`、`invoke(_:)` | 搜索表追加一次 `.keepAwake`，与 `.transfer` 一样从双列格中过滤出来，在工具区独占一行显示一键开关、模式、状态和剩余时间。沿用 `MenuCommand.rank`、快捷键提示和执行路由。 |
| 前端 | `App/WorkspaceHome.swift` 的 `WorkspaceHome.body`、`HomeQuickTools` | 全启用时 `WorkspaceCommand.quickTools` 已有 8 项。紧凑窗口 760 pt 扣侧栏 188、水平留白 48、首页留白 4、卡片内边距 8 后约 512 pt，8 项各约 64 pt，9 项仅约 57 pt。保留现有单行，在其下加独立功能行，含切换、状态和进入详情的独立按钮。停用隐藏整行。 |
| 前端 | `App/WorkspaceCommandPalette.swift` 的 `WorkspaceCommand.paletteActions`、`title`、`searchText`、`index`、`results`、`isEnabled`、`perform` | 追加一次 `.tool(.keepAwake)`，区分「切换阻止休眠」「阻止休眠」「阻止休眠设置」。执行项与页面支持“休眠、常亮、唤醒、咖啡因、Keep Awake”。停用时过滤执行项，页面和设置仍可查找并重新启用。执行前再校验。 |
| 前端 | `App/SettingsView.swift` 的 `PreferencePage`、`symbol`、`keywords`、`PreferenceGroup.features.pages`、`settingsContent`、`.modules`、`.shortcuts`、`matchingShortcuts`、`shortcutRow(_:)` | 注册 `.keepAwake = "阻止休眠"` 及相同关键词，调用 `settingsSection(app:)`。模块开关复用 `app.modules` / `changeModule`，快捷键从 `ToolAction.tools` 派生，页面用 `showShortcutSettings(for: .keepAwake)` 跳转。 |

## 控制器与偏好契约

`@MainActor final class KeepAwake: ObservableObject` 串行处理所有操作。视图用 `@ObservedObject` 直接观察 `app.keepAwake`，从同一个快照读取，选择控件的写入仅调用控制器方法。状态栏接收提交后的模式变化，避免在 `@Published` 的 `willSet` 读回旧值。

| 类型或签名 | 语义 |
| --- | --- |
| `KeepAwakeState: Equatable`，`@Published private(set) var state: KeepAwakeState` | 字段 `phase: KeepAwakePhase`（`.idle`、`.active`、`.stopping`）、`mode: KeepAwakeMode`、`duration: KeepAwakeDuration`、`remainingSeconds: Int?`。仅有限时运行时剩余秒数为正，其他情况为 `nil`。ID、截止时刻及清理记录私有。 |
| `func toggle()`、`func stop()`、`func setEnabled(_ enabled: Bool)`、`func reset()`、`func shutdown()` | 切换运行、幂等停止、模块开关、清理并恢复偏好、永久关闭实例。停用或终止后拒绝启动。 |
| `func setMode(_ mode: KeepAwakeMode)`、`func setDuration(_ duration: KeepAwakeDuration)`、`func tick()`、`func reconcile()` | 变更选择、按时钟结算、唤醒或屏幕变化复核。相同选择无副作用。 |
| `KeepAwakeIssue: Error, Equatable`，`var onIssue: (@MainActor (KeepAwakeIssue) -> Void)?` | `.startFailed`、`.switchFailed`、`.assertionLost`、`.releaseFailed`。状态提交后每次故障仅提示一次，例「切换失败，已保留原模式」。仅菜单栏运行时也可见，禁止原始错误码上屏。 |

- `UserDefaults` 的 `keepAwake.mode` 存模式字符串，`keepAwake.duration` 存时长整数。缺键、类型错误、未知值逐项回退到 `.system` / `.continuous`。运行态、ID、剩余时间和截止时刻仅存在内存中，崩溃或重启后须用户主动开启。
- `modules.disabled` 沿用排序的 `[String]`。包含「阻止休眠」即 `setEnabled(false)`，同步停止并执行 `shortcuts.sync(hotKeyEnabled)` 注销热键，保留选择与绑定。重启用只恢复可用性和绑定。确认恢复默认后先 `reset()` 停止并删除两项偏好，再沿用全模块启用与 `shortcuts.restoreDefaults()` 成组回滚规则。取消重置保持当前会话。
- `key.keepAwake` 沿用 `KeyChord` JSON Data（`code: UInt32`、`modifiers: UInt32`、`label: String`）。缺键与显式清空的空 Data 均无绑定。`KeyChord(event:)` 至少含 ⌃、⌥、⌘ 之一，可叠加 ⇧。`Shortcuts.set` 以 `sameBinding` 跨动作比较键码和修饰位，冲突或 Carbon 独占注册失败保留旧绑定与偏好。`restoreDefault(for:)` 成功移除键，升级保留用户自定义和主动清空值。

### 可注入边界

`KeepAwake.init(defaults:assertions:now:automaticTicks:)` 提供可省略的生产依赖。`defaults: UserDefaults` 默认 `.standard`。`assertions: KeepAwakeAsserting` 为主线程同步协议，`now: () -> ContinuousClock.Instant` 返回连续单调时刻，含系统睡眠时间。生产 `automaticTicks: Bool` 默认 `true`，测试传 `false`，以隔离偏好、假断言、可推进时钟和手动 `tick()` / `reconcile()` 驱动全流程。

| `@MainActor protocol KeepAwakeAsserting` | 约定 |
| --- | --- |
| `func create(_ mode: KeepAwakeMode) throws -> UInt32` | 以 `kIOPMAssertionLevelOn` 和固定名称 `Puar Keep Awake` 创建。仅 `kIOReturnSuccess` 且 ID 非 `kIOPMNullAssertionID` 交付所有权，否则抛错。 |
| `func release(_ id: UInt32) throws` | 对持有的 ID 调用 `IOPMAssertionRelease`，成功或确认已不存在才结清。失败保留所有权，交清理路径处理。 |
| `func isActive(_ id: UInt32, mode: KeepAwakeMode) throws -> Bool` | `IOPMAssertionCopyProperties` 复核类型与启用级别。明确失效返回 `false`，无法确认抛错，查询失败不可直接丢弃 ID。 |

### 状态转换与资源释放

1. **开启**。仅启用且空闲可创建。成功后以当前时刻加所选时长确定截止时刻，发布 `.active`。失败维持 `.idle`，无计时器，报 `.startFailed`。每次会话和计时重排使用新的代次，旧回调通过代次校验直接返回。启动、切换、停止的资源变更同步串行，提交前避免异步挂起或弹窗重入。
2. **切模式**。先结算到期。仍在运行时持有旧 ID 创建新断言；失败保留旧 ID、模式、偏好、截止时刻与原计时，报 `.switchFailed`。成功后立即释放旧 ID，再提交新 ID 和模式并持久化，沿用原截止时刻。仅替换过程可短暂同时持有两条，正常完成始终一条，无空窗。若旧 ID 释放失败，立即撤销新 ID，保留可确认有效的旧会话并提示；无法确认或撤销失败则转停止清理全部持有项。操作期间跨过截止点立即结算，禁止延长会话。
3. **改时长**。先结算到期。运行中改为另一有限时长从选择时刻重新计满该档；改为持续开启则清截止时刻及倒计时器，沿用当前 ID。空闲时改变任一选择只更新偏好及快照。已过期的会话不会因改选而重新开启。
4. **计时与唤醒**。有限时在主循环公共模式安排下一次 `tick()`，间隔至多 1 秒且不晚于截止点，面板跟踪和窗口关闭后仍计时。每次按 `ceil(截止时刻 − now())` 计算剩余秒数，禁止按回调次数递减或依赖日历时间。到点或逾期立即停止。系统及屏幕睡前结算，唤醒、屏幕参数变化时 `reconcile()` 先结算再复核仍运行的断言。有效则保留同一 ID；失效或查询失败则停止清理并提示 `.assertionLost`，禁止盲目补建。睡眠中到期在唤醒首轮释放。
5. **停止**。手动关闭、到期、模块停用、确认重置、故障或退出共用幂等路径。先令代次失效、取消倒计时，逐一释放持有项，清空截止时刻，清理完成才发布 `.idle`。已成功释放的 ID 禁止再次释放。释放异常时保留未结清 ID，显示 `.stopping`「正在关闭」，阻止新建，报一次 `.releaseFailed`。此阶段 `tick()` 仅重试未结清项，生产每秒调度一次，停用后仍能清理，测试手动驱动。禁止静默遗留或虚报关闭。
6. **退出**。`applicationShouldTerminate` 沿用现有确认和延迟退出流程，取消退出保留会话。`applicationWillTerminate` 在其他耗时清理前同步 `shutdown()`，禁止后续开启，取消调度并对全部未结清 ID 执行最后释放，不依赖下一轮事件循环。强制终止时由系统回收进程断言，重启空闲。验证所有停止路径最终零残留。

## 展示与验收

菜单、首页、工作台和设置都提供一键切换，空闲显示「已关闭」，运行时同步显示模式及「持续开启」或剩余时间。倒计时按 `m:ss` / `h:mm:ss` 显示，如「剩余 29:59」「剩余 1:00:00」，用等宽数字避免跳动，到期同轮复位。模块禁用时设置仅提供启用入口，工作台复用关闭空态。按钮有明确的开启/关闭标签和辅助功能值。使用 `HandworkCard`、`PreferenceCard`、`HandworkSegmentedPicker` 或同风格深色胶囊按钮，紧凑宽度下分行。禁止突兀的原生灰底默认 `Picker`，设置和工作台不堆砌 IOKit 名称、合盖限制等技术小字。

### 自动化与布局

- 后端在 `Tests/ShoubianTests/KeepAwakeTests.swift` 记录假断言创建/释放顺序和持有集合。覆盖两模式五档、坏偏好、重启空闲、首次失败、创建新 ID 失败保旧、释放失败回滚与重试、反复切换、重复停止、跨截止点、改时长、最后不足一秒、延迟回调、睡眠跨期、屏幕变化、失效、禁用、重置、取消退出及 `shutdown()`。逐步断言持有数、偏好和 UI 快照，测试进程零真实电源断言。
- 另测按住与抬起、停用与重绑、冲突保旧、清空及升级。保留 `WorkspaceTests.testWorkbenchAndSettingsRoutesUseOneWindowAndTheSameNotes` 的页面动作模块集合等于 `app.modules`，`ProxyAndShortcutTests.testUniqueDefaultsAndKeyboardLabels` 只允许 `.capture` 和 `.selectionTranslation` 默认非空。复验 `ShellHostTests` 图标、`WorkspaceNavigationTests` 路由、`WorkspaceFeatureTests` 和 `MenuInteractionTests` 录制计时、速率、提示及宽度。
- 前端在 `Tests/ShoubianTests/KeepAwakeUITests.swift` 覆盖入口唯一、五组搜索词、停用过滤、快捷键跳转、运行与到期联动。`DesignShowcaseSnapshotTests.swift` 的 `settings` 增加 `("keepAwake", "阻止休眠")`，工作台按 `WorkspacePage.allCases` 自动枚举。用 `SHOUBIAN_DESIGN_AUDIT_DIR` 指定仓外输出，分别以 `SHOUBIAN_DESIGN_COMPACT` 为 0 和 1 运行 `swift test --filter DesignShowcaseSnapshotTests/testExportDesignShowcase`，提交明暗双宽自查结果。
- 工作台 980×660 / 760×500、设置 840×620 / 610×390、菜单 `MenuPanel.preferredWidth` 360 pt。全模块启用、部分停用、最长时间和自定义快捷键下检查无截断、重叠、横向溢出或焦点丢失。双列工具格奇偶项与窗口布局入口均可达，菜单高度变化沿用 `resizeToContent()`，滚动与首击可用。

### 机器与 A 档门禁

| 命令 | 通过条件 |
| --- | --- |
| `./scripts/validate.sh --scan` | 每次提交前退出 0，工作树含未忽略新文件，零未核准命中。`ProxyAndShortcutTests.swift` 等已有指纹按规则和匹配行全文排序计算，行号变化无影响。新增测试独立成文件，禁止放宽扫描或改指纹绕过命中。 |
| `./scripts/validate.sh` | 实现与送审均退出 0，初筛、`script/verify_swift_comments.sh Sources`、`swift build`、快速组通过。含英文字母的 Swift 注释须含汉字。 |
| `swift test --filter KeepAwake` | 快速组未自动纳入新增类，单独运行核心、界面及独立补测，零失败、零跳过。 |
| `./scripts/validate.sh --full` | 无过滤执行 `swift test`，附原始输出、退出码、跳过原因。新增及关联测试全过。退出 1 仅允许[既有基线](../STATUS.md)的 `RecordingLayoutTests.swift:64` 与 `Wave4QualityAndIntegrationTests.swift:415,417` 两个用例相同断言和原因。逐项对照，新增失败、构建失败或跳过替代通过均阻断。 |
| `git diff --check 8ce46ca..HEAD` 与 `git diff --exit-code 8ce46ca..HEAD -- Sources/Shoubian/Proxy Sources/Shoubian/App/Entry.swift script/stage_release.py` | 均退出 0。全差异核对 `PuarHelper` 源码、`--helper-daemon` 分流、权限、协议、安装和打包流程零改动。现有打包器复制主程序后独立签名助手，按源码、分流和运行行为验证隔离。 |

版本核验以 `Resources/Info.plist` 为唯一来源。`SettingsDiagnostics.appVersion` 读取主包，SwiftPM 调试回读源 plist；关于页和 `AppUpdater` 复用该值。`script/stage_release.py` 复制主包 plist 并同步 `PuarFinder.appex` 两个版本键，`script/build_and_run.sh` 动态命名 ZIP 和 DMG，`script/verify_source.py` 从产物读版本。全仓检索两个版本键及旧版字面量，核对无新增硬编码。用 `plutil` 逐项核对源文件、签名应用、解压 ZIP 及挂载隔离 arm64 DMG 内主应用和访达扩展，版本均为 `1.9.3` / `34`，关于页显示 `1.9.3`。

A 档复核输入、转义、授权边界、凭据及开源许可。断言名称固定，禁止携带任务内容、路径或账户信息。提交作者和提交者均用指定 GitHub noreply 身份。源码和解包产物结合仓外词表检查密钥、邮箱、绝对路径、受限词及私有配置，按 README 净室重建并验证签名、载荷和归档。全新独立工作区盲审完整差异和受影响调用点，附实测输出，要求 `PASS`、零 P0、零新增回归。

### 实机与集成证据

在隔离 arm64 应用记录系统版本、主应用 PID、操作时刻与每步 `pmset -g assertions` 输出。按拥有进程 PID 和 `Puar Keep Awake` 名称定位明细，排除其他应用及系统汇总值影响。只保留相关明细，核对助手进程零条。

1. 启动为零条。分别从菜单、首页、工作台、设置、命令面板和自定热键切换。仅系统时恰一条 `PreventUserIdleSystemSleep`，常亮时恰一条 `PreventUserIdleDisplaySleep`。重复切换后旧条目消失，持续开启无倒计时。核对闲置熄屏与后台任务、常亮效果和多入口同步。
2. 选择 30 分钟，记录起始、切模式和自然到期。切模式保留截止时刻，到期显示「已关闭」且断言归零。再核对改时长、切回持续、主动睡眠与唤醒、显示器热插拔。不得因通知重复创建或在过期后恢复。
3. 每次重新开启后分别手动关、停用模块、确认恢复默认、正常退出及强制终止隔离实例，每步验证零残留。重启仅保留有效选择和自定绑定。最终隔离 arm64 DMG 交老板核验视觉和操作。
