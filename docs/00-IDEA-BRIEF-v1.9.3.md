# 00-IDEA-BRIEF：v1.9.3（Build 34）新功能立项（清洁模式 / 阻止休眠）

> 基准版本：`main` @ `311bb92`（当前 `1.9.2 Build 33`）
> 目标版本：**`1.9.3`（Build `34`）**（仅修改 `Resources/Info.plist` 单点）
> 任务档位：**拆分为两个独立 T2（中）串行推进** · 风险档位：**A 档（公网 / 开源发布）**
> 适用规范：遵循仓库根目录 `AGENTS.md`

---

## 1. 立项目标与拆分顺序

为 `Puar` 新增两个高频独立小工具，并升级版本至 `1.9.3（Build 34）`。为避免共享注册点并发冲突，**拆分为两个独立 T2 串行推进**（每个模块独立契约 → 开发 → 盲审 → 合入集成分支）：

1. **T2 #1：清洁模式（Clean Mode）** — 方便擦拭键盘与屏幕，全黑多屏并临时锁定键盘/媒体键，鼠标与触控板保持可用。
2. **T2 #2：阻止休眠（Keep Awake / Prevent Sleep）** — 方便远程运行 AI 任务时保持 Mac 唤醒，不因自动休眠中断。

> 版本号 `1.9.3（Build 34）` 随最后一个 T2 收口（或在独立集成分支上）一并更新 `Resources/Info.plist`；全仓其余脚本与 UI 均已动态读取 `Info.plist`。

---

## 2. 需求明细与复用锚点

### 2.1 T2 #1：清洁模式（Clean Mode）
- **开源最佳实践参考**：`LUCE`、`CleanMyScreen`、`CleanYourMacKeyboard`（`CGEventTap` 全局拦截键盘与 `NX_SYSDEFINED` 媒体键、`tapDisabledByTimeout` 自动重开、退出/崩溃安全释放）。
- **仓库现有可复用原语**：
  - `CGEventTap`：`Sources/Shoubian/MouseScrollReverser.swift`（已有独立线程 `.defaultTap`、`.cghidEventTap`/`.cgSessionEventTap` 回退与 `tapDisabled` 自动重开）。
  - 多屏全屏覆盖层：`CapturePanel.overlay`（`.screenSaver` 层级）与 `NSScreen.screens` 遍历。
  - 辅助功能权限检测与引导：`Sources/Shoubian/App/PermissionSettings.swift`（`PermissionState.current()` / `openAccessibilitySettings()` / 权限变更监听）。
  - 退出清理钩子：`AppDelegate.applicationWillTerminate` 与 `AppLog.installCrashHandlers()`。
- **核心功能与交互**：
  1. **全黑多屏遮罩**：启动后覆盖当前全部显示器为纯黑画面（随屏幕增减/分辨率变化同步调整，避免漏屏）。
  2. **临时锁定键盘与媒体键**：拦截 `keyDown`、`keyUp`、`flagsChanged` 与 `systemDefined`（屏蔽普通键、`⌘Tab`、`⌘Space`、亮度/音量/播放暂停等媒体键）。**物理电源键与 Touch ID 属固件级无法屏蔽，天然作紧急兜底。**
  3. **鼠标与触控板保持可用**：不拦截鼠标移动/点击/滚动。
  4. **解锁提示与退出方式**：主屏居中展示极简深色提示（键盘图标、「键盘已锁定以便清洁」、「按下 Esc 键 5 次以解锁」、5 点进度指示、可点击的「解锁」按钮及「你的鼠标和触控板仍可使用」）；**连续按 `Esc` 5 次（建议设合理时间窗口防误累加）或点击「解锁」按钮**立即退出并恢复正常。
  5. **权限与安全兜底**：未授辅助功能权限时**禁止启动锁定**，先引导前往系统设置授权；启动/运行/退出/崩溃（`applicationWillTerminate`、`atexit`）任意异常路径均确保释放事件监听与遮罩窗口。
  6. **入口接入**：菜单栏、工作台（模块卡片/功能行）、设置页、模块开关、全局快捷键（默认留空不冲突）与命令面板；遵循统一深色极简视觉风格，不堆砌实现细节小字。

### 2.2 T2 #2：阻止休眠（Keep Awake / Prevent Sleep）
- **开源最佳实践参考**：`KeepingYouAwake`、`Amphetamine`（macOS 原生 IOKit `IOPMAssertionCreateWithName` 零特权方案，可靠轻量）。
- **明确技术边界**：
  - **首版仅采用零特权、零 root 的 `IOPMAssertionCreateWithName` 标准方案，严禁改动 `PuarHelper`（保持代理/TUN 特权助手隔离）**，不实现无外接屏的 `pmset -a disablesleep 1` 强制合盖不休眠。
  - 原生 Clamshell 模式（连接电源 + 外接显示器 + 外接键鼠）本身由 macOS 支持，无需额外 hack。
