# 001 · 清洁模式（Clean Mode）

v1.9.3（Build 34）· T2 #1 · A 档（公网 / 开源发布）· 基于 `feat/v1.9.3-clean-awake` @ `5665329`。[立项单第 2.1 节](../00-IDEA-BRIEF-v1.9.3.md)规定产品范围，[状态页](../STATUS.md)记录串行顺序及历史失败。

## 使用流程

1. 用户主动选择「清洁模式」。模块默认启用，启动应用、重新启用模块、进入设置或浏览工作台页面均保持键盘可用。缺少辅助功能权限时先显示「清洁模式需要辅助功能权限」，提供「取消」和「前往系统设置」。仅后者调用 `PermissionState.openAccessibilitySettings()`，授权后由用户再次启动。
2. 启动成功时全部显示器铺满纯黑，无透明区域、标题栏或阴影。仅主屏中央展示深色 HUD，依次为键盘图标、**键盘已锁定以便清洁**、**按下 Esc 键 5 次以解锁**、5 个进度圆点、可点击的「解锁」按钮及「你的鼠标和触控板仍可使用」。副屏只有黑色背景。
3. 普通按键、修饰键、`⌘Tab`、`⌘Space` 和音量、亮度、播放暂停等媒体键全部拦截。鼠标和触控板仍能移动、点击、滚动，光标可见。背景点击不穿透到下层应用。连按五次 Esc 或单击「解锁」立即恢复键盘并撤去全部遮罩。物理电源键与 Touch ID 受固件控制，保留系统行为。

首版排除仅锁键盘不黑屏、长按 Esc 3 秒、其他模式或自定义解锁参数。阻止休眠及 `Resources/Info.plist` 版本更新归 #2。范围外包括 `PuarHelper`、强制合盖方案、代理、翻译、录屏、剪贴板、窗口管理、右键助手、截图业务、Android、移动 H5 及 README 旧 Releases 链接。

## 文件归属与共享注册点

下表 Swift 路径相对 `Sources/Shoubian/`。`be-clean-mode` 先交付可构建的核心、注册和测试，再由 `fe-clean-mode` 接管展示与入口。共享文件按符号串行交接，契约变更需〔CEO〕批准并由〔CTO〕先更新。

| 归属 | 文件与符号 | 约定 |
| --- | --- | --- |
| 后端 | `CleanMode/CleanMode.swift`、`CleanMode/CleanModeTap.swift`、`CleanMode/CleanModeOverlay.swift` | 控制器、状态机、权限复查、事件判定与独立线程、多屏窗口、资源回收、可注入依赖。 |
| 后端 | `App/Shortcuts.swift` 的 `ToolAction`、`tools`、`allCases`、`rawValue`、`title`、`symbol`、`module`、`initial` | 追加 `.cleanMode` 到 `tools` 末尾，`allCases` 自动派生。标识 `cleanMode`，标题及模块名「清洁模式」，图标 `keyboard`，默认键 `nil`。 |
| 后端 | `App/AppDelegate.swift` 的 `modules`、`applicationDidFinishLaunching`、`enabled(_:)`、`hotKeyEnabled(_:)`、`invoke(_:)` | 持有唯一 `let cleanMode: CleanMode`，模块末尾追加 `ToolAction.cleanMode.module`。沿用 `enabled` 守卫及 `shortcuts.invoke`，关掉仍在跟踪的菜单和快捷面板后启动。所有执行入口最终经过 `app.invoke(.cleanMode)`。 |
| 后端 | 同文件 `changeModule(_:on:)`、`reset()`、`applicationShouldTerminate(_:)`、`applicationWillTerminate(_:)`，`App/AppLog.swift` 的 `installCrashHandlers()` | 关闭模块、确认重置、开始退出时先停止，终止时兜底。复用 `App/Entry.swift` 的 `Entry.main()` 已安装的异常处理器。 |
| 后端注册 → 前端展示 | `App/WorkspaceView.swift` 的 `WorkspacePage`、`section`、`action`、`symbol`、`subtitle`、`WorkspaceView.pageContent` | 后端随 `modules` 同提交追加 `.cleanMode = "清洁模式"`，归 `.system`，映射同名动作和图标，补齐穷举路由。页面放 `.transfer` 后，保留原 ⌘1–9 及 ⌘0。前端实现模块卡片、功能行和「开始清洁」按钮，沿用模块关闭空态。 |
| 后端声明接口 → 前端展示 | `App/CleanModePresentation.swift`，前端另接 `App/PermissionSettings.swift` 的 `PermissionSettings`、`ObservePermissionChanges` | 前端接管工作台内容、HUD、独立的权限和故障提示。补充辅助功能用途，复用权限刷新与跳转。弹窗须支持仅菜单栏运行时展示。 |
| 前端 | `App/MenuContent.swift` 的 `toolboxActions`、`toolsView`、`results`、`invoke(_:)` | 追加一次动作，复用双列工具格、搜索与快捷键提示。关面板再执行，检查奇偶行以及窗口布局入口。`MenuCommand.rank` 自动转用工作台索引。 |
| 前端 | `App/WorkspaceHome.swift` 的 `HomeQuickTools`、`App/WorkspaceCommandPalette.swift` 的 `WorkspaceCommand.quickTools`、`paletteActions`、`title`、`searchText`、`results`、`isEnabled`、`perform` | 首页快捷工具与面板各加入一次 `.tool(.cleanMode)`。区分「开始清洁模式」执行、「清洁模式」浏览和「清洁模式设置」。支持“清洁、键盘、擦屏、Clean Mode”。停用时过滤执行项，页面仍可搜索并重新启用。 |
| 前端 | `App/SettingsView.swift` 的 `PreferencePage`、`symbol`、`keywords`、`PreferenceGroup.features.pages`、`settingsContent`、`.modules`、`.shortcuts`、`matchingShortcuts`、`shortcutRow(_:)` | 注册 `.cleanMode = "清洁模式"`，展示权限、启动及快捷键入口。模块开关复用 `app.modules` 和 `changeModule`，快捷键列表从 `ToolAction.tools` 派生，跳转用 `showShortcutSettings(for:)`。 |

