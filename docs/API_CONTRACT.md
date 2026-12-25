# 三模块技术契约

设计基线为 `main` @ `2a95274`。实测返修 Round 1 以 `feat/three-modules-enhancement` @ `ace68c6` 为基线。使用 Swift 工具链 6.0+、语言模式 v5、macOS 15+。`Package.swift` 定义 `Shoubian`（产物 `Puar`）、`PuarFinder`、共享 `FinderMenuKit` 和 `ShoubianTests`。相对路径以仓库根为准，App、Windows、Finder、Capture 下的 Swift 文件均位于 `Sources/Shoubian/`。

## 1. 窗口动作

### 命令、入口与偏好

`WindowCommand.windowFullScreen` 的 rawValue 为 `windowFullScreen`，标题「窗口全屏」，`changesDisplay == false`。枚举声明与 `WindowCommand.groups[4]` 同时排为 `maximize → windowFullScreen → center → restore`。组展平等于 `allCases`。`WindowLayoutGrid.groups` 的「调整」引用该组，跨屏行继续按原视觉顺序。原有 `edge(at:in:retaining:)` 顶边仍指向 `.maximize`。

- `WindowOptions` 共用同一 `AppDelegate.windows`。`SettingsView.swift` 的 `settingsGroupTitle` 归「调整」，`settingsSymbol` 新用 `rectangle.inset.filled`，补充窗口页搜索词。检查 `WindowWorkspaceView` 的 `.shortcuts`、`WindowCommandMenu` 的 `.menu`、`MenuContent` 搜索、`WorkspaceCommandPalette.swift` 的 `WorkspaceCommand` 和 `shortcutRow`。菜单执行前捕获 `model.prior`。用 `ToolAction.allCases` 的实际索引生成 Carbon ID，持久化只用字符串标识。
- `WindowManager(defaults:)` 沿用注入的 `UserDefaults`，新增可观察属性见下表。界面只写属性，值改变即落盘。整数框提交或步进时夹紧，输入中间态留在本地，无效提交恢复上次有效值。保存后下次命令生效。`AppDelegate.reset()` 经同一属性恢复默认。

| 新增属性 | 键 | 读取与写入 |
| --- | --- | --- |
| `avoidStageManager: Bool` | `windows.fullScreen.avoidStageManager` | 缺失或类型错误取 `false`，关闭时位置与宽度同时置灰并保留值 |
| `stageManagerSide: StageManagerSide` | `windows.fullScreen.stageManagerSide` | 字符串 `"auto"` / `"left"` / `"right"`，分别显示「自动」「左侧」「右侧」。默认 `.auto`，旧配置缺失、null、错型或未知值均回退 `.auto` |
| `stageManagerWidth: Int` | `windows.fullScreen.stageManagerWidth` | 非布尔整数，缺失或非法取 110，读写均限 80…360 pt，步长 1 |
| `ToolAction.window(.windowFullScreen)` 的快捷键 | `key.window.windowFullScreen` | 沿用 `KeyChord` JSON 的 `Data`；缺键走 `initial == nil`，清除写空 Data，恢复默认移除键 |

### 台前调度位置与可用区

设置与工作台共用 `WindowOptions`。「台前调度避让」分组用 `HandworkSegmentedPicker` 样式的自定义深色分段按钮替换原生灰底 `Picker`，保留「台前调度位置」可访问名称、选中态与键盘操作。删除两处底部技术备注。「避开台前调度区域」关闭时，位置与「避让宽度」同时置灰并保留原值。

选择器绑定 `WindowManager.stageManagerSide`。`UserDefaults` 按字符串读取，仅写入所选枚举的 `rawValue`。若偏好经 Codable 快照传递，同样编码为字符串，父对象在 `init(from:)` 对此字段按上表单独容错，其余字段独立解码。恢复默认同时重置为关闭、`.auto`、110 pt。

仅在执行下表中需要避让的动作、开关开启且位置为 `.auto` 时读取 `com.apple.dock` 的 `orientation`。每次重新推断，缺失、不可读或错型传 `nil`，推断结果仅当次有效。手选模式直接采用所选侧。保留现有偏好键以兼容旧版本。

`WindowManager.resolveStageManagerSide(_:dockOrientation:)` 将 `StageManagerSide` 映射为 `ResolvedStageManagerSide`。单测注入程序坞方向逐格覆盖，再用解析结果核对 `avoidedArea` 的原点和宽度。

| 所选位置 | `"left"` | `"right"` | `"bottom"` | 缺失 `nil` | 未知字符串 |
| --- | --- | --- | --- | --- | --- |
| `.auto` | 右侧 | 左侧 | 左侧 | 左侧 | 左侧 |
| `.left` | 左侧 | 左侧 | 左侧 | 左侧 | 左侧 |
| `.right` | 右侧 | 右侧 | 右侧 | 右侧 | 右侧 |

矩形使用 AX 全局逻辑点坐标系。`WindowCoordinates.displays` 已将 `NSScreen.visibleFrame` 相对主屏顶部翻转，`visibleAreas` 已排序。禁止二次翻转、重复扣菜单栏或按背板倍率放大宽度。

