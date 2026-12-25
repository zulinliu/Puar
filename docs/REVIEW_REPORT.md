# 窗口管理独立增量盲审报告

## 评审元信息

| 项目 | 结果 |
| --- | --- |
| 模块 | 第 1 模块 · 窗口管理 |
| 评审类型 | 独立增量盲审 |
| 档位 / 风险档 | T2 中 · A 档（公网 / 对外接口 / 开源发布） |
| 对比基线 | `7c4a92c`（设计定稿与契约冻结头） |
| 送审提交 | `feat/three-modules-enhancement` @ `668fdd5` |
| 实际评审分支 | `zulinliu/qa-windows` |
| 评审人 | `codex`〔测试经理〕 |
| 评审日期 | 2026-12-25 |
| 裁决 | **PASS** |

本报告以完整检出代码树、冻结契约、`7c4a92c..668fdd5` 差异和实际命令输出为依据，不引用开发者自评或聊天记录。报告不写入密钥、令牌、真实用户目录、内网标识或私有模型配置；提交身份只记录核验结论，不复述完整邮箱。

## 机器校验

| 核验项 | 退出码 | 实测结果 |
| --- | ---: | --- |
| `git diff --stat 7c4a92c..668fdd5` | 0 | 12 个文件，822 行新增、32 行删除；仅窗口逻辑、窗口关联入口/快捷键和窗口相关测试。 |
| 变更边界逐项核对 | 0 | 无 Finder、截图、无关模块、资源、依赖、`README.md` 或原 `script/` 变更；共享 `AppDelegate`、`SettingsView`、`Shortcuts` 与命令面板的增量均为窗口接线。 |
| `git log --format='%h %ae %ce %s' 7c4a92c..668fdd5` | 0 | 3 个提交的作者与提交者一致，均使用 GitHub 数字编号型对外匿名 `noreply` 身份；提交消息无敏感命中。 |
| `./scripts/validate.sh` | 0 | 工作树初筛通过：文本 2596、二进制仅计数 113、OOXML 0；121 个 Swift 文件注释检查通过；两次构建通过；定向测试 15 项、0 失败。 |
| `./scripts/validate.sh --scan` | 0 | 工作树初筛通过；扫描器明确提示发布产物净室复核另行执行。 |
| `swift test --filter`（8 个指定测试类） | 0 | 执行 53 项、通过 50 项、按环境门禁跳过 3 项、0 失败。 |

### 指定测试结果

| 测试类 | 执行 | 通过 | 跳过 | 失败 | 结论 |
| --- | ---: | ---: | ---: | ---: | --- |
| `WindowFullScreenTests` | 8 | 8 | 0 | 0 | 通过。 |
| `WindowShortcutTests` | 5 | 5 | 0 | 0 | 通过。 |
| `WindowManagementTests` | 17 | 16 | 1 | 0 | 通过；跨进程 AX 用例按设计仅在指定窗口验收环境执行。 |
| `WindowLayoutGridTests` | 3 | 3 | 0 | 0 | 通过。 |
| `WorkspaceNavigationTests` | 5 | 5 | 0 | 0 | 通过。 |
| `MenuInteractionTests` | 9 | 9 | 0 | 0 | 通过。 |
| `ShellHostTests` | 5 | 4 | 1 | 0 | 通过；本机可见菜单用例要求显式实机开关。 |
| `DesignShowcaseSnapshotTests` | 1 | 0 | 1 | 0 | 通过；未提供设计审计输出目录时跳过截图。 |
| 汇总 | 53 | 50 | 3 | 0 | 无失败。 |

3 个跳过项分别为设计审计截图输出目录未设置、本机可见菜单实机开关未设置、跨进程窗口验收需指定目标应用。跳过原因与代码中的显式环境门禁一致，不属于静默失败；对应实机/视觉验收仍列入终审门禁。

## 契约核验