Puar 深色极简风格沿用 `Handwork` 和 `PreferenceCard` 系列。HUD 固定深色，5 点明暗可辨，按钮支持首击与辅助功能标签。权限弹窗只说明用途和下一步。禁用突兀的原生灰底默认 `Picker`，界面不堆砌实现细节小字。

### 持久化

- `modules.disabled` 为排序后的 `[String]`，包含「清洁模式」即关闭。缺键或旧列表缺该项时默认可用。停用执行 `shortcuts.sync(hotKeyEnabled)` 注销热键并保留绑定，启用再同步。运行态、进度及授权结果只在内存中维护。
- `key.cleanMode` 沿用 `Shortcuts` 的 `KeyChord` JSON Data（`code: UInt32`、`modifiers: UInt32`、`label: String`），缺键或显式清空的空 Data 均无绑定。`KeyChord(event:)` 至少含 ⌃、⌥、⌘ 之一，可叠加 ⇧。`Shortcuts.set` 以 `sameBinding` 对键码和修饰位跨动作查重，Carbon 独占注册失败保留旧键和偏好。窗口全屏的特例只适用原动作。
- `restoreDefault(for:)` 成功移除该键。应用偏好重置经确认后停锁、启用模块，沿用 `restoreDefaults()` 的成组成功或失败回滚语义。旧版自定义与显式清空值继续优先。启动热键只发起启动，重复触发不切换状态，也不能依赖已被吞掉的热键释放事件才能再次启动。

## 核心与展示契约

以下为模块内 Swift 签名。`@MainActor final class CleanMode: ObservableObject` 管理一次会话，测试可向 `AppDelegate.init(organizer:cleanMode:)` 注入实例，两个参数均可省略，沿用既有初始化调用。

| 类型或成员 | 语义 |
| --- | --- |
| `CleanModePhase: Equatable` | `.idle`、`.starting`、`.locked`、`.stopping` |
| `CleanModeIssue: Error, Equatable` | `.accessibilityRequired`、`.permissionRevoked`、`.tapUnavailable`、`.tapLost`、`.overlayUnavailable` |
| `@Published private(set) var phase: CleanModePhase`、`@Published private(set) var escapeCount: Int` | 初始 `.idle`、0。主线程发布，HUD 用 `@ObservedObject` 直接观察同一实例，范围 0…5。 |
| `func start()`、`func unlock()`、`func stop()`、`func shutdown()` | 启动异步准备，按钮解锁走 `unlock()`，外部失效走 `stop()`。`shutdown()` 终止本实例并禁止后续启动。均幂等。 |
| `var onIssue: (@MainActor (CleanModeIssue) -> Void)?` | 启动时由应用装配一次。拒绝启动或故障回滚至空闲后单次回调，取消和正常解锁静默。前两项给授权引导，其他项提示“无法启动清洁模式”或“清洁模式已退出”，允许手动重试。 |