| 动作 | `WindowCommand` 枚举值 | 开启避让时的计算区域 |
| --- | --- | --- |
| 半屏 | `left`、`right`、`top`、`bottom` | `avoidedArea` |
| 四分屏 | `topLeft`、`topRight`、`bottomLeft`、`bottomRight` | `avoidedArea` |
| 三分屏 | `leftThird`、`leftTwoThirds`、`middleThird`、`rightTwoThirds`、`rightThird` | `avoidedArea` |
| 窗口全屏 | `windowFullScreen` | 整个 `avoidedArea` |
| 最大化、居中、还原 | `maximize`、`center`、`restore` | 原始可用区与还原历史 |
| 跨屏 | `nextDisplay`、`previousDisplay` | 原始源屏与目标屏可用区 |

1. `perform(_:on:)` 继续检查模块、前台应用、忽略列表、AX 授权和焦点。`WindowManager.execute(_:on:screens:)` 将当次避让参数传入 `destination`。先按原始 `screens` 过滤 `isWindowArea`，由 `screenIndex(for:in:)` 取与窗口交集最大者，同面积选距窗口中心最近者，仍并列取排在前者。热拔插后重算。无有效屏或窗口返回 `.noWindow`，保留跨屏及还原的 `.oneScreen`、`.noOriginal` 检查。
2. 选中屏原始可用区记为 `area`。仅开关开启且动作属于前四行（14 项）时，按 `resolveStageManagerSide` 与 `stageManagerWidth` 将 `area` 扣减一次得到 `avoidedArea`。复用 `fullScreenFrame` 的边界算法，拒绝非有限、空或负尺寸。`d = min(CGFloat(min(360, max(80, stageManagerWidth))), max(0, area.width - 1))`。左侧 `x = area.minX + d`，右侧 `x = area.minX`，宽 `area.width - d`，y 和高度沿用。宽 ≤ 1 pt 时取原区。
3. `destination` 在 `avoidedArea` 内按原 `tile` 算法舍入公共分割线，窗口全屏直接返回该区。禁止先分屏再扣或在 `execute` 重复扣减。关闭时全部动作、开启时后两行 5 项均沿用原始几何。比如原区 `(-1440,24,1440,876)` 左侧扣 110 pt 后宽 1330，左右半屏分别从 x = −1330、−665 开始，宽各 665。最大化仍从 −1440 开始，宽 1440。
4. 继续走 `ManagedWindow.constrained(_:within:)` 与 `WindowManager.apply`，最小尺寸受限时优先确保窗口在原始可用区内可见。尺寸无法满足沿用 `.notResizable`。首次实际变化记录原位置，部分 AX 写入也保留还原点。

**图标与拖动**。`destination(for:screens:original:)` 默认按传入的原矩形计算。`WindowLayoutGlyph` 和 `SnapPreviewFace` 使用各自的小画布绘制示意比例，禁止对图标扣实际屏幕的 pt 值。拖动沿用边缘命中规则与指针所在屏，`WindowDrag.tile` 对命中的分屏动作使用同一避让规则，预览外框和 `finishDrop` 落点共用布局结果。顶边最大化、拖离还原使用原区。

**单测**。`WindowManagementTests`、`WindowFullScreenTests` 遍历 `allCases`，校验上表 14 + 5 项互斥且完整。左右侧各测 80/110/360 pt，独立计算期望矩形，逐个断言 13 个分屏和窗口全屏扣减，单独断言 `maximize` 铺满原区，`center/restore/nextDisplay/previousDisplay` 均与关闭时一致。覆盖关闭时全部 19 项、奇数宽、负坐标、极窄屏、无效屏、跨屏交集与还原。`WindowLayoutGridTests` 核对图标原矩形、分段标签、置灰与重置，另验拖动预览和落点一致。

### 热键与错误状态

`WindowCommand.windowFullScreen` 推荐 `⌃⌥Space`，即 `kVK_Space`（49）与 `controlKey | optionKey`（6144），`ToolAction.initial == nil`。`KeyChord.sameBinding` 只比较键码和修饰键。用户主动绑定后才启用。禁止写入 `com.apple.symbolichotkeys` 或代改输入源快捷键。

#### 系统热键预检与实测

`Shortcuts.systemBindings()` / `CopySymbolicHotKeys` 仅供诊断。对所有组合移除 `ShortcutPreflight`、`refreshRecommendedConflicts()` 和 `Shortcuts.set` 中基于系统表的拒绝与警告。下表假设是有效新绑定、监听正常且无应用内重复。

| 系统表样本 | 键码 / Carbon 掩码 | 提交推荐键时 |
| --- | --- | --- |
| ID 60 上一个输入源 `⌃Space`，默认启用 | 49 / 4096 | 调用 Carbon |
| ID 61 下一个输入源 `⌃⌥Space`，默认启用 | 49 / 6144 | 即使精确命中也调用 Carbon |
| Spotlight `⌘Space`、Finder 搜索 `⌥⌘Space` | 49 / 256、49 / 2304 | 调用 Carbon |
| 推荐键停用、同键混合启停、缺字段或读取失败 | 任意 | 调用 Carbon |

