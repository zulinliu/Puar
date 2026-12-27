# 00-IDEA-BRIEF：v1.9.4（Build 35）新功能立项——定音（固定麦克风输入设备）

> 基准版本：`main` @ `b48c9a6`（当前 `1.9.3 Build 34`）
> 目标版本：**`1.9.4`（Build `35`）**（仅修改 `Resources/Info.plist` 单点）
> 模块名称：**定音**（固定系统默认麦克风输入设备）
> 任务档位：**单个 T2（中）** · 风险档位：**A 档（公网 / 开源发布）**
> 适用规范：遵循仓库根目录 `AGENTS.md`

---

## 1. 立项目标与背景

解决 macOS 连接蓝牙耳机时的经典问题：系统自动将默认麦克风切换为蓝牙耳机麦克风，来电提醒或应用调用麦克风时触发 HFP/SCO 通道切换，导致音质骤降、提醒音或音乐音量暴增。

新增独立模块 **「定音」**，固定 macOS 系统默认输入设备（例如 Mac 内建麦克风或用户指定的外接麦），保持极简克制、零外部依赖、零特权助手、零新增系统权限弹窗。

---

## 2. 技术参考与核心方案（借鉴 `realruian/SoundPin`，MIT 协议）

- **框架与权限**：仅引入系统框架 `CoreAudio` / `AudioToolbox`（零外部依赖，兼容当前 `Package.swift` 的 `swiftLanguageModes: [.v5]` 与未来 Swift 6 并发边界）；只读写系统默认输入设备属性，**不需要麦克风录音权限**，**不修改 `NSMicrophoneUsageDescription`**，**不修改 `PuarHelper`**。
- **核心工程机制**（吸收 `SoundPin` 验证过的稳定做法）：
  1. **稳定标识**：以 `kAudioDevicePropertyDeviceUID` 作为设备持久标识（而非重连会变的 `AudioDeviceID`）。
  2. **纯事件监听（不轮询）**：监听 `kAudioHardwarePropertyDevices` 与 `kAudioHardwarePropertyDefaultInputDevice`，做 `0.1s` 级去抖动合并蓝牙插拔连发通知；监听器注册失败时有界退避恢复（`0.3s / 1s / 3s`）。
  3. **可注入 HAL 边界**：将 CoreAudio 读写与监听封装在可替换协议/结构体之后，单测可在内存中模拟插拔、抢麦、写失败、读回延迟和防拉锯场景，不改动本机真实音频设备。
  4. **异步写入 + 读回确认 + 有界重试**：切换默认输入设备在后台执行，写入后读回确认是否生效；遇系统短暂抢回时按有界次数重试。
  5. **防拉锯保护**：短时间窗口内若连续被系统/其他进程抢回超过阈值，暂停自动硬抢并更新界面状态，避免死循环耗电；设备重连（新 HAL ID）、用户重选或手动重新启用时重置抑制计数。
  6. **休眠/唤醒复核**：接入 `AppDelegate` 既有 `systemDidWake` / `screensDidWake` 监听，唤醒后重新校准设备状态。

---

## 3. 需求明细与交互口径

1. **固定模式（极简单个固定）**：
   - 用户选择**单个目标麦克风**，并提供**「自动保持固定」**开关（开启后持续守卫默认输入设备；关闭后停止自动切回，但保留所选目标）。
   - **离线与拔掉回退策略（老板拍板）**：
     - 记忆已固定目标设备的 `UID` 与名称；
     - 当目标设备**拔掉或不可用**时，**自动临时回退到 Mac 内建麦克风**（通过 `kAudioDevicePropertyTransportType == kAudioDeviceTransportTypeBuiltIn` 精准识别，防误切蓝牙麦），并在界面简洁标注当前为「临时回退（内建麦克风）」；
     - 目标设备**重新连接**后，自动切回原固定目标。
2. **输入设备列表**：
   - 仅枚举具有输入通道的音频设备（不混入纯输出/HDMI 设备），清晰区分当前正在使用的默认输入设备与已固定目标；若已固定设备当前离线，仍保留展示（带离线标识）以便取消或更换。
3. **入口与注册点**（追加在既有列表末尾，不改动既有热键 ID 顺序）：
   - `Sources/Shoubian/App/Shortcuts.swift`（`ToolAction` 追加 `.micPin`，默认快捷键留空 `nil`）
   - `Sources/Shoubian/App/AppDelegate.swift`（`modules`、`invoke`、`changeModule`、`reset`、唤醒复核与退出释放监听器）
   - `Sources/Shoubian/App/MenuContent.swift`（快捷开关/状态入口）
   - `Sources/Shoubian/App/WorkspaceView.swift`、`WorkspaceHome.swift`、`WorkspaceCommandPalette.swift`（标题与搜索词覆盖「定音」「麦克风」「输入设备」「蓝牙」「爆音」）
   - `Sources/Shoubian/App/SettingsView.swift`（独立「定音」设置页）
   - 同步更新关联测试断言：`Tests/ShoubianTests/WorkspaceTests.swift`、`ProxyAndShortcutTests.swift`、`WorkspaceNavigationTests.swift`、`DesignShowcaseSnapshotTests.swift`（若新增设置页）。
4. **界面与文案红线**：
   - 所有控件必须与 `Puar` 深色极简风格完全统一，**禁止突兀混用原生灰底默认 `Picker`**（使用深色胶囊/列表卡片等既有风格）。
   - 界面克制干净，**严禁堆砌实现细节或系统 API 限制技术小字**（如 CoreAudio / HFP / SCO 之类的说明不要糊在设置页上）。
5. **版本升级**：
   - 仅更新单点 `Resources/Info.plist`：`CFBundleShortVersionString = 1.9.4`、`CFBundleVersion = 35`。

---

## 4. 不做项（Out of Scope）

- 不做多设备拖拽优先级列表（首版聚焦单个固定 + 拔掉自动回退 Mac 内建麦克风）。
- 不做输出设备切换、音量控制、AirPods 降噪/通透模式（实验性未公开 API）、蓝牙电量读取。
- 不修改既有录音模块（`Recording/`）、`NSMicrophoneUsageDescription`、`PermissionOnboardingView`、`PuarHelper`、代理、翻译、剪贴板、窗口、右键、截图、清洁模式、阻止休眠、Android/H5 与 `README.md`。

---

## 5. 验收口径

1. **机器校验与盲审**：
   - 按 `AGENTS.md` T2 · A 档流程：独立 `codex`〔CTO〕产出增量变更单与契约 → 研发与单测 → 全新独立 `codex`〔测试经理〕盲审（`PASS`、零 `P0`、零新增回归）。
   - `./scripts/validate.sh`、`./scripts/validate.sh --scan` 与新增模拟 HAL 单测全过（覆盖：正常固定、蓝牙抢麦切回、异步写失败与读回延迟重试、防拉锯抑制与重置、拔掉自动回退内建麦、重插自动切回、监听器恢复、离线记忆、退出清理）；`--full` 较基线零新增失败。
   - A 档敏感扫描零命中；全部提交 author/committer 使用 GitHub noreply 隐私邮箱；`Resources/Info.plist` 为 `1.9.4（Build 35）`。
2. **实机验收（打隔离 `arm64` DMG 交老板实测）**：
   - 连接蓝牙耳机时，观察系统设置 → 声音 → 输入始终固定在 Mac 内建麦克风（或指定麦）；
   - 听音乐/来电提醒不再触发耳机爆音或免提降质；
   - 外接麦拔掉自动切回内建麦、重插自动恢复；关闭「定音」或退出 App 后干净释放监听。