| 契约点 | 实测结论 | 客观依据 |
| --- | --- | --- |
| 命令声明与顺序 | 通过 | `windowFullScreen` 的 rawValue、标题、`kVK_Space`、`6144` 修饰键和 `changesDisplay == false` 与契约一致；枚举声明与 `groups[4]` 均为 `maximize → windowFullScreen → center → restore`，展平等于 `allCases`。 |
| 原 18 项行为 | 通过 | 原 17 个几何项映射未改变；`maximize` 仍返回原始可用区；`edge(at:in:retaining:)` 逻辑未改，8 点/44 角、保留命中和返回值保持原行为，并由定向测试覆盖。 |
| 图标与入口 | 通过 | `destination` 新分支返回未扣减的选中屏可用区，图标绘制、关闭避让和测试共用；设置与工作台共用 `WindowOptions`，工作台布局网格引用 `groups[4]`，Carbon ID 继续按实际 `ToolAction.allCases` 索引生成。 |
| 偏好类型与键名 | 通过 | 三个键名与契约一致；布尔缺失/错型回退关闭，侧别缺失/null/错型/未知回退 `.auto`，宽度要求非布尔整数、读值非法回退 110、浮点/字符串/Data 均不采纳。 |
| 宽度夹紧与持久化 | 通过 | 读取与写入都夹紧到 80–360 pt，默认 110，步长 1；属性变化立即写字符串/整数偏好，重载往返通过。 |
| 恢复默认 | 通过 | 窗口重置依次关闭避让、回到 `.auto`、宽度回 110；`AppDelegate.reset()` 调用该方法。快捷键成功恢复默认时统一移除自定义键，包含 `key.window.windowFullScreen`。 |
| 侧别解析真值表 | 通过 | `.auto` 在 Dock `left` 时推断右侧，`right`/`bottom`/缺失/未知推断左侧；`.left` 与 `.right` 手选不受 Dock 输入影响；3×5 组合全覆盖。 |
| Dock 读取时机 | 通过 | 仅 `windowFullScreen + avoidStageManager + .auto` 才调用注入读取器；手选、关闭避让和 `maximize` 不读取。读取值只用于当次布局，持久化仍为 `.auto`。 |
| 几何计算 | 通过 | 坐标保持 AX 全局逻辑点；未二次翻转菜单栏或按显示倍率放大。左/右侧扣减公式、80/110/360、负坐标、奇数宽、1 pt 保留、无效区域拒绝和本地最小尺寸挤占留白均通过测试。 |
| 推荐键与冲突预检 | 通过 | `ToolAction.initial` 对所有窗口项返回 `nil`；空格录键生成 49/6144；预检仅命中启用且 code/modifiers 完全相同的系统项，停用、缺字段、错型、异键码或修饰键差异不阻断。 |
| 预检状态隔离 | 通过 | 推荐键与冲突提示存放在独立状态，不写 `keys.errors`；App 冲突排除当前动作，系统与 App 冲突文案可区分。 |
| 录键与注册失败回滚 | 通过 | Esc、失焦或切页停止录键并恢复原错误；系统冲突、独占注册失败或引用为空时，旧引用、旧 chord 与旧持久化 Data 均保留；成功后才注销旧引用并持久化。 |
| 启动同步与重试 | 通过 | 启动和重试走 `sync`，新注册使用 `persist: false`；冲突解除后能恢复已保存键，失败保留配置并标错。 |
| 设置页穷举 switch | 通过 | 设置页相关 switch 无泛化 default 回退；新增命令同时归入「调整」并使用 `rectangle.inset.filled`，无遗漏编译分支。 |
| 控件状态与输入 | 通过 | 关闭避让时位置和宽度同时禁用、降色并保留值；开启恢复可用。本地中间态保留，提交、失焦或关闭开关时无效草稿恢复当前有效值，越界值夹紧；外部更新在未聚焦时同步回输入框。 |
| 说明文案 | 通过 | 两个入口共用同一说明：无公开左右偏好，自动模式按 Dock 方向推断，左→右、右/底/未知→左，实际相反时可手选。 |
| 搜索与可达性 | 通过 | 设置页、命令面板、菜单搜索和布局网格均收录新动作；窗口全屏、台前调度、避让和推荐键关键词可达；布局键盘导航包含新项且跳过不可用行。 |
| A 档红线 | 通过 | 差异敏感扫描、工作树 `--scan`、提交身份与提交消息复核无命中；报告不引入私有配置或本机路径。 |