`@MainActor enum CleanModePresentation` 声明在 `App/CleanModePresentation.swift`。后端先提供可编译的接线，`pageContent` 调用 `static func workspace(app: AppDelegate) -> some View`，遮罩调度调用 `static func makeHUD(mode: CleanMode, unlock: @escaping @MainActor () -> Void) -> NSView?`，`onIssue` 连接 `static func present(_ issue: CleanModeIssue)`。后端阶段页面可用空视图、提示复用现有消息渠道，HUD 缺失必须返回 `nil` 并拒绝锁定。前端接管此文件，交付真实页面、`NSHostingView` HUD 与去重弹窗。解锁闭包弱引用控制器并校验会话，展示层不持有 tap 或修改计数。无需跨窗口广播键盘事件。

### 可注入边界

`CleanMode.init(tap: CleanModeTapping, overlays: CleanModeCovering, trusted: @escaping () -> Bool, now: @escaping () -> TimeInterval)` 由生产装配提供真实依赖，测试代入假实现。`now` 返回单调秒。协议均为 `@MainActor`，tap 实现自行隔离线程上下文。

| 边界 | 签名与数据 |
| --- | --- |
| `CleanModeTapping` | `func start(send: @escaping @MainActor (CleanModeSignal) -> Void) async throws`、`var isEnabled: Bool { get }`、`func activate() throws`、`func stop()`。`start` 在端口就绪后返回，此时仍放行输入。`activate` 校验端口并原子开启拦截，失败抛 `.tapUnavailable`。`stop` 立即令回调放行。 |
| `CleanModeSignal: Equatable, Sendable` | `.escapeDown(TimeInterval)`、`.interrupt`、`.lost`。时间取事件发生时的单调秒，按原序投递。`.interrupt` 表示中断连按，`.lost` 表示监听失效。 |
| `CleanModeCovering` | `func sync(mode: CleanMode, unlock: @escaping @MainActor () -> Void) throws` 全量同步当前屏幕，失败抛 `.overlayUnavailable`。`func closeAll()` 连同部分创建的窗口一起关闭。 |
| 输入与时间 | `CleanModeInput: Equatable, Sendable` 枚举含 `.escapeDown(repeating: Bool)`、`.escapeUp`、`.otherDown`、`.otherUp`、`.flagsChanged`、`.systemDefined`、`.pointer`、`.other`。`CleanModeFilter` 的 `mutating func handle(_ input: CleanModeInput, at time: TimeInterval) -> (suppress: Bool, signal: CleanModeSignal?)` 为独立值类型判定。`CleanMode.tick()` 供定时器及假时钟主动触发超时与健康复查。 |

### 状态转换与资源生命周期