Round 1 临时程序在 macOS 26.7.4 读取偏好与 `CopySymbolicHotKeys`，两者均显示 ID 60 开、ID 61 关。对 49/6144 调用 `RegisterEventHotKey`，普通模式（`0`）返回 `noErr`（0）及有效引用，注销返回 0。独占模式（`kEventHotKeyExclusive`）返回 `eventHotKeyExistsErr`（`-9878`）及空引用，单独进程复测一致。该结果无法确定占用方。Carbon 允许共享注册，已有独占者可能阻止共享方收到事件。ID 61 开启态及真实按键投递须在签名候选包上补验。

#### 录键与注册时点

| 时点 | 判定与可观察结果 |
| --- | --- |
| 显示推荐键、开始录键及回到前台 | 只检查 `keys.chords` 中其他动作的重复，移除橙色系统占用预警。展示本身不触发绑定 |
| 录键或点击推荐键 | `ChordRecorder.Input.keyDown` / `performKeyEquivalent`、`Shortcuts.recordBinding` 和推荐键按钮共用提交逻辑。按钮直接传入推荐组合，未进入录制或系统截获按键时也可点击。仅录键回调检查 `recordingKey == action`，防止过期回调提交 |
| 取消或输入无效 | Esc、失焦或切页走 `stopRecording()` 并恢复 `priorShortcutError`。无有效修饰键提示「请同时按住 ⌃、⌥ 或 ⌘」。同一已生效绑定复用现有注册 |
| `Shortcuts.set` | 监听失败提示「快捷键监听未启动，请重新打开 Puar」。应用内重复提示「已被 Puar 中的其他命令使用」，提前拒绝。其余有效新组合均实际调用 `RegisterEventHotKey` |
| Carbon 注册 | 先用 `kEventHotKeyExclusive`。仅「窗口全屏」的 49/6144 遇到 `eventHotKeyExistsErr` 时再用 `0` 重试一次，优先使用原生注册。每次须同时满足 `status == noErr` 和引用非空才算成功。任一模式成功即停止尝试 |
| 成功或失败 | 新注册可用后才注销旧引用、更新 `chords`、清错并持久化。所有适用的 Carbon 尝试均返回非 `noErr` 或空引用才提示「系统或其他应用已使用此组合键」。失败保留旧引用、旧键帽和旧 Data，允许重试或换键 |
| 启动及重试 | `sync` 以 `persist: false` 恢复已保存键，失败标记未生效并保留配置。`retryBindings()` 重新注册，`hotKeyEnabled` 控制模块及前台忽略状态 |

#### 仅推荐键的备用路径

仅对用户明确绑定的「窗口全屏」49/6144，在 Carbon 独占冲突且普通注册失败，或普通注册成功后用户确认「按键无响应」时，允许用户启用辅助功能兜底。仅凭系统表命中、短期未收到事件或应用内重复均不得启用。告知用户该组合在 Puar 生效期间将优先执行窗口全屏。由〔后端技术经理〕验证以下条件。

- 复用 `AXIsProcessTrusted()`。未授权提示「使用此组合键需要辅助功能权限」，「打开系统设置…」直达 `PermissionState.openAccessibilitySettings()`，授权后重试。创建或启用失败时保留原绑定与保存值。
- 仅监听会话级 `CGEventTap` 的按下与抬起。仅对键码 49 且设备无关修饰键恰为 Control + Option 的首次按下调用一次原快捷键分发，过滤自动重复，吞掉本次按下及配对抬起。额外 Shift、Command、Fn、其他按键和未配对事件透传。录制时交还录键路径，安全输入期间暂停拦截。
- 同一动作仅一个有效事件源。切换时先准备新源，成功后撤销旧源并丢弃过期回调，清除按下状态。`isRegistered` 与 `sync` 识别备用源。清除、改绑、恢复默认、模块停用、前台应用被忽略、撤权或退出时释放 tap 和 RunLoop source。超时失效后仅在仍符合条件时恢复，失败标记未生效。

**回归要求**。`WindowShortcutTests`、`WindowLayoutGridTests` 和 `ShellHostTests` 移除系统表命中必失败的断言。注入预检矩阵各样本及注册返回值，覆盖录制、未录制直接点击、应用内重复零调用、独占成功、`-9878` 后共享成功、两次失败、`noErr` 配空引用、旧引用和 Data 回滚、重试与停用。备用路径验证权限拒绝与恢复、精确匹配、长按去重、录制、切换与释放。签名包分别在 ID 61 开启和关闭时记录各次尝试的状态码、引用、真实按键回调次数及输入源变化。确认每次按键只执行一次窗口动作，检查退出后系统快捷键恢复。

## 2. Finder 共享契约

### 文件格式与生产路径