## 跨文件核验

1. `WindowCommand`、`WindowManager`、`WindowControls`、设置页、快捷键、命令面板与 `AppDelegate` 的调用点已对照完整检出树核验；新增状态没有孤立实现。
2. `WindowLayoutGrid.groups` 直接引用 `WindowCommand.groups[4]`，菜单布局和设置快捷键分组保持同一来源；菜单在渲染时捕获 `model.prior`，搜索结果也在执行前捕获目标。
3. `ShortcutPreflight` 同时服务设置页提示和工作台未设键提示；实际注册仍经 `Shortcuts.set` 的精确冲突预检与独占注册。
4. 窗口偏好由注入 `UserDefaults` 的同一 `WindowManager` 实例读写；设置页与工作台没有第二份偏好缓存。

## 裁决与发现

**PASS。** 未发现 `P0` 阻断缺陷或新增业务回归；机器校验、冻结契约、跨文件调用点和窗口/关联回归全部通过。

| 级别 | 明细 |
| --- | --- |
| `P0` | 无。 |
| `P1-1` | 3 项环境门禁用例跳过：设计快照需输出目录、可见菜单需实机开关、跨进程 AX 需指定窗口宿主。不阻断逻辑合入，但合入/发版前必须按契约完成实机、GUI、多屏和视觉验收。 |

## 教训建议

1. 环境门禁跳过应在报告中按用途归类，并在终审清单中转成必须补验的证据，避免 XCTest 的成功退出码掩盖未执行的视觉或跨进程验收。
2. 新增偏好建议在实现期同时覆盖写路径、错型读路径、恢复默认和跨入口同源，本模块的测试分层可作为后续偏好类改动模板。
3. 系统热键冲突应以启用状态、键码和修饰键的精确四元组判定；标签无关、停用行丢弃、API 失败继续独占注册的策略已形成可复用用例。

---

# 右键助手独立增量盲审报告

## 评审元信息

| 项目 | 结果 |
| --- | --- |
| 模块 | 第 2 模块 · 右键助手 |
| 评审类型 | 独立增量盲审 |
| 档位 / 风险档 | T3 重 · A 档（公网 / 开源发布） |
| 对比基线 | `f4a12f7`（模块 1 盲审合入头） |
| 送审提交 | `feat/three-modules-enhancement` @ `e871efc` |
| 实际评审分支 | `zulinliu/qa-finder` |
| 评审人 | `codex`〔测试经理〕 |
| 评审日期 | 2026-12-25 |
| 裁决 | **PASS** |

本报告以完整检出代码树、冻结契约、`f4a12f7..e871efc` 差异和实际命令输出为依据，不引用开发者自评或聊天记录。提交身份只记录核验结论，不复述完整邮箱；报告不写入本地路径、内网信息或私有模型配置。

## 机器校验

| 核验项 | 退出码 | 实测结果 |
| --- | ---: | --- |
| `git diff --stat f4a12f7..e871efc` | 0 | 12 个文件，676 行新增、19 行删除。变更限于 Finder 共享逻辑、主应用 Finder 设置与搜索词、Office 模板、生成器、发布装配/源码白名单和 Finder 测试；无窗口、截图、无关模块或 `README.md` 变更。 |
| `git log --format='%h %ae %ce %s' f4a12f7..e871efc` | 0 | 2 个提交的作者与提交者一致，均使用 GitHub 数字编号型对外匿名 `noreply` 身份；提交消息无敏感命中。 |
| `./scripts/validate.sh` | 0 | 工作树初筛通过：文本 2597、二进制仅计数 113、OOXML 3、已有指纹文件 27；121 个 Swift 文件注释检查通过；两次构建分别 25.27 秒和 32.29 秒完成；定向测试 19 项、0 跳过、0 失败。 |
| `./scripts/validate.sh --scan` | 0 | 工作树初筛通过，计数与默认校验一致；扫描器明确提示发布产物净室复核另行执行。 |
| `swift test --filter Finder` | 0 | 匹配 1 个关联更新脚本用例和 `FinderAssistantTests`、`FinderSettingsTests`，合计 19 项、0 跳过、0 失败；其中 Finder 助手 11 项、Finder 设置 7 项。 |
| 差异敏感复核 | 0 | 默认与独立扫描均无新增密钥、令牌、邮箱、用户目录、内网地址、内网主机或私有模型配置命中；模板 XML 也通过扫描器内嵌 OOXML 初筛。 |
| `git status --short` | 0 | 报告提交前无未预期改动。 |

