# v1.9.4（Build 35）定音独立盲审报告

## 结论

**PASS。**

本报告基于完整检出树、`f4ae58f..HEAD` 完整差异和提交历史，在独立 QA 工作区复核定音状态机、系统输入写入、监听生命周期、入口接线、界面文案、快捷键顺位、版本变更和 A 档发布红线。盲审未修改业务源码；新增文件为 `Tests/ShoubianTests/MicPinQATests.swift`，沉淀三项独立边界测试：不合格设备枚举、隔离偏好类型与重置、守卫关闭后的用户输入保护。原始输出按本轮产物目录 `puar-qa-mic-pin/logs/` 保留。

## 机器校验

| 命令 | 退出码 | 通过 / 跳过 / 失败 | 结果 |
| --- | ---: | ---: | --- |
| `./scripts/validate.sh --scan` | 0 | — / — / 0 | 文本 2627、二进制仅计数 113、OOXML 3、已有指纹文件 27；零未核准命中。 |
| `./scripts/validate.sh` | 0 | 19 / 0 / 0 | 初筛、双语注释、构建与快速组通过。 |
| `swift test --filter MicPin` | 0 | 34 / 0 / 0 | 核心 25、界面 6、独立 QA 3；全部通过，零跳过。 |
| `swift test --filter 'WorkspaceTests|ProxyAndShortcutTests|WindowShortcutTests|WorkspaceNavigationTests|KeepAwakeUITests|DesignShowcaseSnapshotTests'` | 0 | 27 / 1 / 0 | 唯一跳过是 `DesignShowcaseSnapshotTests.testExportDesignShowcase`，原因未设置 `SHOUBIAN_DESIGN_AUDIT_DIR`；另按契约提示需仓外双宽快照复核。 |
| `./scripts/validate.sh --full` | 1 | 540 / 37 / 2 | 7 次断言失败全部落在两个既有基线用例；无构建失败、无新增失败、无关联用例跳过。 |
| `git diff --check f4ae58f..HEAD` | 0 | — / — / 0 | 送审差异无空白错误。 |
| `git diff --check` | 0 | — / — / 0 | 含 QA 报告与新增测试的工作树无空白错误。 |

`swift test --filter MicPin` 中独立补测为 `MicPinQATests.testUnsafeUIDBlankNamesAndIneligibleDevicesNeverBecomeTargets`、`testSelectionPersistsOnlyTypedContractKeysAndResetClearsThem` 和 `testGuardOffKeepsUserInputAndReenableIgnoresOfflineSubstitute`。三者只使用内存假 HAL 和独立 `UserDefaults` 域，未触碰真实音频设备。

### `--full` 与 `f4ae58f` 同环境逐用例对比

| 项目 | `f4ae58f` 基线 | 当前候选 | 对比结论 |
| --- | ---: | ---: | --- |
| 用例总数 | 506 | 540 | 新增定音核心、界面和独立 QA 共 34 项。 |
| 跳过 | 37 | 37 | 跳过清单与原因一一对应，新增 34 项零跳过。 |
| 失败用例 | 2 | 2 | 均为 `RecordingLayoutTests.testLargeSelectionKeepsStartAndCancelReachableOverFloatingWindows` 与 `Wave4QualityAndIntegrationTests.testReadingViewPreservesCodeWhitespaceAndAlignsMarkdownColumns`。 |
| 断言失败事件 | 7 | 7 | 位置、触发方式与失败原因逐项相同；无新增用例、行号或原因。 |

既有失败明细：

1. `Tests/ShoubianTests/RecordingLayoutTests.swift:64` 同一用例重复 5 次窗口层级断言失败。基线实际顶层编号 2613、候选 2877，面板自身编号随进程历史窗口总量顺移；按钮坐标仍为 `(908.499999575, 102.49999994166666)` 与 `(927.0, 204.0)`，面板仍为 `(518.0, 66.0, 434.0, 165.0)`。这是既有宿主窗口层级隔离问题，不是定音增量回归。
2. `Tests/ShoubianTests/Wave4QualityAndIntegrationTests.swift:415` 与 `:417` 同一用例分别报代码空白缺失和表格文字「一左」未显示；两轮文本与原因完全一致。

## A 档审查与跨文件核验