`Sources/FinderMenuKit/FinderActions.swift` 中 `FinderFileTemplate` 依次追加 `word = "docx"`、`excel = "xlsx"`、`powerPoint = "pptx"`，标题 Word、Excel、PPT。`FinderSettings` 与 `FinderMenu.make` 继续按 `allCases` 过滤。`FinderSelection.creationDirectory` 决定目录。`PuarFinderSync` 只提交 `FinderCommand.create`，主应用 `FinderHost.perform` 领取后在后台调用 `create(in:)`。新增包内重载 `package func create(in directory: URL, templatesDirectory: URL) throws -> URL`，生产入口签名保留。`FinderAssistantTests` 现有 `allCases` 循环改用该重载显式传入仓库资源目录。

- 模板源为 `Resources/Finder/Templates/Blank.docx`、`Blank.xlsx`、`Blank.pptx`。后续由同一离线生成器 `scripts/generate_finder_templates.py` 根据自写 ECMA-376 Transitional XML 和 Python 标准库生成，固定文件名与 SHA-256 清单，生成器支持向临时目录重建对比。禁止使用办公软件另存样本或联网拉取模板。
- 当前 SwiftPM 无资源声明，`script/build_and_run.sh` 在临时根编译，`script/stage_release.py` 从原仓库显式组包。后续在签名前按白名单把三文件复制到 `Puar.app/Contents/Resources/Finder/Templates/`，缺一即打包失败。扩展只用枚举与请求。主应用通过 `Bundle.main.url(forResource:withExtension:subdirectory:)` 在 `Finder/Templates` 定位，固定映射、校验字节摘要后使用。无资源、不可读或摘要不符时抛可本地化错误「内置文件模板不可用，请重新安装 Puar」，由现有提示路径处理。无外部、工作目录或空数据兜底。SwiftPM 测试按测试文件所在位置注入路径。
- 先获得完整 Data，再共用 `.withoutOverwriting`；仅 `CocoaError.fileWriteFileExists` 递增序号，其他错误直接上报。既有 txt/md、json、html 内容规则保留。成功返回实际 URL，由 `NSWorkspace.shared.activateFileViewerSelecting([file])` 选中。验证并发同名、已有文件内容、不可写目录及资源异常无空文件。

### OOXML 验收约束

三包均含 `[Content_Types].xml` 与 `_rels/.rels`，声明 rels/xml 默认类型、逐部件 Override 及根 officeDocument 关系。下表列全业务部件，带箭头的源 XML 必须有同级 `_rels/<源文件名>.rels`，从源位置解析相对目标，ID 唯一、引用闭合、目标存在且在包内。

| 包 | 必备部件与最小语义 |
| --- | --- |
| Word | `word/document.xml`，`w:document/w:body` 内空 `w:p`，无外部样式依赖 |
| Excel | `xl/workbook.xml` → `xl/worksheets/sheet1.xml`；`Sheet1`、`sheetId=1`、有效 `r:id`，工作表含空 `sheetData` |
| PPT | `ppt/presentation.xml` → `slideMasters/slideMaster1.xml`、`slides/slide1.xml`（以下相对 ppt）；幻灯片 → `slideLayouts/slideLayout1.xml`，布局 → 母版，母版 → 布局及 `theme/theme1.xml`。使用合法母版、布局、幻灯片 ID，页尺寸与备注尺寸、空形状树及必要组属性、颜色映射、空白布局、完整主题颜色/字体/格式方案 |

文件名按字典序、UTF-8 XML、LF、ZIP_STORED、无目录项，固定 DOS 时间 1980-01-01 00:00:00，普通文件 0644（ZIP `external_attr` 高 16 位 `0o100644`），单部件 ≤256 KiB。排除包注释、extra、加密、重复路径、外部关系、宏、嵌入对象、DTD、文档属性、作者、公司、路径和真实时间。`--scan` 对已有三种后缀执行 ZIP 与 XML 元数据初筛。业务交付另须三件齐全、独立解析内容类型和关系图、按 Open XML SDK 验证架构、重建比对、签名包解压核对和 Office/WPS 双端实测。

### App Group 与配置兼容

`FinderStore.shared()` 通过签名中的 `com.apple.security.application-groups` 取后缀 `.com.tiwei.puar.finder` 的组，用 `containerURL(forSecurityApplicationGroupIdentifier:)` 定位根下 `FinderMenus.json`。文件名是 FinderMenus，实际 Codable 类型为 `FinderPreferences`。主应用单写，`FinderSettingsModel.change` 每次重读、修改、`FinderStore.save` 原子替换，成功后再发布新状态。`Sources/PuarFinder/main.swift` 的 `menu(for:)` 每次重新读，保留展示租约去重。共享目录不可用或解码失败时沿用设置错误和扩展「右键助手设置…」回退，禁止用默认值覆盖原件。

`FinderPreferences` 移除 `showOpenWithInMenu` 存储属性、`CodingKeys` 项和编解码逻辑。`init(from:)` 将该字段视为未知键，读取成功后也不回写原件。`encode(to:)` 仅在下次正常保存时写出有效布尔键与 `applications`，保留应用的 `id/name/path/pinned` 和数组顺序。内存仍用 `templates: Set<FinderFileTemplate>`，编码时按枚举顺序拆分原四种后缀的 `templates` 与新三种后缀的 `officeTemplates`，空数组也写出。