- **核心功能与交互**：
  1. **两档防休眠模式**：
     - **仅防系统空闲休眠**（`kIOPMAssertionTypePreventUserIdleSystemSleep`）：允许屏幕自动熄灭省电，后台/远程 AI 任务持续运行。
     - **同时保持屏幕常亮**（`kIOPMAssertionTypePreventUserIdleDisplaySleep`）：防止屏幕熄灭或依赖屏幕的工具中断。
  2. **定时选项**：支持「持续开启 / 30 分钟 / 1 小时 / 2 小时 / 4 小时」（到期自动释放断言并恢复 UI 状态）。
  3. **生命周期与安全**：应用退出（`applicationWillTerminate`）或关闭模块开关时必释放断言；不遗留系统电源断言；切换模式时原子替换旧断言防止泄漏或空窗。
  4. **入口接入**：菜单栏一键开关（带清晰运行状态）、工作台卡片/功能行、设置页、模块开关、全局快捷键（默认留空不冲突）与命令面板。
  5. **界面规范**：控件样式与 `Puar` 深色极简风格完全统一（禁止突兀混用原生灰底默认 `Picker`），界面克制干净，**不堆砌实现细节或系统限制小字**。

### 2.3 共享注册点（串行修改，防冲突）
- `Sources/Shoubian/App/Shortcuts.swift`（`ToolAction`）
- `Sources/Shoubian/App/AppDelegate.swift`（`modules`、`invoke`、`changeModule`、`reset`、`enabled`、`applicationWillTerminate`）
- `Sources/Shoubian/App/MenuContent.swift`（`toolboxActions` / `toolsView`）
- `Sources/Shoubian/App/WorkspaceView.swift`（`WorkspacePage`）
- `Sources/Shoubian/App/WorkspaceHome.swift`（`HomeQuickTools`）
- `Sources/Shoubian/App/WorkspaceCommandPalette.swift`（`WorkspaceCommand`）
- `Sources/Shoubian/App/SettingsView.swift`（`PreferencePage` / `settingsContent` / `shortcuts`）
- 关联单测：`Tests/ShoubianTests/WorkspaceTests.swift`、`Tests/ShoubianTests/ProxyAndShortcutTests.swift`（注意现有断言是否限定初始快捷键集合）。

---

## 3. 不做项（Out of Scope）

- 不修改 `PuarHelper`（保持代理/TUN 特权助手完全隔离），不做 `pmset -a disablesleep 1` 强制合盖不睡。
- 不修改代理（Mihomo）、翻译、录屏、剪贴板、窗口管理、右键助手、截图、Android（Flutter）与移动端 H5 既有逻辑。
- 不修改 `README.md` 旧 Releases 链接。
- 不添加「仅锁键盘不黑屏」或「长按 Esc 3 秒」等额外变体模式（首版聚焦全黑多屏 + Esc×5/按钮解锁一把过）。

---

## 4. 验收口径

1. **机器校验与盲审**：
   - 每个 T2 均按 `AGENTS.md` 执行独立 `codex`〔CTO〕增量契约 + 实现 + 全新独立 `codex`〔测试经理〕盲审（`PASS`、零 `P0`、零新增回归）。
   - `./scripts/validate.sh`、`./scripts/validate.sh --scan` 与新增单测全过；A 档敏感扫描零命中；提交作者统一使用 GitHub noreply 隐私邮箱。
   - 确认 `Resources/Info.plist` 为 `1.9.3`（Build `34`），构建产物版本一致。
2. **实机体验验收（最终打隔离 `arm64` DMG 交老板实测）**：
   - **清洁模式**：未授权限时安全引导不锁死；授权后全屏（含多屏）变黑，普通键、`⌘Tab`、`⌘Space`、音量/亮度键均被拦截，鼠标/触控板可用；连按 `Esc` 5 次圆点递增并解锁，或点击「解锁」按钮直接解锁；异常/退出后无残留锁定。
   - **阻止休眠**：开启后 `pmset -g assertions` 可实证看到对应断言（仅防系统休眠 vs 含屏幕常亮），定时到期与手动关闭/退出 App 后断言立即释放；菜单栏与工作台状态实时同步；深色极简界面无丑原生控件与技术小字。