## OOXML 与源码 ZIP 验证

| 核验项 | 实测结果 | 结论 |
| --- | --- | --- |
| 临时目录重建 | `scripts/generate_finder_templates.py` 两次输出三份模板；与仓库文件逐字节一致，两次输出也逐字节一致。 | 通过 |
| 固定摘要 | `.docx` / `.xlsx` / `.pptx` 实测 SHA-256 分别为 `5888b468c473849b5e58d2dbc22ba79df99d4b31616decc49e9abdebef3af6e0`、`106b44f780fb9fc91577e308846d906f54842f92b103054ee2d348f8dfa9827a`、`a9b0047337c37e8ef92db7e5cd6a8492c672a4fef731f6baeca72961b256bed5`；与 Swift 固定清单一致。 | 通过 |
| 独立 ZIP/XML 解析 | 三包分别为 3、5、11 个部件，关系边分别为 1、2、7。字典序、无目录项、无重复、`ZIP_STORED`、无注释/extra/加密位、固定 DOS 时间、`0o100644`、UTF-8、LF、无 DTD、无宏/嵌入对象/外部关系、无作者/公司/路径/真实时间元数据均通过。 | 通过 |
| Content Types 与关系图 | 默认 `rels/xml` 类型完整；业务 Override 与实际 XML 部件一一对应；根 Office 关系唯一，ID 唯一、目标相对且闭合，Word/Excel/PPT 必备语义与契约一致。 | 通过 |
| 源码 ZIP | 在 `HEAD` 临时检出中运行 `script/package_source.py`；归档 2607 项，包含非空 `LICENSE`、可执行 `scripts/validate.sh` 与生成器，以及三份模板；模板 SHA-256 与仓库一致。临时目录自动清理。 | 通过 |
| 发布装配 | `script/stage_release.py` 在签名前复制三模板到 `Contents/Resources/Finder/Templates`；`script/build_and_run.sh` 经 `stage_release.py` 进入同一路径。临时最小装配环境中删除 `.xlsx` 实测退出 1，报缺少该模板，未产出签名应用或 ZIP。 | 通过 |

## 契约核验