```json
{"enabled":true,"copyPaths":true,"copyNames":true,"openWith":false,"newFile":true,"sendToPhone":true,"templates":["txt","md"],"officeTemplates":["docx","xlsx","pptx"],"applications":[]}
```

| 输入 | 新版 `init(from:)` / 存储结果 |
| --- | --- |
| 文件不存在 | `FinderStore.preferences()` 走 `.initial()`，默认应用发现逻辑、七格式全选、`enabled` 与 `openWith` 开启 |
| 已有文件，现行布尔键缺失或 null | `decodeIfPresent(Bool.self, forKey:) ?? true`，显式 false 优先。`applications` 缺失或 null 取 [] |
| 旧 `showOpenWithInMenu` 缺失、true、false、null 或任意其他合法 JSON 值 | 一律忽略，独立读取 `openWith`。下次保存的 JSON 中该旧键消失 |
| 两个格式字段均缺失或 null | 七格式全选 |
| 旧文件显式提供 `templates`，含空数组 | 保留已选集合。缺失或 null 的 `officeTemplates` 不追加格式，空集仍为空集 |
| 新文件提供 `officeTemplates` | 原数组缺失或 null 时原四项全选，显式数组按原值。两数组解码为字符串，原数组也接受已知 Office 后缀，另一个数组仅取 Office 后缀。合并、去重，未知字符串不启用；读文件不触发回写 |
| 格式字段类型错误、元素非字符串、现行布尔键错型、坏 JSON、无效应用记录 | 向上传播错误，保留原文件，重试重读 |
| 旧程序读取新版文件 | 仅认识原四种格式的旧程序可忽略 `officeTemplates`，重写后可能丢弃该键，重新升级按旧配置回退。交付同版本主应用和扩展 |

### 指定软件打开与请求校验

`FinderSettings` 仅保留「指定软件打开」开关，绑定 `model.flag(\.openWith)`。删除缩进子开关、说明及「已从右键菜单隐藏 / 恢复显示」提示条。总开关关闭时「常用软件」页优先显示「右键菜单已关闭」，「开启」仅设置 `enabled = true`。总开关开启且 `openWith == false` 时提示「已关闭『指定软件打开』菜单，已固定常用软件仍在一级菜单可用」。

`FinderMenu.make` 先判断 `enabled`，再按配置顺序把 `pinned == true` 的应用直接加入一级菜单，最后按 `openWith` 决定是否添加选择入口。`FinderCommand.allowed(in:)` 先守卫 `enabled`，再对 `.openApplication(id)` 要求 `prefs.applications.contains { $0.id == id && (prefs.openWith || $0.pinned) }`，对 `.chooseApplication` 要求 `prefs.openWith`。未知或已移除 ID 一律拒绝。新建继续受 `enabled && newFile && templates.contains(type)` 及目录条件约束，其他命令沿用各自开关。

| `enabled` | `openWith` | 菜单 | 已配置固定 ID | 已配置未固定 ID | `.chooseApplication` |
| --- | --- | --- | --- | --- | --- |
| false | false / true | 菜单为空，全部命令拒绝 | 拒绝 | 拒绝 | 拒绝 |
| true | false | 应用区仅展示固定一级项，无二级菜单、「其他软件…」或独立「指定软件打开…」 | 放行 | 拒绝 | 拒绝 |
| true | true | 固定一级项，未固定项与「其他软件…」组成「指定软件打开」子菜单。无未固定项时改用独立「指定软件打开…」 | 放行 | 放行 | 放行 |

`FinderAssistantTests`、`FinderSettingsTests` 覆盖上述两表及空列表、全固定、全未固定和混合排序。检查旧键错型仍能读、原文件字节未变、正常保存后旧键缺失、两组格式与应用顺序往返。切换总开关和 `openWith` 后核对提示、恢复按钮与菜单层级。对已发出请求，在 `FinderStore.take` 前切换开关、取消固定或移除应用，按最新配置逐格断言。验证 `enabled == true && openWith == false` 时固定项可领取，并由 `FinderHost.perform` 按 ID 找到配置的应用打开选中 URL。

跨进程沿用 `puar-finder://request/<UUID>`，选区和命令只存组内 `Requests`。`take` 原子移动领取、检查时间差 ≤120 秒、非空文件 URL 及最新允许条件，重复调用不二次创建。对异常路径、外部 URL 和过期请求做拒绝测试。

## 3. 截图与贴图

### 偏好和截图叠加层

新增 `CapturePreferences.defaultBoxKey = "capture.defaultBox"`（定义在 `Capture/CapturePreferences.swift`，供独立截图宿主编译）。标准 `UserDefaults`，Bool，缺失或非法取 true。新增共用设置行，两处均用 `@AppStorage(CapturePreferences.defaultBoxKey)`，初值 true，不缓存副本。`AppDelegate.reset()` 移除键。`WorkspaceFeatureTools.swift` 的 `WorkspaceCapture` 放在区域截图卡与贴图列表间，现有工作台侧栏实际标题为「截图与贴图」。`SettingsView.swift` 新增 `PreferencePage.capture = "截图"`，加入 `.features`、图标 `viewfinder`、关键词「截图 矩形 标注」与内容分支；`WorkspaceCommand.settingsPages` 自动枚举。

