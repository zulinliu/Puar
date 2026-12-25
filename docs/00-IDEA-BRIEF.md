# 00-IDEA-BRIEF：三模块功能新增与体验优化（窗口管理 / 右键助手 / 截图）

> 基准版本：`main` @ `46b9f91`（已同步 fork 源仓库 `ctop007:main`）
> 任务档位：**T3（重）** · 风险档位：**A 档（公网 / 开源发布）**
> 适用规范：遵循仓库根目录 `AGENTS.md`

---

## 1. 立项目标

基于最新 `Puar` 代码，完成三个核心模块的功能新增与交互优化，并保持既有行为兼容、设置持久化清晰、开源仓零敏感信息泄露：

1. **窗口管理模块**：新增独立「窗口全屏」动作（支持 `⌃⌥Space` 快捷键）与台前调度区域避让配置（开关 + 默认 `110` 宽度）。
2. **右键助手模块**：「新建文件」新增 Office 三件套（`.docx` / `.xlsx` / `.pptx`）最小合法空模板；「指定软件打开」新增独立的右键菜单显隐开关。
3. **截图模块**：桌面钉图支持 `ESC` 仅关闭当前选中/聚焦的那张，并对齐贴图标注编辑器 `ESC` 优先级；新增「截图后默认选中矩形标注」开关及独立设置入口。

---

## 2. 需求明细与现状锚点

### 2.1 窗口管理模块
- **现状锚点**：`Sources/Shoubian/Windows/WindowCommand.swift`、`WindowManager.swift`、`ManagedWindow.swift`、`WindowControls.swift`、`Sources/Shoubian/App/SettingsView.swift`。当前已有基于 AX frame 铺满 `visibleFrame` 的 `maximize`（默认 `⌃⌥↩`），共 18 个动作，**无**台前调度检测或避让逻辑。
- **目标需求**：
  1. **保留现有「最大化」（`maximize`）**，**新增独立动作「窗口全屏」**（AX frame 铺满当前屏幕可用区域，**非 macOS 原生全屏 Space**）。
  2. **快捷键绑定**：支持将 **`⌃⌥Space`（Control + Option + 空格）** 绑定为「窗口全屏」快捷键（需在设计阶段核验与系统输入法切换/现有 `Shortcuts` 录键及注册逻辑是否冲突，若冲突给出清晰提示或回退机制）。
  3. **台前调度避让设置**（**仅作用于新增的「窗口全屏」动作**，不影响其余 18 个现有布局）：
     - 开关：「避开台前调度区域」，**默认关闭（`false`）**。
     - 宽度数值：台前调度区域宽度，**默认 `110`（像素/pt）**，可调范围 **`80–360`**。
     - 方向判定：开启开关时，按系统偏好自动判定台前调度条位于屏幕左侧或右侧并扣减对应可用宽度；无法读取偏好时给出合理默认（如左侧）并在设计文档中说明边界。
  4. **入口一致性**：同步补齐设置页/工作台开关与数值控件、布局网格、菜单栏子菜单及快捷键配置入口。

### 2.2 右键助手模块
- **现状锚点**：`Sources/FinderMenuKit/FinderActions.swift`、`FinderMenu.swift`、`FinderStore.swift`、`Sources/PuarFinder/main.swift`、`Sources/Shoubian/Finder/FinderHost.swift`、`FinderSettings.swift`。当前「新建文件」支持 `.txt`/`.md`（0 字节）、`.json`/`.html`（最小模板）；「指定软件打开」仅含总开关 `enabled` 与子开关 `openWith`（关闭不清空列表但直接隐藏菜单项）。
- **目标需求**：
  1. **新建 Office 文件**：在「新建文件」中新增 **Word（`.docx`）**、**Excel（`.xlsx`）**、**PPT（`.pptx`）** 三种格式。
     - 必须使用**内嵌最小合法 OOXML 模板文件**（非 0 字节空文件），确保双击可用 Microsoft Office / WPS 等正常打开且不报损坏。
     - 复用既有排他创建与重名递增规则（`未命名.<ext>`、`未命名 2.<ext>`…），创建后在 Finder 中选中。
     - 确认 App Group `FinderMenus.json` 兼容与旧版本反序列化缺省回退（防止升级后旧配置读取失败）。
  2. **「指定软件打开」菜单显隐开关**：
     - 保留原有「指定软件打开」功能开关（`openWith`）与已配置应用列表（含固定状态与顺序）。
     - **新增独立子开关「在右键菜单中显示『指定软件打开』」**（**默认开启 `true`**）。
     - 关闭该子开关时：**仅在 Finder 右键菜单中隐藏「指定软件打开」相关入口**（一级固定项与二级子菜单/「其他软件…」），**不关闭 `openWith` 功能本身、不清空也不修改已配置应用列表与固定状态**。
     - 同步更新主 App `FinderSettings` 文案与说明，避免用户混淆「关闭功能」与「仅从右键菜单隐藏」。