| 契约点 | 实测结论 | 客观依据 |
| --- | --- | --- |
| 模板枚举与入口 | 通过 | 枚举顺序为原四项后追加 `word`、`excel`、`powerPoint`；标题为 `Word`、`Excel`、`PPT`。原 `create(in:)` 保留，并新增 `package func create(in:templatesDirectory:)`；生产路径继续由主应用后台调用并选中结果。 |
| 固定 SHA-256 与失败路径 | 通过 | Office 分支先完整读取模板，再按固定摘要校验；缺失、不可读、损坏或摘要不符统一抛出「内置文件模板不可用，请重新安装 Puar」。写入发生在校验之后，测试覆盖空目录、坏数据和目标非法路径均无空文件或外部兜底。 |
| 排他创建与重名 | 通过 | 所有格式共用 `.withoutOverwriting`；仅 `CocoaError.fileWriteFileExists` 递增。并发用例保留既有文件并生成「未命名 2」至「未命名 5」，无覆盖。 |
| 编码拆分 | 通过 | 显式 `encode(to:)` 保留既有布尔与应用记录；`templates` 按原四项、`officeTemplates` 按 Office 三项拆分，均按枚举序输出，空数组也会写出。 |
| 旧配置兼容矩阵 | 通过 | 文件缺失走七格式全选；两个格式字段缺失/null 走七格式全选；旧字段显式为空不追加 Office；仅新字段时补原四项；原字段也接受已知 Office 后缀，Office 字段仅接受 Office 后缀；未知字符串忽略且读取不回写。布尔缺失/null 默认开启，显式 false 优先；应用缺失/null 取空数组。 |
| 错型与原件保护 | 通过 | 格式数组、元素、布尔和应用记录错型继续抛出；坏 JSON 不被默认值覆盖。设置修改每次重读，失败时不写盘并保留错误/原件，重试后可恢复。 |
| 菜单显隐条件 | 通过 | `FinderMenu.make` 整个应用区条件为 `enabled && openWith && showOpenWithInMenu`，隐藏全部一级固定项、独立入口、二级子菜单、未固定应用和「其他软件…」；其他菜单照常生成。 |
| 命令允许条件 | 通过 | `FinderCommand.allowed(in:)` 只按 `enabled && openWith` 与应用 ID 校验，不读取菜单显隐字段；隐藏时有效命令仍可完成，应用列表与固定状态不变。 |
| 设置控件与文案 | 通过 | 独立子开关标题与说明准确；总开关或功能开关关闭时置灰并保留值。常用软件页分别显示「指定软件打开已关闭」或「已从右键菜单隐藏」，提供对应恢复入口，恢复只改对应布尔。 |
| 七格式设置与搜索 | 通过 | 设置页按 `allCases` 渲染七种格式；`Word/Excel/PPT`、三后缀、右键显隐和 Finder 相关关键词均能命中 Finder 设置页。测试覆盖桌面 620 与紧凑 480 两种宽度、多个禁用/隐藏场景，横向无溢出。 |
| A 档红线 | 通过 | 差异边界、提交身份、全树扫描、模板 XML 内容、源码 ZIP 与发布装配核验均通过；报告自身不引入敏感信息。 |

## 裁决与发现

**PASS。** 未发现 `P0` 阻断缺陷或新增业务回归；机器校验、冻结契约、跨文件调用点、OOXML 独立解析和源码/装配核验全部通过。

| 级别 | 明细 |
| --- | --- |
| `P0` | 无。 |
| `P1-1` | 尚未在本轮提供签名包内 Microsoft Office/WPS 双端打开和真实 Finder 右键证据；逻辑与结构验收已通过，合入/发版前仍须按 T3 终审门禁补齐实机与视觉证据。 |
| `P1-2` | `stage_release.py` 当前用目录复制方式带上三份模板，候选树中目录恰好只含三文件，因此本次无泄漏；建议改为固定三文件白名单复制，避免后续临时文件被意外组包，并可同步校验固定 SHA-256。 |

## 教训建议

1. OOXML 关系图校验应将根关系文件与包内部件的关系源分开建模，并把 `.rels` 部件从业务闭合集合中排除，避免把解析器建模错误误判为模板缺陷。
2. Office 模板验收应同时保留生成器字节确定性、独立 ZIP/XML 解析、Swift 固定摘要和签名包 Office/WPS 双端证据；前三项不能替代最后的人类应用兼容性验收。
3. 发布资源复制建议使用固定文件清单和摘要门禁，目录级复制在当前候选可用，但长期不如白名单防呆。

---

# 截图与贴图独立增量盲审报告

## 评审元信息

| 项目 | 结果 |
| --- | --- |
| 模块 | 第 3 模块 · 截图与贴图 |
| 评审类型 | 独立增量盲审 |
| 档位 / 风险档 | T3 重 · A 档（公网 / 开源发布） |
| 对比基线 | `8e327f0`（模块 2 盲审合入头） |
| 送审提交 | `feat/three-modules-enhancement` @ `d1a2edb` |
| 实际评审分支 | `zulinliu/qa-capture` |
| 评审人 | `codex`〔测试经理〕 |
| 评审日期 | 2026-12-25 |
| 裁决 | **REVISE** |