1. `CaptureController.showSelector` 已传 `direct: tool != .capture`。新增 `RegionSelector` 初始化参数 `defaults: UserDefaults = .standard`，仅在普通截图有效选区首次 `mouseUp` 后、`showToolbar()` 前读键。首选标志按选区维护，`resetSelection()` 清零；拖动重裁、断屏重排、工具切换和 `marksChanged()` 均不得重新选工具。直接模式照旧回调。
2. 从 `choose(_:)` 提取新增 `activateTool(_ tool: AnnotationTool) -> Bool`，与手动路径共用 `snapshotForSelection`、`MarkCanvas(snapshot, inline: true)`、选区 frame、层次、编辑回调及 first responder。首次开启选 `.box`，缺快照回退到无画布工具栏并允许手动重试。关闭时 `canvas == nil`。初始化只选工具，零笔画、零撤销、无待放弃标记。`showToolbar` 只排版，避免递归。`RegionAction.annotate.tool == .box`，经 `refreshControls → RegionToolButton.update(canvas:)` 驱动高亮和调色板。
3. 现有 `RegionSelector.keyDown` 在无画布时支持方向键微调。新建空画布时保留选区微调与缩放手柄，更新选区同步 `recrop`，绘制后按既有画布规则处理。测试直接复制、保存、贴图，尤其检查 Retina 边界与透明像素。`MarkCanvas.tool` 仍默认 `.box`，`PinEditor` 初始化不读此键。

### 焦点和 Esc 分发

- `PinCollection.add` 在注册回调、追加并 `pin.reveal()` 后仅对新对象请求 `window.makeKey()` 和 `window.makeFirstResponder(surface)`。普通 `reveal` 用于批量恢复，避免抢焦点。`PinPanel` 已允许成为 key，保留 `.nonactivatingPanel` 和多空间显示。`PinSurface.mouseDown` 已显式取焦。系统拒绝取焦时尊重当前键窗口，不全局激活应用或注册全局 Esc。
- 在 `PinSurface.swift` 的 `PinPanel.performKeyEquivalent(with:)` 与 `PinSurface.keyDown(with:)` 使用同一局部路由，裸 Esc（53，无控制、选项、命令、Shift）且事件属于该面板、`isKeyWindow`、`NSApp.keyWindow === window`、可见、无 sheet、无菜单跟踪时，非重复按下只调用一次 `PinnedImage.requestClose()` 并消费，重复事件直接消费。子控件或菜单正在处理取消时交还系统。禁止按数组末项或鼠标屏幕寻找目标。保留写入、草稿保护和 `windowWillClose` 的集合清理。
- `PinnedImage.makeMenu()` 的关闭项继续以 `w + .command` 调用 `requestClose`，用标题补充「Esc」；全部关闭仍为 `w + [.command,.shift]` → `closePins` → `confirmCloseAll(from:)`。原菜单键等价处理继续转发，两条路径不能重复响应。
- `PinEditor.swift` 当前取消按钮直接绑定 Esc。移除该绑定，在编辑面板按键入口统一仲裁 `performKeyEquivalent`、`keyDown` 与 `cancelOperation`，参考 `CaptureGeometry.swift` 中 `CapturePanel` 的候选保护和 `RegionSelector.escape()`。仅当前编辑器接收，一次按键只前进一步，忽略重复键。按钮点击沿用 `choose` 的明确取消语义。

| 当前状态，按上到下优先 | 该次 Esc 的唯一结果 |
| --- | --- |
| 编辑面板已有 sheet | 交给 sheet，放弃确认默认「继续编辑」 |
| `(window.firstResponder as? NSTextView)?.hasMarkedText() == true` | 交还文本系统，不消费候选取消，禁止继续进入关闭路径 |
| `canvas.isEditingText` | `canvas.finishText()` 后焦点回画布，返回 |
| `canvas.isRedacting` | `cancelRedaction()` 后返回 |
| 其余 | `confirmDiscard` 检查 `hasPendingChanges`。无修改直接 `cancel()` 关闭编辑器，有修改仅明确选择放弃时关闭。原贴图继续存在 |

## 4. 工作区、所有权与合并队列

采用一个短期集成分支，由〔CEO〕控制队列和审批。工作区昵称与本地分支可相差工具自动添加的命名前缀，变基前核对实际 ref。

