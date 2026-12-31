# 003 · 定音（Mic Pin）

v1.9.4（Build 35）· 单个 T2（中）· A 档（公网 / 开源发布）· 基于 `main` @ `f4ae58f`。产品范围见[立项单](../00-IDEA-BRIEF-v1.9.4.md)，串行交接和历史失败见[状态页](../STATUS.md)。

## 目标与操作

老板已确认的交互为单个目标和一个「自动保持固定」开关。模块统一称「定音」，固定一个系统默认输入设备。用户选择麦克风后开启「自动保持固定」，蓝牙耳机接入抢走默认输入时自动切回。外接目标拔掉或不可用时只允许临时切到 Mac 内建麦克风，确认生效后显示 **临时回退（内建麦克风）**。原目标保留名称和「已离线」标记，可取消、可更换，重连后自动切回。系统没有可用内建麦时保留当前输入，等待目标恢复。

- 契约默认模块可用，首次无目标，自动保持固定关闭。开关关闭时选择仅记忆，开启时改选立即复核。关闭开关停止守卫并保留所选目标。「取消固定」同时清空目标和关闭开关。停止时沿用当下系统输入，避免覆盖用户后续选择。
- 菜单、首页、命令面板和自定热键共用切换逻辑。无目标时打开「定音」工作台供选择。有目标时切换开关。打开页面、搜索、查看列表和关闭窗口均无切换副作用。重启后按持久偏好恢复守卫。
- 范围外包括多设备拖拽优先级、输出设备、音量、AirPods 降噪与通透、蓝牙电量。保持 `Recording/`、`NSMicrophoneUsageDescription`、`PermissionOnboardingView`、`PuarHelper`、代理、翻译、剪贴板、窗口管理、右键助手、截图、清洁模式、阻止休眠、Android/H5、`README.md` 及立项单原样。

## 文件归属与串行交接

Swift 业务路径相对 `Sources/Shoubian/`，行号锚定 `f4ae58f`。后端先交付可独立编译的注册、控制器、适配器、版本和测试。后端合入后，前端接手展示。共享文件以表中符号为界，契约变更经〔CEO〕批准、〔CTO〕先更新。