本报告以完整检出代码树、冻结契约、`8e327f0..d1a2edb` 差异和实际命令输出为依据，不引用开发者自评或聊天记录。提交身份只记录核验结论，不复述完整邮箱；报告不写入密钥、令牌、真实用户目录、内网标识或私有模型配置。

## 机器校验

| 核验项 | 退出码 | 实测结果 |
| --- | ---: | --- |
| `git diff --stat 8e327f0..d1a2edb` | 0 | 16 个文件，773 行新增、28 行删除；变更限于截图偏好、区域选择器、贴图焦点/Esc、贴图编辑器 Esc、双入口设置页和对应测试。无窗口逻辑、Finder、`README.md` 或既有 `script/` 变更。 |
| `git log --format='%h %ae %ce %s' 8e327f0..d1a2edb` | 0 | 2 个提交的作者与提交者一致，均使用 GitHub 数字编号型对外匿名 `noreply` 身份；提交消息无敏感命中。 |
| `./scripts/validate.sh` | 0 | 工作树初筛通过：文本 2601、二进制仅计数 113、OOXML 3、已有指纹文件 27；123 个 Swift 文件注释检查通过；两次构建通过；默认定向测试 19 项、0 跳过、0 失败。 |
| `./scripts/validate.sh --scan` | 0 | 工作树初筛通过，计数与默认校验一致；扫描器明确提示发布产物净室复核另行执行。 |
| `swift test --filter`（8 个指定测试类） | 0 | 执行 43 项、通过 38 项、按环境门禁跳过 5 项、0 失败。首次把逗号分隔类名传给单个过滤器时 SwiftPM 无匹配；改为逐类传入后得到上述有效结果。 |
| `script/verify_capture_app.sh` 只读与安全编译检查 | 1 | `bash -n` 退出 0，脚本声明的输入文件均存在；按脚本第 22–23 行展开同一源清单执行 `-typecheck` 退出 1，首个错误是 `SafeDrawingFont` 不在作用域。未运行需要 GUI 的后半段。 |
| `git status --short` | 0 | 报告提交前无业务源码改动。 |

### 指定测试结果

| 测试类 | 执行 | 通过 | 跳过 | 失败 | 结论 |
| --- | ---: | ---: | ---: | ---: | --- |
| `CapturePreferencesTests` | 4 | 4 | 0 | 0 | 通过。 |
| `CaptureDefaultBoxTests` | 6 | 6 | 0 | 0 | 通过。 |
| `CaptureRoundTwoTests` | 9 | 7 | 2 | 0 | 通过；两个独占桌面窗口用例按显式前提跳过。 |
| `PinWindowTests` | 9 | 8 | 1 | 0 | 通过；边缘恢复的跨窗口鼠标用例按显式前提跳过。 |
| `RegionToolbarTests` | 4 | 4 | 0 | 0 | 通过。 |
| `WorkspaceNavigationTests` | 5 | 5 | 0 | 0 | 通过。 |
| `ShellHostTests` | 5 | 4 | 1 | 0 | 通过；本机可见菜单用例要求显式实机开关。 |
| `DesignShowcaseSnapshotTests` | 1 | 0 | 1 | 0 | 通过；未提供设计审计输出目录时跳过截图。 |
| 汇总 | 43 | 38 | 5 | 0 | 无失败。 |

5 个跳过项分别为两个独占桌面测试窗口用例、边缘贴图恢复用例、本机可见菜单实机开关用例和设计审计输出目录缺失用例。跳过原因与代码中的显式环境门禁一致，不属于静默失败；对应实机、多屏和视觉验收仍列入终审门禁。

### 独立宿主依赖判定