1. `feat/three-modules-enhancement` @ `ace68c6` 已包含三模块实现与首版终审报告。`design-rework-r1` 同步实测返修 Round 1 契约，返修范围为窗口快捷键、台前调度避让和 Finder 指定软件打开。
2. 每次只接收一个 PR。子分支变基最新集成头，校验后快进合入，再处理下一个。先处理窗口的编译依赖，再集成 Finder 与截图。只对文件完全独立且上游契约已可编译的内容并行。复杂后端先经〔CTO〕核方案、〔CEO〕准开工。每个子工作区独立使用本地 `.build` 和 `dist`，复用 Xcode、Swift 6、Python 3.9+，无额外私有环境配置。
3. 同步 `ctop007:main` 时先暂停队列，核对上游差异，经独立同步分支按同一变基、校验、审批顺序更新个人 `main`。由队列负责人协调集成分支基于新 `main` 一次变基并重验，活动分支依次重放各自增量。冲突退回后提交方处理，契约变更经〔CEO〕批准、〔CTO〕更新合入后双端同步。避免各模块各自合并上游或覆盖共享历史。
4. 冻结集成头，全新 `qa-three-modules-<轮次>` 在完整树盲审，测试与报告排队合入。终审经老板确认，集成分支变基最新 `main`，复跑默认、扫描、全量和受影响实机项，再由〔CEO〕串行合入。基线变化须复核受影响路径。合入及删除子工作区前关闭各自启动的进程。

| 归属 | 代码与依赖边界 |
| --- | --- |
| `be-windows` | `Windows/WindowCommand.swift`、`WindowManager.swift`、必要的 `App/Shortcuts.swift`，窗口逻辑测试。`ManagedWindow.swift` 复用原约束。在 `AppDelegate.swift` 仅接入窗口重置，合入后移交截图分支 |
| `be-finder` | `Sources/FinderMenuKit/`、`Sources/PuarFinder/main.swift`、`Finder/FinderHost.swift`、三份资源和生成校验、打包复制与逻辑测试。`Package.swift` 当前无需新增依赖 |
| `be-capture` | 新增 `CapturePreferences`、偏好读取与选择状态测试，窗口分支合入后接入 `AppDelegate.reset()` 的截图重置。如需拆出事件判定，用独立 Capture 文件，供界面调用 |
| `fe-windows` → `fe-finder` → `fe-capture` | 单一写者负责 `App/SettingsView.swift`、`App/WorkspaceFeatureTools.swift`、`Windows/WindowControls.swift`、`Finder/FinderSettings.swift`、`Capture/RegionSelector.swift`、`RegionToolbar.swift`、`PinSurface.swift`、`PinnedImage.swift`、`PinCollection.swift`、`PinEditor.swift` 的界面与事件接线。按窗口、Finder、截图依次提交，分模块 PR 用各自独立 `fe-<topic>` 工作区顺序接力，上一工作区交付后再转移共享文件所有权 |
| `qa-<topic>` | 独立新增回归测试、覆盖报告；每轮全新工作区，模型隔离由编排层执行 |

窗口枚举与 `SettingsView.swift` 的两个穷举 switch 有编译依赖。先由前端在 `fe-window-prepare` 保留既有映射、为新增调整项预留通用分组和图标回退，再合窗口枚举及 `WindowManagementTests.testMagnetKeyboardMap` 的新增键码（插在 Return 与 C 之间），最后由前端收回显式穷举并完成控件。`WindowLayoutGridTests` 检查导航及紧凑宽度，`DesignShowcaseSnapshotTests` 的明暗设置清单随截图页更新。`WorkspaceNavigationTests`、`ShellHostTests`、`FinderAssistantTests`、`FinderSettingsTests`、`RegionToolbarTests`、`PinWindowTests` 及独立宿主均纳入调用点核对。

## 5. 校验入口与现有脚本清单

### 三模块合入门禁（老板已批准）

`./scripts/validate.sh`（定向测试、注释检查、构建）与 `./scripts/validate.sh --scan` 均须退出 0。`./scripts/validate.sh --full` 原样执行无过滤 `swift test` 并透传退出码。按以下基线要求零新增失败，三模块新增与关联测试 100% 通过。关联用例跳过或缺少可比结果须补验。

**基线既有失败（与三模块解耦、另开任务跟踪）**。首轮评审在 `main` @ `2a95274` 与设计分支均复现退出 1，427 项、37 跳过、2 个用例共 3 处断言失败。整仓全绿由基线修复任务闭环。

| 测试用例 | 基线文件与断言 |
| --- | --- |
| `RecordingLayoutTests/testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows` | `RecordingLayoutTests.swift:64`，浮窗前后层级 |
| `Wave4QualityAndIntegrationTests/testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns` | `Wave4QualityAndIntegrationTests.swift:415`、`:417`，代码行与表格文字可访问性 |

同一系统、工具链、屏幕及权限条件下比较基线与候选的用例名、断言位置、失败原因和跳过明细。任一新增失败、同名用例新增断言失败、构建或测试中断均阻断。保留完整原始输出，已有失败消失时单独记录，禁止按失败总数抵消。更新 `main` 后重新核对差异。

### 运行方式

从 Git 工作树运行 `./scripts/validate.sh`。基线 `git ls-files script/` 实得 **18** 个文件，简报记为 20。下表按实际文件逐一列出。`scripts/` 是新增封装目录。