### 2.3 截图模块
- **现状锚点**：`Sources/Shoubian/Capture/RegionSelector.swift`、`RegionToolbar.swift`、`Annotation.swift`、`PinnedImage.swift`、`PinSurface.swift`、`PinEditor.swift`、`PinCollection.swift`、`Sources/Shoubian/App/WorkspaceFeatureTools.swift`、`SettingsView.swift`。当前桌面钉图无 `ESC` 绑定且新钉出不自动 `makeKey()`；`PinEditor` 按 `ESC` 会跳过文字编辑态直接触发取消；截图叠加层首次弹出工具栏无默认高亮工具；`SettingsView` 暂无独立「截图」设置页。
- **目标需求**：
  1. **桌面钉图 `ESC` 关闭当前选中钉图**：
     - 当某张桌面钉图处于选中/聚焦态（`keyWindow`）时，按 `ESC` **仅关闭这一张钉图**（不影响其他钉图）。
     - **刚钉出到桌面时自动获取焦点**（`makeKey` 或等价机制），以便用户立即按 `ESC` 关闭刚钉出的图。
     - 核查右键菜单快捷键展示与现有 `⌘W`（关闭当前）/ `⇧⌘W`（关闭全部）保持兼容。
  2. **对齐 `PinEditor`（贴图标注编辑器）的 `ESC` 优先级**：
     - 与 `RegionSelector` 行为一致：**① 保护中文输入法候选态（`hasMarkedText`） → ② 若处于文字编辑态先退出编辑（`finishText`） → ③ 无编辑态时再关闭/弹出放弃未保存标注确认**。
  3. **截图后默认选中「矩形标注」及开关**：
     - 新增持久化开关「截图后默认选中矩形标注」，**默认开启（`true`）**，**仅作用于截图叠加层**（不影响 `PinEditor` 既有默认行为）。
     - 开启时：框选完成首次弹出工具栏即创建/激活 `.box`（矩形）标注工具并高亮对应按钮，用户仍可随时切换其他工具。
     - 关闭时：保持现状（首次弹出无默认高亮标注工具）。
     - **设置入口**：同时在工作台「截图」页（`WorkspaceCapture`）与 `SettingsView` **新增的独立「截图」设置页**中提供该开关（两处绑定同一持久化键，状态实时同步）。

---

## 3. 不做项（Out of Scope）

- 不修改代理（Mihomo）、翻译、录屏、剪贴板、分屏现有 18 项布局逻辑、Android（Flutter）与移动端 H5 代码。
- 不顺手修改 README 中指向 `ctop007/Puar` 的 Releases 链接。
- 不强行重构或删除现有 `script/` 目录下的 20 个构建与校验脚本（由〔CTO〕在设计阶段评估是否补充 `./scripts/validate.sh` 封装现有校验入口）。
- 不实现用户自定义任意 Office 模板编辑器（本次内置最小合法 `.docx`/`.xlsx`/`.pptx` 默认模板）。
- 不更改 `PinEditor` 默认矩形标注行为（本次仅新增截图叠加层开关）。
- 不实现 macOS 原生全屏 Space 避让台前调度。

---

## 4. 验收口径

1. **机器校验与构建**：
   - 跑通目标模块相关既有校验脚本（至少包括 `script/verify_window_management.sh`、`script/verify_capture_app.sh`、`script/verify_settings_roundtrip.sh` 及项目完整构建 `script/build_and_run.sh --verify` 或〔CTO〕沉淀的 `./scripts/validate.sh` 封装）。
   - A 档敏感信息扫描通过（零密钥、邮箱、本地绝对路径、私有模型名或内网信息入库），新增 `.docx`/`.xlsx`/`.pptx` 模板文件来源干净无元数据泄露。
2. **功能实机验收**：
   - **窗口管理**：`⌃⌥Space` 可正确绑定并触发「窗口全屏」；避开台前调度关闭时铺满可用区，开启时按设定宽度（默认 `110`，可调 `80–360`）正确避让左/右侧台前调度区；原「最大化」等 18 个动作行为不变。
   - **右键助手**：Finder 右键新建的 `.docx` / `.xlsx` / `.pptx` 可用 Microsoft Office / WPS 等正常双击打开不报损坏；关闭「在右键菜单中显示『指定软件打开』」后菜单项消失，且已配置列表与固定状态完整保留，重开即恢复；旧版 `FinderMenus.json` 兼容无报错。
   - **截图**：刚钉出的桌面钉图可立即按 `ESC` 单独关闭，多张钉图时仅关闭当前选中/聚焦的那张；`PinEditor` 中文输入法/文字编辑态按 `ESC` 不误关窗口；「截图后默认选中矩形标注」默认开启且在工作台与 `SettingsView` 独立设置页实时同步，开关切换后生效准确。
3. **盲审与文档**：
   - 按 `AGENTS.md` T3 · A 档要求完成设计前置评审、彻底盲审及 `docs/REVIEW_REPORT.md` 落盘，自动化测试随验收合入。

---

## 5. 分支与推进建议

- 严格遵循 `AGENTS.md`：严禁在主目录 `main` 直接写业务代码；〔CTO〕/〔后端技术经理〕/〔前端技术经理〕/〔测试经理〕一律使用独立子工作区分支（`design-*` / `be-*` / `fe-*` / `qa-*`）串行 Rebase 推进。
- 鉴于本仓库会持续同步 fork 源仓库 `ctop007:main`，建议在设计阶段确认是否采用**统一功能集成分支**（例如 `feat/three-modules-enhancement`）先汇总本次三模块 PR，全部验收通过后再决定合入个人 `main`，以便后续与上游同步时减少冲突面。