- **范围边界**：`Recording/`、`PermissionOnboardingView.swift`、`PuarHelper`、`README.md`、立项单均为零差异；`NSMicrophoneUsageDescription` 仅作为新增契约文档中的范围外名词出现，源权限声明无差异。`Resources/Info.plist` 的 unified zero-context diff 只改 `CFBundleShortVersionString`（`1.9.4`）和 `CFBundleVersion`（`35`）。
- **快捷键顺位**：`Sources/Shoubian/App/Shortcuts.swift:6-10` 把 17 个旧工具、19 个窗口动作、`.micPin` 固定拼接，`Sources/Shoubian/App/Shortcuts.swift:185-193` 继续按 `allCases` 位置映射 Carbon ID。独立测试确认旧 ID 1–36 不变、定音为 37、注册与分派一一对应。`Sources/Shoubian/App/Shortcuts.swift:208-215` 对定音长按去重并在抬起复位，`Sources/Shoubian/App/Shortcuts.swift:287-291` 主动恢复默认会移除持久记录；默认 `initial` 仍为空。
- **控制器与并发**：`Sources/Shoubian/MicPin/MicPin.swift:122-135` 只载入有效 UID、名称和布尔开关；`154-178` 的选择与开关联动、`203-219` 的取消/持久化、`221-240` 的代次失效与监听清理符合契约。`242-280` 合并 0.1 秒去抖并保持一轮写入；`287-324` 提供 0.3/1/3 秒监听退避、设备换代重读和重复 UID 拒写；`326-353` 区分刷新、事件和强制复核；`356-420` 实现按有效身份记录的 10 秒滑窗、第 4 次暂停、三写预算、部分失败读回和目标重连恢复；`423-463` 完成 0.1/0.2 秒读回、0.3/1 秒写入退避与取消检查；`466-483` 只发布可信快照，读错时不清空离线目标。退出路径在 `Sources/Shoubian/App/AppDelegate.swift:940` 优先调用 `shutdown()`，唤醒复核、模块启停、重置和入口接线分别见 `391-407`、`410-435`、`453-467`、`828-845`。
- **HAL 与依赖**：`Package.swift:10-15` 无外部 package 依赖；音频导入限于系统 `CoreAudio` 与 `AudioToolbox`。`Sources/Shoubian/MicPin/CoreAudioMicPinHAL.swift:24-42` 写前复查唯一 UID、最新 ID、可选性与属性可写；`112-143` 成对注册、整对回滚、注销失败保留句柄并阻断重复注册；`159-178` 稳定读取 UID、名称、传输类型、输入通道、存活和可作默认属性，枚举首尾一致性失败即读失败；`198-210` 校验可变 `AudioBufferList` 尺寸并求和多缓冲。回退候选只接受 `kAudioDeviceTransportTypeBuiltIn`，纯输出、HDMI、零输入、失活、不可设默认、空/空白 UID 和重复 UID 均不能成为目标。
- **输入与隐私**：设备名称经 `Sources/Shoubian/MicPin/MicPinHAL.swift:33-36` 过滤控制字符、空名称回退为产品文案；UID 只用 UTF-8 精确匹配，不进入日志或网络路径。全仓扫描无新增凭据、私钥、邮箱、本机用户路径、内网地址或内网主机；设备名称和 UID 只存在于本地选择、展示与隔离偏好。系统默认输入写入仅发生在 GUI 主进程的属性设置，无录音流、无录音权限请求、无外部依赖。
- **开源参考**：`docs/changes/003-mic-pin.md:53` 声明借鉴 MIT 项目的标识、事件合并与读回思路并独立实现。`Sources/` 内未发现该项目名称、专有源码、版权头或许可文本；`Package.swift` 未新增第三方依赖，因此无需额外许可文件。
- **UI 与文案**：`Sources/Shoubian/App/MicPinPresentation.swift:14-130` 的阶段、徽标、离线行、目标/当前标签和辅助功能文案与契约一致；`139-177` 工作台、`280-335` 设置页、`420-556` 设备列表均使用自绘卡片、文字标签、勾标和胶囊控件，无原生灰底默认 `Picker`，无音频协议、错误码或系统限制小字。`Sources/Shoubian/App/MenuContent.swift:71-74`、`248-302`、`1019-1097` 确认菜单唯一入口、独立行、高度响应和状态文案；`Sources/Shoubian/App/WorkspaceHome.swift:14-17`、`327-425` 确认首页独立行和详情；`Sources/Shoubian/App/WorkspaceCommandPalette.swift:10-13`、`80-84`、`120-125`、`150-176` 确认执行项位于设置前、关键词命中、停用只过滤执行项。工作台与设置打开时只调用只读 `refreshDevices()`，无切换副作用。

## P0 / P1

**P0：0 项。**

以下 P1 不阻断本次增量：

| 编号 | 发现 | 建议 |
| --- | --- | --- |
| `P1-1` | `docs/STATUS.md:23` 将 v1.9.3 近轮全量失败写成「2 个用例共 3 次断言失败」，但本机 `f4ae58f` 复验记录为同一 2 个用例、7 次断言失败；同页 `docs/STATUS.md:28` 已记录更早轮次的 7 次。失败用例、行号与原因无漂移，仅事件频次描述与当前同环境基线不一致。 | 合入后由状态维护者把该行基线频次改为 7，并注明记录轮次；避免后续盲审把同一既有波动误判为新增回归。 |

## 教训与后续复核要点

1. 全量基线应同时记录“失败用例数”和“断言事件数”，并在同一次环境复验中保留窗口编号变化；只凭频次或事件数比较会把宿主隔离波动误读为回归。
2. 发布净室仍未在本轮提供仓外受限词表、签名包解包与重建产物；`--scan` 通过只代表仓库文本初筛，不能替代 A 档发布净室验收。
3. 合入后仍需老板完成隔离 arm64 候选、双宽视觉、蓝牙抢麦、外接拔插、睡眠唤醒、关闭/停用/退出后的手动输入保留和权限弹窗实测。