| 归属 | 文件与符号 | 约定 |
| --- | --- | --- |
| 后端 | `MicPin/MicPin.swift`、`MicPin/MicPinHAL.swift`、`MicPin/CoreAudioMicPinHAL.swift` | 依次承载控制器、状态与偏好，HAL 协议、设备值与筛选，系统属性读写与监听实现。 |
| 后端 | `App/Shortcuts.swift:4–78,183,202–216,238–252` | 追加 `ToolAction.micPin`，`rawValue` 为 `micPin`，`title` / `module` 为「定音」，`symbol` 为 `mic`，`initial` 为 `nil`。`handle(_:isDown:)` 纳入 `pressedToggleActions`，长按一次、抬起复位，`unregister(_:)` 清标记，`pressed(_:)` 沿用录制分流。 |
| 后端 | `App/AppDelegate.swift:14–24,156,165–185,363–369,405–428` | 在 `init(organizer:cleanMode:keepAwake:)` 尾加 `micPin: MicPin? = nil`，持有唯一 `let micPin: MicPin`。`modules` 末尾追加 `ToolAction.micPin.module`。`applicationDidFinishLaunching(_:)` 通过单实例检查、读禁用表后调用 `micPin.setEnabled(enabled(.micPin))`。`hotKeyEnabled(_:)` 沿用模块判断，`invoke(_:)` 先守卫 `enabled`，无目标走 `showWorkspace(.micPin)`，否则调用 `micPin.setAutoKeep(!micPin.state.autoKeep)`。 |
| 后端 | 同文件 `388–404,445–464,819–836,898–941` | `systemDidWake(_:)`、`screensDidWake(_:)` 复用现有通知调用 `reconcile()`。`changeModule(_:on:)` 同步 `setEnabled(_:)`，`reset()` 确认后清偏好，`applicationWillTerminate(_:)` 退出清理，详见生命周期。 |
| 后端注册 → 前端展示 | `App/WorkspaceView.swift:4–78,94–100,176–200`、`App/MicPinPresentation.swift` | 同步 `modules`，`WorkspacePage` 在 `.keepAwake` 后追加 `.micPin = "定音"`，`section` 为 `.system`，`action` 为 `.micPin`，复用图标，`subtitle` 为「固定默认麦克风」。`pageContent` 接 `MicPinPresentation.workspace(app:)`，停用走原空态。后端提供可构建的 `@MainActor enum MicPinPresentation` 及 `static func workspace(app: AppDelegate) -> some View`、`static func settingsSection(app: AppDelegate) -> some View` 占位。前端接管该展示文件，两页共用真实控件。 |
| 后端 | 仓库根下 `Resources/Info.plist:13–14` | 开发阶段单点更新字符串 `CFBundleShortVersionString` 为 `1.9.4`、`CFBundleVersion` 为 `35`。打包沿用 `script/stage_release.py` 同步访达扩展。 |
| 前端 | `App/MenuContent.swift:71–100,248–319,337–353,749–756` | `toolboxActions` 末尾追加一次，`results` / `toolCell` 走搜索、快捷键和 `invoke(_:)`。`toolsView` 从双列格排除，在阻止休眠下设独立状态和快捷开关行，纳入空态判定，变高调用 `model.resizeToContent()`。无目标跳转先关闭面板并避免恢复原窗口抢焦点。 |
| 前端 | `App/WorkspaceHome.swift:14–17,161,253` | 首页在阻止休眠行后加独立行，显示状态、切换按钮及 `app.navigate(to: .micPin)` 详情按钮。`HomeQuickTools` 保持八项。停用隐藏首页及菜单执行行。 |
| 前端 | `App/WorkspaceCommandPalette.swift:8–13,29–45,64–120,132–162` | `paletteActions` 在 `.settings` 前加入一次 `.tool(.micPin)`。`title` 区分「切换定音」「定音」「定音设置」。`searchText` 给执行和页面同组词，`index` 从动作、页面及设置派生，`MenuCommand.rank` 共用。`results` / `isEnabled` 停用时过滤执行项，保留页面和设置，`perform` 复查后走 `app.invoke(.micPin)`。 |
| 前端 | `App/SettingsView.swift:5–64,248,334–343,393–397,447–460` | 独立 `PreferencePage.micPin = "定音"`，补 `symbol`、`keywords`，追加至 `PreferenceGroup.features.pages`。`settingsContent` 接 `settingsSection(app:)`。停用仅可启用。`.modules` 复用 `app.modules` / `changeModule`，`.shortcuts` 复用 `matchingShortcuts` / `shortcutRow(_:)`，专页跳转用 `showShortcutSettings(for: .micPin)`。 |

**热键 ID 与导航。** `ToolAction.tools` 在 `.keepAwake` 后追加 `.micPin`。基线 `allCases = tools + WindowCommand.allCases.map(Self.window)`，注册和收件都按 `allCases` 下标加一。直接沿用拼接会使全部窗口 ID 加一。将原 17 个工具抽成一份有序列表，`tools` 取该列表加定音，`allCases` 取该列表加 19 个窗口动作后再加定音。旧工具 1–17、窗口 18–36（`Windows/WindowCommand.swift:4–8`）、定音 37，各出现一次。`WorkspacePage.shortcutKey` 仍仅前九页返回数字，定音返回空串，保留 ⌘1–9 原映射及 ⌘0 打开主界面（`AppDelegate.swift:309,323–328`）。

## 控制器和持久化

`@MainActor final class MicPin: ObservableObject` 持有 `@Published private(set) var state: MicPinState`。各界面用 `@ObservedObject` 观察 `app.micPin`，一次发布一致快照。所有选择和切换经控制器，后台回调只发送值。