1. **空闲 → 启动中**。仅接受已启用模块的显式启动，其他阶段重复请求忽略。先读 `PermissionState.current().accessibility`，失败保持空闲并发出 `.accessibilityRequired`，零窗口、零监听。每次启动分配新会话 ID，异步完成、观察者、按钮和延时任务都核对 ID 与阶段，旧会话只清理自身资源。
2. **启动中 → 已锁定**。在后台准备可拦截的 tap，限时 2 秒，主线程保持响应。确认端口启用、权限仍有效，再在主线程同一轮依次执行 `overlays.sync`、`tap.activate()`、发布 `.locked`。先确保全屏覆盖与解锁按钮就绪，避免用户在看不到解锁入口时失去键盘控制。取消、超时、部分失败或权限失效都走停止路径。超时后迟到的线程不得重新启用监听。无需等待无响应的启动任务才能取消。
3. **已锁定 → 已锁定**。进度、显示器变更均原地更新。监听 `NSApplication.didChangeScreenParametersNotification` 重新执行 `sync`。每秒及 `NSApplication.didBecomeActiveNotification` 复查授权和 tap 有效性，独立于只在可见设置窗口刷新的 `ObservePermissionChanges`。撤权立即退出并报 `.permissionRevoked`，端口失效或线程意外退出报 `.tapLost`。已检测到的失败直接处理，避免等待下一次轮询。
4. **启动中 / 已锁定 → 停止中 → 空闲**。第五次 Esc、按钮、模块关闭、确认重置、退出与故障共用一条幂等清理路径。先令会话失效，撤销重开资格并禁用 tap，取消计时与通知，主线程逐窗 `orderOut`、`close` 并释放内容和引用。停止并唤醒 RunLoop，移除与失效 source、失效端口，回调退出前持有对应上下文。进度归零，清理完成再允许新会话。故障和手动解锁并发只清理一次。
5. **进程退出**。`applicationShouldTerminate` 在可能出现确认框前先 `stop()`，取消退出也保持已解锁。`applicationWillTerminate` 首先 `shutdown()`。GUI 进程只注册一次 `atexit`，与 `AppLog.installCrashHandlers()` 现有未捕获异常日志共用幂等紧急释放入口，保留原日志。该入口可在任意线程关闭拦截、禁用端口并请求停止循环，主线程且 AppKit 可用时同步撤窗，禁止在崩溃线程等待主队列。强杀、致命信号等可能跳过回调，依靠进程结束时系统回收端口和窗口，重启始终空闲。实测须覆盖绕过正常退出钩子的情况。

### 事件处理与连按规则

- 参考 `App/MouseScrollReverser.swift` 的私有 `ScrollTapRunner`，另建专用线程与 CFRunLoop，使用 `CGEventTap`（`.headInsertEventTap`、`.defaultTap`），优先 `.cghidEventTap`，失败释放后回退 `.cgSessionEventTap`。两处均失败、source 创建失败、启用校验失败或就绪超时均报 `.tapUnavailable` 并回收，禁止以只读监听充当锁定。
- 掩码仅选择 `keyDown`、`keyUp`、`flagsChanged`、`systemDefined`（`NX_SYSDEFINED`，按 `NSEvent.EventType.systemDefined.rawValue` 即 14 构造位并以原始值匹配）。有效拦截时四类均返回 `nil`，包括全部媒体键和用于解锁的 Esc。移动、点击、拖动、滚动、手势和无关事件原样放行。回调只做常数时间分类和投递，禁止同步等待主线程、操作视图或记录输入内容。
- `tapDisabledByTimeout` / `tapDisabledByUserInput` 作为控制信号优先处理。仅当前仍有效的会话允许立即 `CGEvent.tapEnable` 重开一次并用 `CGEvent.tapIsEnabled` 确认。成功后清掉按下标记与连按进度并复查授权。失败、失效端口或 1 秒内再次停用时放行并发送 `.lost`，停止中的回调直接放行，禁止循环重开。
- Esc 键码 53，`keyboardEventAutorepeat == 0` 且上次已释放才产生一次 `.escapeDown`。按住、自动重复和缺少抬起的重复按下均不累加、不延长窗口。Esc 抬起只恢复下次计数资格。其他键按下、修饰键变化、媒体事件发 `.interrupt` 清零，其他抬起和指针操作不影响进度。
- 相邻有效按下间隔须 **小于 1.5 秒**。间隔达到 1.5 秒即归零，新按下从 1 开始。每次有效按下安排到期 `tick()`，按会话及最后按下时间校验，空等也要熄灭圆点。第五次按下发布 5 后立即解锁，禁止为播放动画延迟恢复。`CapturePanel.escape` 使用空回调，避免单次 Esc 旁路或双计数。

### 多屏同步

复用 `Capture/CaptureGeometry.swift` 的 `CapturePanel.overlay(frame:content:orderFront:escape:)`，以 `orderFront: false` 准备每个窗口。对本模块实例覆盖工厂的透明背景为不透明黑色，使用 `.screenSaver`、`.canJoinAllSpaces` 与 `.fullScreenAuxiliary`，替换互斥的 `.moveToActiveSpace`。按钮接受首击，背景不绑定解锁动作。

以 `NSScreen.screens` 的 `captureDisplayID` 为键，逐个覆盖完整 `frame`（含负坐标、菜单栏和 Dock），列表首屏为主屏。每次重读最新列表，先准备并置前新增窗口、更新已有窗口位置大小与缩放、迁移唯一 HUD，再移除离线窗口。切换主屏保留进度。空列表、无效或重复 ID、任一覆盖失败或主屏缺少可操作 HUD 都整组回滚并提示 `.overlayUnavailable`。其他业务的窗口和滚轮监听由各自对象管理。