| `script/` 文件 | 分类 | 前提或职责 |
| --- | --- | --- |
| `verify_swift_comments.sh` | 默认 | 传入 Sources，SwiftParser / SwiftSyntax 检查注释 |
| `verify_window_management.sh` | 需人工 GUI · `--gui` | 固定编译 arm64 窗口宿主，AX、事件权限和无遮挡桌面 |
| `verify_capture_app.sh` | 需人工 GUI · `--gui` | 独立编译截图宿主，签名、AX、保存面板和批量关图确认 |
| `verify_settings_roundtrip.sh` | 需人工 GUI · `--gui` | candidate 模式，隔离目录与重签副本，校验候选 App、ZIP 和交互记录 |
| `verify_clipboard_host.sh` | 需人工 GUI | 双宿主与隔离粘贴板，可选 AX |
| `verify_translation_windows.sh` | 需人工 GUI | WindowServer 合成窗口证据 |
| `verify_signed_menu.sh` | 需人工 GUI | 签名包、跨进程菜单与按键 |
| `verify_recording_sync.py` | 可选 | 合成录制与时序分析，需 ffprobe 和专用输出目录 |
| `verify_state_index.py` | 可选 | Python 与 Node 核对历史设计索引、文档及状态覆盖 |
| `build_and_run.sh` | 可选 / 发布 | `--verify` 打包并启动、检查进程，`--package` 打包，`--release` 生成分架构发布物 |
| `stage_release.py` | 发布专用 | 装配主应用、扩展、资源与签名 |
| `make_icon.swift` | 发布专用 | 生成图标，会写资源 |
| `package_source.py` | 发布专用 | 源码白名单归档，默认排除验收证据 |
| `verify_source.py` | 发布专用 | 临时目录重建源码、比较载荷和签名 |
| `verify_release.sh` | 发布专用 · GUI | 隔离安装、启动冒烟或空闲长测 |
| `verify_upgrade_receipt.py` | 发布专用 | 配合旧包、隔离目录与升级回执 |
| `install.sh` | 发布专用 | 安装、替换与扩展注册 |
| `uninstall.sh` | 发布专用 | 卸载及运行状态检查 |

- 默认 / `--quick` 执行扫描、Swift 注释检查、`swift build`（含类型检查）和定向 `swift test --filter`。窗口几何、布局导航和快捷键迁移取自窗口测试；截图覆盖多屏裁剪与坐标；设置覆盖 Finder 存储读写、权限失败重试与设置路由。截图和设置宿主脚本没有独立无头模式，快速组用对应逻辑测试，签名交互留给 GUI。后续将新增纯逻辑用例加入快速组。
- `--full` 运行同样的扫描、静态检查和构建，改跑无过滤 `swift test`，包含需要可用桌面的 AppKit 用例。单列 XCTest 跳过原因。`--gui` 检查三个目标宿主用例确有通过记录，需先由 `script/build_and_run.sh --package` 生成同一提交的候选包和 ZIP，再运行快速组与上表三项 GUI 脚本。Intel 另做原生架构窗口实测。`--help` 显示参数。成功 0，参数错误 2，扫描或前提失败 1，构建和子脚本错误透传非零，命令缺失 127。退出 0 仅说明当前模式完成，实机权限、跳过项和发布包另验。
- `--scan` 独立扫描 Git 已跟踪与未忽略新文件的工作树内容、相对文件名与符号链接目标。覆盖凭据模式、邮箱、主目录、常见网络地址与域名、私有模型配置规则。`PUAR_SCAN_TERMS_FILE` 可指向仓外逐行纯文本词表，补齐特定名称。既有公开网段、合成测试数据、代码标识符按文件绑定命中规则与完整原行集合的 SHA-256，新增或改写匹配行需逐项复核。通用规则也覆盖脚本自身。图片、编译资源与压缩依赖按二进制计数，来源与载荷另审。暂存与工作树一致后再验，另查提交消息和发布归档。
- OOXML 每个 XML 和 rels 部件在解析前检查原文，CR 与 CRLF 均拦截。相对和绝对符号链接按解析后的仓库边界检查，越界、断链、不可读、无法解析、链接替代已跟踪父目录以及模板链接均报错退出。仅检查链接文本与位置，报告隐藏外部目标。发布产物另需仓外受限词表和解包净室复核。

### Finder 源码归档验收

1. `script/package_source.py` 白名单包含 `Resources/`、`scripts/` 和根 `LICENSE`。逐项核对源码 ZIP 中的 `LICENSE`、可执行的 `scripts/validate.sh`、`scripts/generate_finder_templates.py` 和 `Resources/Finder/Templates/` 中的 `Blank.docx`、`Blank.xlsx`、`Blank.pptx`。任一缺失阻断 Finder 合入。
2. 从候选树打包应用及源码 ZIP，在全新临时目录仅解压源码包，按 README 重建。运行包内生成器输出至空目录，三份模板逐字节对照源包、重建应用与候选发布包。结合仓外受限词表复核解包内容和模板元数据。
3. 运行 `python3 script/verify_source.py` 核对签名、重建载荷与源码重新归档 SHA-256 一致性，记录每项结果。Git 工作树的 `--scan` 在完整检出中执行，源码 ZIP 净室重建独立验收。