| 类型或成员 | 语义 |
| --- | --- |
| `MicPinState: Equatable, Sendable` | `phase: MicPinPhase`、`devices: [MicPinDevice]`、`currentUID: String?`、`targetUID: String?`、`targetName: String?`、`autoKeep: Bool`。`devices` 仅含在线输入。`currentUID` 仅取实读默认值，无法映射时为 `nil`。按 UID 在最近一次成功读取的列表中判断目标是否在线。首次读取完成前或读取失败时，禁止误报离线。 |
| `init(defaults:hal:now:sleep:)` | 依赖均可省略。`defaults: UserDefaults` 默认 `.standard`，`hal: MicPinHAL?` 默认 `nil` 时装配 `CoreAudioMicPinHAL`。`now: @escaping () -> ContinuousClock.Instant` 和 `sleep: @escaping (Duration) async throws -> Void` 默认连续单调时钟及可取消延时，测试注入可推进时钟。初始化仅载入偏好，首次 `setEnabled(true)` 后方可访问 HAL。 |
| `func selectTarget(uid: String?)`、`func setAutoKeep(_ on: Bool)` | 仅接受当前列表的唯一 UID，显式重选同一项也可恢复守卫。传 `nil` 取消固定。无目标拒绝开启。有离线目标可开启回退。重复设置相同开关幂等。 |
| `func setEnabled(_ on: Bool)`、`func reconcile()`、`func reset()`、`func shutdown()` | 分别同步模块可用性、复核、恢复默认、永久终止。模块停用时忽略唤醒与选择。详情打开或展开设备列表时单次只读刷新。自动保持关闭时释放常驻监听。 |

| `UserDefaults` 键 | 类型、默认与写入 |
| --- | --- |
| `micPin.targetUID` | `String?`，缺省 `nil`。非空 UID 原值精确匹配。缺失、空白或类型错误视作未选，忽略孤立名称和开启值。 |
| `micPin.targetName` | `String?`，缺省 `nil`。随选择保存，仅同 UID 在线时刷新。名称缺失用「所选麦克风」。离线、临时回退和重启保留原目标，禁止写入回退设备信息替代目标。 |
| `micPin.autoKeep` | `Bool`，缺省或类型错误为 `false`。仅有有效目标才能恢复 `true`。取消固定、确认重置移除上述三键。HAL ID、当前输入、回退、抑制和重试状态仅存于内存。 |
| `modules.disabled` | 排序的 `[String]`，缺键或缺「定音」即启用。停用保留目标、开关偏好及绑定，`shortcuts.sync(hotKeyEnabled)` 注销热键，重新启用按偏好恢复。 |
| `key.micPin` | `KeyChord` JSON Data（`code: UInt32`、`modifiers: UInt32`、`label: String`）。缺键、显式清空的空 Data 均无绑定。沿用 `sameBinding` 查重和 Carbon 独占注册，冲突保旧。`restoreDefault(for:)` 成功移除键，`restoreDefaults()` 沿用成组失败回滚。 |

## HAL 边界与事件处理