## 验收

### 自动化与注册回归

- 后端在 `Tests/ShoubianTests/CleanModeTests.swift` 注入假 tap、假遮罩、授权函数和假时钟，验证拒绝授权零副作用、双层创建失败、超时迟到、重开与失效、半途撤权、屏幕变化及部分失败、并发停止和再次启动。用合成输入验证四类吞键、鼠标放行、Esc 按下与抬起、长按、插键、1.499 / 1.500 秒边界、第五次与按钮解锁。单测不依赖真实授权、硬件输入或真实黑屏。
- `WorkspaceTests.testWorkbenchAndSettingsRoutesUseOneWindowAndTheSameNotes` 要求 `WorkspacePage.action.module` 集合等于 `app.modules`。`ProxyAndShortcutTests.testUniqueDefaultsAndKeyboardLabels` 限定非空默认仅 `.capture` 和 `.selectionTranslation`。保持两项断言，另测模块禁用、偏好升级、清空、冲突保旧与重置。`ShellHostTests` 遍历所有动作检查图标。
- 前端补入口与搜索测试，覆盖 `WorkspaceNavigationTests` 和 `WorkspaceFeatureTests` 关联路径、禁用后仅页面可发现、快捷工具与设置入口不重复、进度及按钮回调。同步 `DesignShowcaseSnapshotTests.settings` 的 `("cleanMode", "清洁模式")` 明暗色清单，工作台由 `WorkspacePage.allCases` 自动枚举。核对桌面宽度和紧凑宽度下的截断、按钮及焦点。

### 机器与 A 档门禁

| 命令 | 通过条件 |
| --- | --- |
| `./scripts/validate.sh --scan` | 每次提交前退出 0，工作树含未忽略新文件，零未核准命中。`ProxyAndShortcutTests.swift` 等已有指纹按规则和匹配行全文排序计算，行号变化无影响。新增测试优先独立文件，禁止放宽扫描或改指纹绕过命中。 |
| `./scripts/validate.sh` | 实现与送审均退出 0，初筛、`script/verify_swift_comments.sh Sources`、`swift build`、定向测试通过。含英文字母的 Swift 注释须含汉字。快速组未自动纳入新测试类。 |
| `./scripts/validate.sh --full` | 无过滤运行 `swift test`，保留原始输出、退出码、跳过原因。新增及关联测试全部通过。若退出 1，仅允许[既有基线](../STATUS.md)中 `RecordingLayoutTests.swift:64` 与 `Wave4QualityAndIntegrationTests.swift:415,417` 两个用例的相同断言和原因。逐项核对，新增失败、构建失败或跳过替代通过均阻断。 |

A 档复核输入与转义、授权边界、凭据和开源许可。按键内容、键码序列及组合键事件禁止落盘、写日志或外发。提交作者与提交者均用指定 GitHub noreply 身份。源码及解包产物复核密钥、邮箱、绝对路径、受限词及私有配置，结合仓外词表和 README 净室重建。全新独立工作区盲审完整差异及受影响调用点，附实际输出，要求 `PASS`、零 P0、零新增回归。

### 实机验收

1. 从菜单、首页、工作台功能行、设置、命令面板和自定全局快捷键启动。无权限时可取消或跳转，始终能打字；授权后主动重试。禁用模块后执行项和热键失效，重新启用恢复原绑定。
2. 在桌面、全屏应用、多空间与多显示器验证纯黑覆盖及主屏唯一 HUD，热插拔、切换主屏、变更分辨率后无漏屏。普通键、`⌘Tab`、`⌘Space`、亮度、音量、播放暂停均无系统动作。鼠标和触控板可操作，背景不误解锁。
3. 验证点亮 1–4 点、超时清零、长按不累加、五次解锁及按钮首击解锁。重复启停、模块关闭、恢复默认、撤权、监听失效、正常退出与隔离实例强制终止后，键盘立即可用，无残窗、残留监听或自动重锁。记录宿主系统、输入设备和实测结果，最终隔离 arm64 DMG 交老板核验视觉和操作。