| 项目 | 实测依据 | 结论 |
| --- | --- | --- |
| 脚本语法与输入存在性 | `bash -n script/verify_capture_app.sh` 退出 0；逐项检查脚本展开的 App、AI、Capture 和 fixture 输入均存在。 | 语法与文件引用不缺失。 |
| 安全编译检查 | 使用与脚本完全相同的源清单执行 `xcrun swiftc ... -typecheck`，未生成产物；退出 1，`MenuBarIcon.swift` 中 `SafeDrawingFont` 不在作用域。定义存在于 `Sources/Shoubian/App/SafeDrawingFont.swift`，但脚本源清单未包含该文件。 | 独立宿主编译依赖不完整。 |
| 基线归属 | `script/verify_capture_app.sh` 在 `8e327f0..d1a2edb` 中无差异；基线脚本同样未包含 `SafeDrawingFont.swift`。 | 既有缺口，非本候选新增回归。 |
| 后续依赖诊断 | 只在临时命令中补入 `SafeDrawingFont.swift` 后继续 typecheck，又暴露 Capture 依赖的 `MemoryRelief` 不在作用域；该符号定义于共享 `AppLog.swift`。继续诊断还发现 Clipboard 滚动辅助依赖也未列入脚本清单。这说明缺口不止一处，但本次不修改脚本或业务源码。 | 阻断截图宿主 GUI 门禁。 |

## 契约核验

| 契约点 | 实测结论 | 客观依据 |
| --- | --- | --- |
| 偏好键与严格 Bool 读取 | 通过 | `CapturePreferences.defaultBoxKey == "capture.defaultBox"`；读取注入的 `UserDefaults`，只接受 Core Foundation Boolean 类型，缺失、字符串、数组、字典、整数和浮点均回退 `true`；显式 `true/false` 正常生效。 |
| 恢复默认 | 通过 | `AppDelegate.reset()` 精确移除 `capture.defaultBox`；既有窗口重置、快捷键恢复和其他偏好移除路径保持不变。 |
| 独立设置页 | 通过 | `PreferencePage.capture` 原值为「截图」，加入 `.features`，图标为 `viewfinder`，关键词为「截图 矩形 标注」；内容分支渲染共用设置行。 |
| 双入口同源 | 通过 | `WorkspaceCapture` 在区域截图卡与屏幕贴图列表之间插入同一 `CaptureDefaultBoxRow`；两个入口都通过 `@AppStorage(CapturePreferences.defaultBoxKey)` 绑定，初值 `true`，无第二份持久化缓存。窗口区和 Finder 区差异未受影响。 |
| 命令面板自动枚举 | 通过 | `WorkspaceCommand.settingsPages` 继续由 `PreferencePage.allCases` 映射，新增页自动收录；搜索测试覆盖「截图」「矩形」「标注」。 |
| 读取时机与选区标志 | 通过 | `RegionSelector` 注入 `defaults: UserDefaults = .standard`；只有非 `direct` 的有效选区在首次 `mouseUp` 后、`showToolbar()` 前读取；`appliedDefaultTool` 按选区维护，`resetSelection()` 清零。无效选区不置位，直接模式不读取。 |
| 默认激活状态 | 通过 | 首次开启 `.box` 时新建画布为零笔画、零撤销、无待放弃标记；空画布导出保留原像素；缺快照时保持无画布工具栏，后续手动点击矩形仍可重试。 |
| 共用激活路径 | 通过 | `activateTool(_:) -> Bool` 统一创建/复用画布、设置快照、frame、层次、编辑回调、finishText、工具和 first responder；手动工具按钮共用该路径，`showToolbar()` 只排版并刷新高亮。 |
| 保留选区与工具行为 | 通过 | 拖动重裁、方向键微调、断屏重排、手动工具切换和 `marksChanged()` 均不清空工具或撤销状态；重新框选后才按最新偏好初始化。缩放手柄命中和 `recrop` 保留。 |
| 关闭资源与画布状态 | 通过 | `resetSelection()` 移除画布并置空；`releaseCaptureCallbacks()` 也置空画布并释放回调。关闭后再次框选不保留旧工具状态。 |
| 新贴图焦点 | 通过 | `PinCollection.add` 在注册回调、追加并 `reveal()` 后，仅对新贴图调用 `makeKey()` 和 `makeFirstResponder(surface)`；普通 `reveal()` 只前置窗口，实测不改变当前 key window。 |
| 贴图 Esc 路由 | 通过 | `PinPanel.handlePlainEscape` 统一判定裸 Esc、事件窗口归属、`isKeyWindow`、`NSApp.keyWindow === window`、可见、无 sheet 和无菜单跟踪；非重复键只调用一次 `requestClose()`，重复键消费但不关闭。`PinSurface.keyDown` 复用同一仲裁。 |
| 贴图关闭保护与菜单 | 通过 | `.nonactivatingPanel`、多空间行为、写入/sheet 保护、草稿流程和 `windowWillClose` 清理保留；菜单关闭项保留 `⌘W` 并提示 Esc，`⇧⌘W` 经 `confirmCloseAll(from:)`，无 Esc 与菜单双响应。 |
| 编辑器按钮与事件入口 | 通过 | 取消按钮未绑定 Esc；`PinEditorPanel.performKeyEquivalent`、`keyDown` 和 `cancelOperation` 共用 `onEscape` 仲裁，忽略重复键，一次按键只前进一步。 |
| 编辑器五级优先级 | 通过 | 顺序为 sheet → 有 marked text 的文本系统 → 文字编辑完成回画布 → 自动打码取消 → 无修改直接关闭/有修改弹出放弃确认。确认选择继续编辑时窗口与原贴图保留，选择放弃才关闭。 |
| A 档红线 | 通过 | 默认与独立扫描无新增密钥、令牌、邮箱、用户目录、内网标识或私有模型配置命中；提交身份为匿名 noreply；报告未引入敏感信息。 |