借鉴 [realruian/SoundPin](https://github.com/realruian/SoundPin)（MIT）的设备标识、事件合并与读回机制，独立实现。沿用 `Package.swift` 的 macOS 15、Swift tools 6.0 和 `swiftLanguageModes: [.v5]`。音频仅用系统 `CoreAudio` / `AudioToolbox`，零外部依赖。仅 GUI 主进程读设备属性、写系统默认输入；无需打开音频流、请求录音权限或新增授权弹窗。`App/Entry.swift:7,25` 的助手分流先于应用装配。

`@MainActor protocol MicPinHAL: AnyObject` 按下表注入。`MicPinDevice: Equatable, Sendable` 含 `id: AudioDeviceID`、`uid: String`、`name: String`、`transport: UInt32`、`inputChannels: Int`、`isAlive: Bool`、`canBeDefault: Bool`。列表行身份用 `uid`，`id` 仅供本次 HAL 访问。`MicPinEvent: Equatable, Sendable` 为 `.devices`、`.defaultInput`。

| 方法 | 适配器与判定 |
| --- | --- |
| `func devices() async throws -> [MicPinDevice]` | 从 `kAudioObjectSystemObject` 的 `kAudioHardwarePropertyDevices` 取候选。按 `kAudioDevicePropertyStreamConfiguration` 的 `kAudioObjectPropertyScopeInput` 读取可变长 `AudioBufferList`，校验长度，累加各缓冲的 `mNumberChannels`。结合 `kAudioDevicePropertyDeviceIsAlive`、输入域 `kAudioDevicePropertyDeviceCanBeDefaultDevice`，只接受存活、可作默认、输入通道大于零且非 `kAudioDeviceTransportTypeHDMI` 的设备，过滤纯输出。生产与假数据共用筛选判定。 |
| 设备身份 | 读 `kAudioDevicePropertyDeviceUID`、`kAudioObjectPropertyName`、`kAudioDevicePropertyTransportType`。仅 `kAudioDevicePropertyTransportType == kAudioDeviceTransportTypeBuiltIn`（属性读值相等）可作内建回退。按 UID 精确匹配，同名不同 UID 各自独立，拒绝空 UID、重复 UID 的歧义写入。属性读取错误或枚举中途失效导致无法确定目标时视为读取失败，禁止用缺失数据推断离线。 |
| `func defaultInput() async throws -> AudioDeviceID?`、`func setDefaultInput(_ device: MicPinDevice) async throws` | 系统对象、`kAudioHardwarePropertyDefaultInputDevice`、全局域、主元素。`kAudioObjectUnknown` 表示无默认值，读错抛出。写前复查 UID 对应的最新 ID、可用性与属性可写性，检测换代则放弃旧 ID 并重取列表。只写该属性，检查 `OSStatus`。 |
| `func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws`、`func stopListening()` | 对系统对象全局域主元素的设备列表与默认输入各注册一个 `AudioObjectAddPropertyListenerBlock`，保存地址、队列及原 block，按原参数 `AudioObjectRemovePropertyListenerBlock`。整对交付，部分成功先回滚。停止幂等，先使投递失效，失败的注销保留句柄供再次清理，未结清时禁止重复注册。 |

**并发边界。** 控制器在主 actor 串行决策，适配器把同步属性读写送到同一后台串行队列。Swift 6 边界只传 `Sendable` 值、可取消任务与 `@Sendable` 回调。指针、缓冲区和系统对象由适配器管理，禁止跨并发域传递。通知只投递事件，经弱引用跳回主 actor。切换目标时作废旧写任务，复用健康监听。停止或重挂监听时另行作废旧监听回调。取消排队操作，后台写前检查取消，异步返回后复核代次、有效目标和开关。已进入系统的写可能迟到，丢弃旧结果；仍在守卫时串行复核最新选择，已停止时禁止补写。

1. **监听与恢复。** 模块启用、目标存在且 `autoKeep` 开启时先挂监听再读全量快照，消除启动空窗。合并两种通知，最后一次后 **0.1s** 复核。首次注册失败后依次等待 **0.3s / 1s / 3s**，最多四次尝试，挂好立即复核。耗尽进入 `.failed(.listener)`，停止自动写入。唤醒、重选或重新启用可发起新一轮。两类唤醒合并后重取列表和默认输入，仅守卫开启时校准。无周期轮询，重复唤醒合并，健康监听复用。
2. **确定有效目标。** 每轮重读设备和当前默认输入，优先取指定 UID 的新 ID。确认目标不在可用集合时，只在可用内建输入中选取，优先当前已用的内建麦，其次按 UID 稳定排序取首个。没有候选进入 `.offline`，保留监听，零写入。禁止按名称、列表首项或蓝牙类型猜测。原目标重连立即结束回退，按新 ID 复核。已命中则直接确认，回退期间同样守卫内建麦。
3. **写入与确认。** 同一时间最多一轮写入。默认输入不同才进入 `.switching` 并异步写。每次写后等 **0.1s** 读回，失败或不符再等 **0.2s** 复读。即使写调用报错，实际读回命中也算成功。仍未命中时分别退避 **0.3s / 1s**，重取快照再决定是否重写，每轮最多三写。读回必须同时匹配当前 UID 和 ID。途中新事件只标记待复核，设备变更优先重新解析，旧目标失效立即终止旧轮。禁止因自身回声开启并行写或重置预算。
4. **失败边界。** 初读失败保留最近可信列表，当前输入标未知，进入 `.failed(.read)`。写入耗尽进入 `.failed(.write)`。同一有效目标及同一默认输入的重复通知仅刷新读数。待实际设备或默认输入变化、唤醒、重选或重新开启后复核。迟到的成功读回可解除写失败。失败不清除用户选择。
5. **防拉锯。** 有效目标已确认后，复核发现默认输入从命中变为不同，且原有效目标仍可用，记一次被抢。恢复确认后才可再记一次。按有效 UID 与 HAL ID 分开记录，使用单调滑窗 `(now − 10s, now]`，**第 4 次**被抢时在写前进入 `.suppressed`，前三次允许纠正。初次固定、拔插、重复通知、写重试和读回延迟不计。暂停仍收事件和更新当前输入，禁止继续抢写。窗口自然过期、普通唤醒或无关设备变化均不解除暂停。目标以新 HAL ID 重连、用户重选（含原目标）、重新启用「自动保持固定」均清计数和暂停并立即复核。离线时按独立的内建目标执行回退，原目标从离线恢复后重新开始守卫，丢弃离线前的暂停记录。
6. **停止与退出。** 关闭自动保持、取消固定、停用模块、确认重置及退出共用幂等清理，先取消去抖、退避、读回及写任务，再注销双监听，清除运行态。重置在全模块启用循环前调用 `micPin.reset()`，取消重置保留会话。`applicationShouldTerminate(_:)` 沿用确认及延迟退出，取消退出仍守卫。`applicationWillTerminate(_:)` 开头同步 `shutdown()` 释放监听，拒绝后续唤醒、重启和迟到回调。

## 展示状态与文案

`MicPinPhase: Equatable, Sendable` 与界面共用下表。目标行独立显示「固定目标」，默认输入行显示「当前输入」，同一设备可兼有两者。可信列表缺目标时额外保留一条记忆行「名称 · 已离线」，支持「取消固定」或另选，禁止将该行作为在线候选。回退和暂停均保留开关开启态。

| 阶段 | 显示 | 条件 |
| --- | --- | --- |
| `.disabled` / `.unselected` | 此模块已关闭 / 请选择麦克风 | 模块停用 / 已启用但无目标 |
| `.off` | 自动保持固定已关闭 | 有选择，仅记忆 |
| `.switching` | 正在切换 | 首次守卫复核中或尚待写入确认 |
| `.pinned` | 已固定 | 读回命中所选目标 |
| `.fallback` | 临时回退（内建麦克风） | 目标不可用，读回命中内建麦 |
| `.offline` | 已离线，暂无可用内建麦克风 | 两者均不可用 |
| `.suppressed` | 已暂停防拉锯 | 详情提供「重新选择」及开关 |
| `.failed(MicPinIssue)` | 暂时无法读取输入设备 / 暂时无法切换麦克风 / 自动保持暂不可用 | `MicPinIssue: Error, Equatable, Sendable` 分别为 `.read`、`.write`、`.listener` |

工作台和独立设置页用 Puar 深色极简风格，复用 `HandworkStyle`、`HandworkCard`、`PreferenceCard`、`PreferenceSwitch`、列表卡片与选中勾标。禁止原生灰底默认 `Picker`。状态与选择用文字和辅助功能值区分，长名称可截尾并提供完整辅助功能标签。名称按纯文本显示，过滤控制字符。设置页及工作台禁止堆砌 CoreAudio、HFP、SCO、错误码或系统限制小字。搜索统一覆盖「定音」「麦克风」「输入设备」「蓝牙」「爆音」，仅索引产品词。

## 测试矩阵与验证门禁

### 模拟 HAL 与关联回归

测试路径相对 `Tests/ShoubianTests/`。后端 `MicPinTests.swift` 注入隔离偏好域、可推进时钟和假 HAL，记录监听对数、事件、写入序列、读回结果及快照。前端 `MicPinUITests.swift` 和快照使用同一套合成设备。所有自动化测试零真实音频设备操作，清理测试偏好及任务。

| 场景 | 必验结果 |
| --- | --- |
| 枚举与首次固定 | 多缓冲求和，过滤零输入、纯输出、HDMI、失活及不可设默认项。同名异 UID 可区分，空或重复 UID 不误写。无目标和关闭开关零写；开启后只写目标，已命中零重复写。 |
| 蓝牙抢麦与抖动 | 两类通知交错，99ms 未触发，最后一次后 100ms 合并一次。切回目标，回声不增次数，无空闲轮询。 |
| 异步故障 | 写报错、读回延迟、最终成功、三写耗尽、默认值读取错误、列表读取异常分别验证。陈旧 ID 禁写，写中改选、关闭、重置、退出均拒绝旧代次发布或追加重试。 |
| 防拉锯 | 10 秒内前三次可恢复，第四次零写且暂停，恰满 10 秒的旧记录移出。暂停后普通通知和唤醒不重抢。分别验证新 ID 重连、重选同一或不同目标、关后重开解除抑制。 |
| 回退与记忆 | 拔掉、失活、输入通道消失时仅回退真实内建麦。当前已是内建麦免写，名称伪装的蓝牙麦不可回退。无内建麦、空列表均安全等待。重启仍展示离线目标，重插同 UID 新 ID 自动切回，取消或更换后旧目标重连无效。 |
| 监听与生命周期 | 第一或第二项注册失败、部分回滚、三档退避后恢复或耗尽。两种唤醒均能补偿睡眠期间漏事件。重复启停、偏好损坏、取消与确认重置、取消退出、最终退出及迟到回调，核验监听数、偏好与写次数。 |

| 归属及既有测试 | 同步断言 |
| --- | --- |
| 后端 `WorkspaceTests.swift:22–31` | `testWorkbenchAndSettingsRoutesUseOneWindowAndTheSameNotes` 保留页面动作模块集合等于 `app.modules`，补「定音」唯一、页面到动作映射及复用原窗口。 |
| 后端 `ProxyAndShortcutTests.swift:55–75` | `testUniqueDefaultsAndKeyboardLabels` 保留仅 `.capture`、`.selectionTranslation` 默认非空，补 `.micPin.initial == nil`、工具末项和唯一性。另在新测试中对照基线固定顺序逐项核验旧 36 个 ID 与新 ID 37、注册和分派、长按去重、冲突保旧、自定义与主动清空升级、禁用与恢复。回归 `WindowShortcutTests`、`ShellHostTests`。 |
| 前端 `WorkspaceNavigationTests.swift:37–69,98–114` | 五词逐个命中执行、页面、设置和菜单，停用仅过滤执行，重启用可执行。设置搜「麦克风」保留 `.permissions` 首位并断言包含 `.micPin`。核对原九个数字映射、无 0、定音空键和设置页数。 |
| 前端 `DesignShowcaseSnapshotTests.swift:19–24,77–86,136,166` | `settings` 补 `("micPin", "定音")`，工作台由 `WorkspacePage.allCases` 枚举。注入假控制器，按明暗主题检查设置全集及文件名唯一。 |

前端另测入口唯一、开关联动、离线行操作、当前输入与目标区分、状态文案及快捷键跳转。回归 `KeepAwakeUITests` 的八项快捷工具和菜单奇偶布局。仓外分目录设置 `SHOUBIAN_DESIGN_AUDIT_DIR`，分别设 `SHOUBIAN_DESIGN_COMPACT` 为 0、1 运行 `swift test --filter DesignShowcaseSnapshotTests/testExportDesignShowcase`。核对工作台 980×660 / 760×500、设置 840×620 / 610×390、菜单 360 pt，检查长名称、滚动、独立行、仅启用定音时的空态、焦点及按钮可达性。

### 机器与 A 档门禁

| 命令 | 通过条件 |
| --- | --- |
| `./scripts/validate.sh --scan` | 每次提交前退出 0，含未忽略新文件，零未核准命中。保留已有指纹和规则。 |
| `./scripts/validate.sh` | 每次实现、送审和串行合入前退出 0，初筛、Swift 注释检查、`swift build` 与快速组通过。 |
| `swift test --filter MicPin` | 新增核心、界面与独立补测全过，零跳过。快速组仅含部分既有关联方法，须另跑新组。 |
| `./scripts/validate.sh --full` | 无过滤执行 `swift test`，保留原始输出、退出码、用例及跳过原因。按[历史基线](../STATUS.md)在相同环境复验 `f4ae58f` 与候选树，逐用例、位置、断言原因核对。新增失败、构建失败或用跳过代替通过均阻断，单例重跑不能抵消全量失败。 |

检查 `git diff --check f4ae58f..HEAD` 及完整差异，核对受保护模块、助手分流与权限，源 plist 仅版本两键变化。提交作者与提交者均使用指定 GitHub noreply 身份。设备名称和 UID 仅用于本地选择与展示，禁止进入日志、上报及真实设备快照。复核输入转义、凭据、开源许可及来源，若复用 MIT 代码须保留版权和许可声明。用仓外受限词表扫描源码与解包产物，按 README 净室重建，复核源码白名单和三份 Office 模板。全新独立工作区对完整检出树、完整差异和受影响调用点盲审，要求 `PASS`、零 P0、零新增回归。

### 隔离 arm64 候选与实机验收

1. 在隔离工作树从通过验收的提交运行 `script/build_and_run.sh --package-arm64`，该分支仅产出 `dist/Puar-macOS-arm64.zip`。用 `ditto -x -k` 解到独立空目录，沿用 `build_dmg_from_zip` 的应用及「应用程序」快捷方式布局，`hdiutil create` 以 UDZO 生成 `Puar-1.9.4-arm64-mic-pin-candidate.dmg`。候选制盘与挂载检查均在隔离目录完成，禁止覆盖已安装的 Puar。
2. 执行 `hdiutil verify Puar-1.9.4-arm64-mic-pin-candidate.dmg`，用 `hdiutil attach -readonly -nobrowse` 只读挂载。对解包及挂载的 `Puar.app` 执行 `codesign --verify --deep --strict --verbose=2`，核对访达扩展和助手签名。用 `lipo -archs` 确认主程序、访达扩展、包内助手均仅 arm64。用 `plutil` 核对源、解包与挂载的主应用及扩展版本 `1.9.4` / `35`，完成后卸载。附提交号、验签结果和 `shasum -a 256 Puar-1.9.4-arm64-mic-pin-candidate.dmg` 输出。
3. 老板在隔离候选验证系统设置的「声音 → 输入」与定音显示一致，连接蓝牙耳机、播放音乐和来电提醒时确认指定麦保持为默认输入，音乐和提醒音无爆音或免提降质。验证拔掉外接麦回退、重插切回、睡眠唤醒、关闭开关、停用及退出后手动切换输入不会被抢回，全程无新增麦克风权限请求。
