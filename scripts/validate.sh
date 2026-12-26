#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
    echo 'Usage: ./scripts/validate.sh [--quick|--scan|--full|--gui|--help]'
}

if (( $# > 1 )); then usage >&2; exit 2; fi
mode=--quick
if (( $# == 1 )); then mode="$1"; fi
case "$mode" in
    --quick|--scan|--full|--gui) ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

# 扫描工作树，包括未忽略的新文件。仅报告相对位置和规则。
python3 - <<'PY'
import hashlib
import os
from pathlib import Path
import re
import subprocess
from xml.etree import ElementTree as ET
from zipfile import ZipFile, BadZipFile, ZIP_STORED

rules = {
    'private-key': r'-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----',
    'token': r'\b(?:sk-[a-z0-9_-]{16,}|gh[pousr]_[a-z0-9_]{20,}|github_pat_[a-z0-9_]{20,}|'
             r'(?:AKIA|ASIA)[A-Z0-9]{16}|AIza[\w-]{35}|xox[baprs]-[\w-]{10,}|'
             r'eyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]{8,}|Bearer\s+[\w.+/=-]{12,})',
    'credential': r'''\b(?:[\w-]+[_-])?(?:api[_-]?key|access[_-]?key|password|passwd|(?:client[_-]?)?secret|(?:access[_-]?)?token)'''
                  r'''["']?\s*[:=]\s*["']?[a-z0-9+/_=-]{12,}''',
    'email': r'(?<![\w.+-])[a-z0-9._%+-]{1,64}@(?![123]x\.png\b)'
             r'(?:[a-z0-9-]+\.)+[a-z]{2,}(?![\w-])',
    'home-path': r'/(?:Users|home)/|[a-z]:[\\/]+Users[\\/]+',
    'private-address': r'(?<![\d.])(?:10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])|192\.168)\.\d{1,3}\.\d{1,3}(?![\d.])',
    'private-host': r'(?<![\w.])(?:[a-z0-9-]+\.)+(?:corp|internal|intranet|lan|local)(?![\w.(])',
    'model': r'''\b(?:private|custom|deployment)[_-]?model(?:[_-]?(?:id|name))?["']?\s*[:=]\s*["']?[\w.-]{3,}''',
}
patterns = {name: re.compile(pattern, re.I | re.ASCII) for name, pattern in rules.items()}
terms = os.getenv('PUAR_SCAN_TERMS_FILE')
if terms:
    words = [s.strip() for s in Path(terms).read_text(encoding='utf-8').splitlines() if s.strip()]
    if not words:
        raise SystemExit('Empty scan term list')
    patterns['restricted-name'] = re.compile('|'.join(map(re.escape, words)), re.I)

failures = []
findings = {}

def scan(name, text):
    for number, line in enumerate(text.splitlines(), 1):
        for rule, pattern in patterns.items():
            if pattern.search(line):
                findings.setdefault(name, []).append((number, rule, line))

root_dir = Path.cwd()

def check_link(path, name):
    # 只检查链接文本和目标位置，不打开目标。先判定边界，再检查仓内目标的可读性。
    try:
        scan(name, os.readlink(path))
        target = path.resolve(strict=False)
        if not target.is_relative_to(root_dir):
            failures.append((name, 0, '符号链接越出仓库，已拦截，未读取目标内容'))
        elif not os.access(target, os.R_OK):
            failures.append((name, 0, '符号链接目标不存在或不可读，已拦截'))
    except (OSError, RuntimeError):
        failures.append((name, 0, '符号链接无法解析，已拦截'))

# 只在内存中读约定部件。拒绝额外属性、外部目标与非确定时间。
parts = {
    '.docx': {'word/document.xml'},
    '.xlsx': {'xl/workbook.xml', 'xl/_rels/workbook.xml.rels', 'xl/worksheets/sheet1.xml'},
    '.pptx': {'ppt/presentation.xml', 'ppt/_rels/presentation.xml.rels', 'ppt/theme/theme1.xml',
              'ppt/slides/slide1.xml', 'ppt/slides/_rels/slide1.xml.rels',
              'ppt/slideLayouts/slideLayout1.xml', 'ppt/slideLayouts/_rels/slideLayout1.xml.rels',
              'ppt/slideMasters/slideMaster1.xml', 'ppt/slideMasters/_rels/slideMaster1.xml.rels'},
}

def check_template(path, name):
    expected = parts[path.suffix.lower()] | {'[Content_Types].xml', '_rels/.rels'}
    with ZipFile(path) as archive:
        if archive.comment or archive.namelist() != sorted(expected):
            raise ValueError('parts')
        for entry in archive.infolist():
            if (entry.comment or entry.extra or entry.date_time != (1980, 1, 1, 0, 0, 0)
                    or entry.external_attr >> 16 != 0o100644 or entry.orig_filename != entry.filename
                    or entry.compress_type != ZIP_STORED or entry.flag_bits or entry.file_size > 262144):
                raise ValueError('metadata')
            part = name + '!' + entry.filename
            xml = archive.read(entry).decode('utf-8')
            if '\r' in xml:
                failures.append((part, 0, 'OOXML 部件含 CR，换行仅允许 LF'))
            if '<!' in xml or '<?' in xml.lstrip().removeprefix('<?xml '):
                raise ValueError('XML declaration')
            root = ET.fromstring(xml)
            for node in root.iter():
                if node.get('TargetMode') or re.search(r'[:\\]|^/', node.get('Target', '')):
                    raise ValueError('external target')
                if node.tag.rsplit('}', 1)[-1].lower() in {'creator', 'lastmodifiedby', 'company', 'author', 'created', 'modified'}:
                    raise ValueError('personal property')
            scan(part, xml)
            if '&#' in xml:
                scan(part, ET.tostring(root, encoding='unicode'))

paths = subprocess.check_output(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'])
text_count = binary_count = office_count = 0
for raw_path in sorted(set(paths.split(b'\0')) - {b''}):
    name = os.fsdecode(raw_path)
    path = Path(name)
    if any(pattern.search(name) for pattern in patterns.values()):
        failures.append(('[redacted]', 0, 'filename'))
        name = '[redacted]'
    # 已跟踪目录可能在工作树中被替换为链接。先从根向下检查，避免通过父目录读取外部文件。
    if any(parent.is_symlink() for parent in reversed(path.parents)):
        failures.append((name, 0, '父目录为符号链接，已拦截，未读取目标内容'))
    elif path.is_symlink():
        if path.suffix.lower() in parts:
            failures.append((name, 0, 'OOXML symlink'))
        check_link(path, name)
    elif path.suffix.lower() in parts:
        office_count += 1
        try:
            check_template(path, name)
        except (BadZipFile, ValueError, ET.ParseError, RuntimeError):
            failures.append((name, 0, 'OOXML'))
    else:
        data = path.read_bytes()
        if path.suffix.lower() in {'.png', '.icns', '.car', '.gz'} and b'\0' in data:
            binary_count += 1
            continue
        encoding = 'utf-16' if data.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8'
        scan(name, data.decode(encoding, errors='replace'))
        text_count += 1

# 每个指纹仅覆盖已核对的匹配行（路由规则、合成样例及代码标识符）。任何新命中均须复核。
reviewed = {
    'Sources/Shoubian/App/MenuRelayDashboard.swift': '1cc60db2af457725d9c363bb57d1a428b3ac633fe0774eff01f872b446b30e16',
    'Sources/Shoubian/Organizer/OrganizerUI.swift': '16a5ecadd040711306750094face3cb6fc0245d7dc9b4eae499a1fe7cf9070df',
    'Sources/Shoubian/Proxy/ProxyController.swift': 'c2a14a7203f0d8ae05101a463af7b2fcbd7b6dbead1d11e82c53d94587379526',
    'Sources/Shoubian/Proxy/RelayChinaCommonRules.swift': '6ce20547fb8754b54b896aabb0f49d13652bb1b766ecf38c86c91cc22616399b',
    'Sources/Shoubian/Proxy/RelayCore.swift': '4af13f4e76966b94604712517000688d9a74dab4c4403d6fa4d70bd889659d8f',
    'Sources/Shoubian/Proxy/RelayHelper.swift': 'c36eaa22d20310ef8ef53c6f5c79b74805c447f4ea08445e649024b71ccddcbb',
    'Sources/Shoubian/Proxy/RelayRulePreset.swift': '2cc7b51888e804a3fd783d25d955c34e61748a412bc4e55f765f7b58d68ade51',
    'Sources/Shoubian/Proxy/RelayView.swift': '3f3655e33380dc12a21733f380e0e161261adba817635df57d67131b43923216',
    'Sources/Shoubian/Transfer/TransferController.swift': 'b0aa6f925c9e8fbd6890e0a5c1f4ea3b5cf7c11eae4b8337f028a2f9fc0b788c',
    'Sources/Shoubian/Transfer/TransferNetwork.swift': '8172adc76858aa4b709484acd18d7d89ce8ceed5928e15437d53c27e9b9c52a8',
    'Tests/ShoubianTests/DeepSeekTranslationTests.swift': 'e30f497ca9b5bd0af5bfee2a3d323f521c9b4ac56ac83a55dedbd242a0eace0d',
    'Tests/ShoubianTests/ProxyAndShortcutTests.swift': 'e86ae6022bdd9f0bfa266be11827edbecb32a9fbeba4410e8dc9eb4ebcfaf549',
    'Tests/ShoubianTests/ProxyInteractionTests.swift': '4ab4f1a7fadbd081cd55047e16b60408654de3e5bffe4db0e18c5e4e022459df',
    'Tests/ShoubianTests/ProxyPreferencesTests.swift': '802c55362a1137799aefa8ab4de4e527cfbababab0bce49639f9c2183d1e524b',
    'Tests/ShoubianTests/ProxyReliabilityAndLogTests.swift': '91cb387b38b519e7664810cfa6db90c66ec8c5710fe92f7fd807c88bd5aaf635',
    'Tests/ShoubianTests/ProxyRoutingTests.swift': '428f1674dce4bc7519d1c093ebe255e26812a6dfc313c587a8ce84be1d1bbb00',
    'Tests/ShoubianTests/ProxyRuleArchiveTests.swift': 'c0dad7b57d69ff900b04df3d0c7633015cc27589b0a403e00336bfd3020acf8a',
    'Tests/ShoubianTests/ProxySubscriptionTests.swift': '837e6eb1a50f88e2bd459917eeaa8c7375421236631ceb0663ed2cd63e6c61d9',
    'Tests/ShoubianTests/ProxyTunTests.swift': '3a23ce0945c39a953ef87d222830f25c907fcd7dee32855a67c87b987735fe7b',
    'Tests/ShoubianTests/RegionToolbarTests.swift': 'c440c9f21e1966d40c20a89475aae04466aecd8e734640fb7f4a747a6c113d38',
    'Tests/ShoubianTests/ScreenshotWorkflowTests.swift': 'eb120f8d131c7201018cb82749cd965338b0ddcfb17a5a3b7665ad0073eba856',
    'Tests/ShoubianTests/TransferTests.swift': '257a1e101bb2476637882822923d04343501b142880ccc51124651565ff8dc4a',
    'Tests/ShoubianTests/WorkspaceFeatureTests.swift': '268669ddd1fe64a062b7ab38b383c37db4d0b874fbeb4d09e915a4ef2b14fea0',
    'mobile/lib/pages/connect_device_page.dart': '072abac3f61a3c9323219b95224d85b441543ab7affe9aeb243aa4b822c1b9e0',
    'mobile/test/transfer_client_test.dart': '42d599cd35aed6d79a5774e8e20a700b307bd46280d378e73a19be85a2d14e02',
    'mobile/test/transfer_page_test.dart': 'facb72146eee45f64c6c72fe68cc64851167030b23277d02adcc10779ef36c70',
    'mobile/test/transfer_safety_test.dart': '343c93a5e9297b578f7a90712906223a645563a26e5bd5e7831b048b242a7347',
}
for name, matches in findings.items():
    records = sorted(f'{rule}\0{line}\n' for _, rule, line in matches)
    digest = hashlib.sha256(''.join(records).encode()).hexdigest()
    if digest != reviewed.get(name):
        failures.extend((name, number, rule) for number, rule, _ in matches)
print(f'工作树初筛：文本 {text_count}，二进制仅计数 {binary_count}，OOXML {office_count}，已有指纹文件 {len(findings.keys() & reviewed.keys())}')
print('发布产物净室复核另行执行，需仓外受限词表与解包复核。')
for name, number, rule in failures:
    print(f'{name}:{number} [{rule}]')
if failures:
    raise SystemExit('工作树初筛失败')
print('工作树初筛通过')
PY

if [[ "$mode" == --scan ]]; then exit 0; fi
script/verify_swift_comments.sh Sources
swift build

# 快速组仅运行不依赖前台应用、辅助功能授权或签名包的用例。
quick=(
    'WindowManagementTests/test(MagnetKeyboardMap|UserBindingsWinOnUpgrade|TilesCoverOddSizedDisplayWithNegativeOrigin|DisplayTransferCenterRestoreAndEdges|RestoringWithMissingScreenKeepsWindowReachable)'
    'WindowLayoutGridTests/testAllLayoutsAreReachableByKeyboardAndSkipUnavailableRows'
    'CaptureTests/testReverseDragAndRetinaCropOnOffsetDisplays'
    'CaptureWindowSelectionTests/testExternalDisplayClipsAndConvertsQuartzBoundsInFrontToBackOrder'
    'FinderAssistantTests/test(ConcurrentNewFilesKeepExistingContentsAndProduceValidTemplates|RequestsAreSingleUseAndHonorLatestSettings)'
    'FinderSettingsTests'
    'WorkspaceNavigationTests/testQuickSetupRoutesWindowLayoutsWithoutAmbiguousTitles'
    'ProxyAndShortcutTests/testUniqueDefaultsAndKeyboardLabels'
)
if [[ "$mode" == --full ]]; then
    swift test
else
    filter=$(IFS='|'; echo "${quick[*]}")
    swift test --filter "$filter"
fi

if [[ "$mode" == --gui ]]; then
    if [[ ! -d dist/Puar.app || ! -f dist/Puar-macOS.zip ]]; then
        echo 'Build the signed candidate and ZIP first (script/build_and_run.sh --package).' >&2
        exit 1
    fi
    work="$(mktemp -d /private/tmp/shoubian-round2.XXXXXXXX)"
    trap 'rm -rf -- "$work"' EXIT
    # XCTest 会把因权限缺失而跳过的用例也计入成功退出。逐项检查通过记录。
    verify_host() {
        local test_name="$1"
        shift
        "$@" 2>&1 | tee "$work/host.log"
        if ! grep -Eq "Test Case .*${test_name}[^[:alnum:]_].* passed" "$work/host.log"; then
            echo "Missing passing test: $test_name" >&2
            exit 1
        fi
    }
    verify_host testApplyAcrossProcessesAndRestore script/verify_window_management.sh
    verify_host testSystemSaveAndBatchPinConfirmation script/verify_capture_app.sh "$work/capture"
    verify_host testSettingsAndMenuRoundTrip script/verify_settings_roundtrip.sh candidate "$work"
fi