## 跨文件核验

1. `CapturePreferences`、`CaptureSettings`、`RegionSelector`、`WorkspaceCapture`、`SettingsView`、`AppDelegate.reset()` 与测试调用点已对照完整检出树核验；偏好没有孤立读取或第二份缓存。
2. `PreferencePage.capture` 通过 `allCases` 自动进入命令面板；`WorkspaceCapture` 只调整截图页内部布局，不触碰窗口或 Finder 页面。
3. `PinCollection.add`、`PinPanel`、`PinSurface`、`PinnedImage` 菜单与关闭保护在同一 key-window 目标上闭环；没有按数组末项或鼠标屏幕选目标。
4. `PinEditorPanel` 和 `PinEditor.handleEscape()` 的三个入口指向同一状态机；`PinEditor` 初始化不读取 `capture.defaultBox`，其画布继续默认矩形。

## 裁决与发现

**REVISE。** 模块业务契约和自动化回归未发现阻断缺陷；但独立截图宿主脚本无法完成编译，因此按 A 档门禁不能宣称截图 GUI 验收依赖完整。该缺口在基线已存在，仍需开发者修复并重跑宿主编译与 GUI 验收后复审。

| 级别 | 明细 |
| --- | --- |
| `P0-1` | `script/verify_capture_app.sh` 的独立宿主编译清单不完整：缺少 `SafeDrawingFont.swift` 时安全 typecheck 退出 1；继续诊断还暴露 `MemoryRelief` 等共享依赖未列入清单。该脚本无差异且基线已缺失，因此属既有缺口，但会阻断截图 GUI 门禁，必须在合入/发版前修复。 |
| `P1-1` | 5 项环境门禁用例跳过：独占桌面窗口、多屏边缘恢复、本机可见菜单和设计审计截图。合入/发版前必须按契约补跑对应实机、多屏和视觉证据。 |
| `P1-2` | `verify_capture_app.sh` 后半段包含签名、AX、保存面板和批量关闭验收；因编译前置失败本轮未执行。修复依赖后必须从编译开始完整运行并保留输出。 |

## 教训建议

1. 独立宿主编译脚本应从共享符号定义生成或显式声明最小依赖白名单；每次 Capture 或共享 UI 依赖变更后至少执行一次 `-typecheck`，避免 SwiftPM 全量构建掩盖宿主清单缺口。
2. 既有脚本失败也要按门禁分级记录；不能因候选差异未触碰脚本就把最终 GUI 门禁降级为可选。
3. 环境跳过项应在本模块评审报告中逐项列出用途和补验条件，便于终审把逻辑通过、实机证据和视觉验收分开闭环。
