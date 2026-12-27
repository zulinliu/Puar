import AppKit
import Carbon

enum ToolAction: Hashable, CaseIterable, Identifiable {
    case menu, clipboard, capture, regionTranslation, regionOCR, translate, pins, todo, notes, recording, audioRecording, proxy, brightness, transfer, cleanMode, keepAwake
    case selectionTranslation, micPin, window(WindowCommand)
    private static let originalTools: [Self] = [.menu, .clipboard, .capture, .regionTranslation, .regionOCR, .selectionTranslation, .translate, .pins, .todo, .notes, .recording, .audioRecording, .proxy, .brightness, .transfer, .cleanMode, .keepAwake]
    static let tools = originalTools + [.micPin]
    // Carbon 按位置分配 ID。定音排在原工具与窗口动作之后，保留已有 ID。
    static let allCases = originalTools + WindowCommand.allCases.map(Self.window) + [.micPin]
    var rawValue: String {
        switch self {
        case .menu: return "menu"
        case .clipboard: return "clipboard"
        case .capture: return "capture"
        case .regionTranslation: return "regionTranslation"
        case .selectionTranslation: return "selectionTranslation"
        case .regionOCR: return "regionOCR"
        case .translate: return "translate"
        case .pins: return "pins"
        case .todo: return "todo"
        case .notes: return "notes"
        case .recording: return "recording"
        case .audioRecording: return "audioRecording"
        case .brightness: return "brightness"
        case .proxy: return "proxy"
        case .transfer: return "transfer"
        case .cleanMode: return "cleanMode"
        case .keepAwake: return "keepAwake"
        case .micPin: return "micPin"
        case .window(let command): return "window." + command.rawValue
        }
    }
    var id: Self { self }
    var title: String {
        switch self {
        case .brightness: return "显示器亮度"
        case .window(let command): return command.title
        case .cleanMode: return "清洁模式"
        case .keepAwake: return "阻止休眠"
        case .micPin: return "定音"
        case .regionOCR: return "截图取字"
        case .selectionTranslation: return "划词翻译"
        case .menu: return "打开 Puar"; case .clipboard: return "快捷剪贴板"; case .capture: return "区域截图"
        case .regionTranslation: return "截图翻译"; case .translate: return "剪贴板翻译"; case .pins: return "屏幕贴图"
        case .todo: return "待办"; case .notes: return "笔记"; case .recording: return "录屏"; case .audioRecording: return "录音"; case .proxy: return "网络代理"; case .transfer: return "局域网快传"
        }
    }
    var symbol: String {
        switch self {
        case .brightness: return "sun.max"
        case .micPin: return "mic"
        case .window: return "rectangle.split.2x1"
        case .menu: return "sidebar.left"; case .clipboard: return "list.clipboard"; case .capture: return "viewfinder"
        case .regionTranslation: return "translate"
        case .selectionTranslation: return "text.cursor"
        case .regionOCR: return "text.viewfinder"
        case .translate: return "character.book.closed"; case .pins: return "pin"
        case .todo: return "checklist"; case .notes: return "note.text"; case .recording: return "video"; case .audioRecording: return "waveform"; case .proxy: return "network"; case .transfer: return "iphone.radiowaves.left.and.right"; case .cleanMode: return "keyboard"; case .keepAwake: return "cup.and.saucer"
        }
    }
    var module: String {
        switch self {
        case .brightness: return "显示器亮度"
        case .window: return "窗口管理"
        case .cleanMode: return "清洁模式"
        case .keepAwake: return "阻止休眠"
        case .micPin: return "定音"
        case .menu: return "通用"; case .clipboard: return "快捷剪贴板"
        case .capture, .regionOCR, .pins: return "截图与贴图"
        case .regionTranslation, .selectionTranslation, .translate: return "本机翻译"; case .todo,.notes: return "待办与笔记"; case .recording,.audioRecording: return "录屏与录音"; case .proxy: return "网络代理"; case .transfer: return "局域网快传"
        }
    }
    var initial: KeyChord? {
        // 默认仅绑定「区域截图」与「划词翻译」，避免占用过多组合键；其余功能由用户按需配置。
        switch self {
        case .capture:
            return KeyChord(code: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | optionKey), label: "A")
        case .selectionTranslation:
            return KeyChord(code: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey), label: "S")
        default:
            return nil
        }
    }
}
struct KeyChord: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let label: String
    func sameBinding(_ other: KeyChord) -> Bool { code == other.code && modifiers == other.modifiers }
    var display: String {
        [(controlKey,"⌃"),(optionKey,"⌥"),(shiftKey,"⇧"),(cmdKey,"⌘")].filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + label
    }
    init(code: UInt32, modifiers: UInt32, label: String) { self.code = code; self.modifiers = modifiers; self.label = label }
    init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        guard mask != 0 else { return nil }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        let raw = event.characters(byApplyingModifiers: []) ?? ""
        let names: [UInt16:String] = [49:"空格",36:"↩",48:"⇥",51:"⌫",123:"←",124:"→",125:"↓",126:"↑"]
        guard let text = names[event.keyCode] ?? (raw.isEmpty ? nil : raw.uppercased()) else { return nil }
        self.init(code: UInt32(event.keyCode), modifiers: mask, label: text)
    }
}

@MainActor
final class Shortcuts: ObservableObject {
    @Published private(set) var chords: [ToolAction:KeyChord] = [:]
    @Published var errors: [ToolAction:String] = [:]
    var invoke: ((ToolAction) -> Void)?
    var recordBinding: ((KeyChord) -> Void)?
    func pressed(_ action: ToolAction) {
        if let recordBinding, let chord = chords[action] { recordBinding(chord) }
        else { invoke?(action) }
    }
    private var pressedToggleActions = Set<ToolAction>()
    private(set) weak var trackingMenu: NSMenu?
    private var trackingTimer: Timer?
    private var trackingObservers: [NSObjectProtocol] = []

    // AppKit 跟踪菜单时会延后分派 Carbon 快捷键。只在此期间取出热键事件，
    // 交回原注册目标处理，普通输入、菜单导航和快捷键录制仍沿用原路径。
    func observeMenus() {
        guard trackingObservers.isEmpty else { return }
        let center = NotificationCenter.default
        trackingObservers.append(center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let menu = note.object as? NSMenu, self.trackingMenu == nil else { return }
                self.trackingMenu = menu
                self.trackingTimer?.invalidate()
                let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.drainMenuHotKeys() }
                }
                self.trackingTimer = timer
                RunLoop.main.add(timer, forMode: .eventTracking)
            }
        })
        trackingObservers.append(center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let menu = note.object as? NSMenu, menu === self.trackingMenu else { return }
                self.endTracking()
            }
        })
    }

    private func endTracking() {
        trackingMenu = nil
        trackingTimer?.invalidate()
        trackingTimer = nil
    }

    private func drainMenuHotKeys() {
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        var event: EventRef?
        guard ReceiveNextEvent(2, &types, 0, true, &event) == noErr, let event else { return }
        defer { ReleaseEvent(event) }
        SendEventToEventTarget(event, GetApplicationEventTarget())
    }

    private var events: EventHandlerRef?
    private var refs: [ToolAction:EventHotKeyRef] = [:]
    typealias RegisterHotKey = (UInt32, UInt32, EventHotKeyID, EventTargetRef?, OptionBits,
                                UnsafeMutablePointer<EventHotKeyRef?>?) -> OSStatus
    private let defaults: UserDefaults
    private let registerHotKey: RegisterHotKey
    private let unregisterHotKey: (EventHotKeyRef?) -> OSStatus

    init(defaults: UserDefaults = .standard,
         registerHotKey: @escaping RegisterHotKey = RegisterEventHotKey,
         unregisterHotKey: @escaping (EventHotKeyRef?) -> OSStatus = UnregisterEventHotKey) {
        self.defaults = defaults
        self.registerHotKey = registerHotKey
        self.unregisterHotKey = unregisterHotKey
        var spec = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ctx in
            guard let ctx, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),nil,
                                    MemoryLayout<EventHotKeyID>.size,nil,&id) == noErr, id.signature == 0x53424b59,
                  let action = ToolAction.allCases.enumerated().first(where: { $0.offset + 1 == Int(id.id) })?.element else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<Shortcuts>.fromOpaque(ctx).takeUnretainedValue()
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { manager.handle(action, isDown: isDown) }
            return noErr
        },2,&spec,Unmanaged.passUnretained(self).toOpaque(),&events)
        // 升级时优先沿用用户保存的快捷键，包括主动清空的绑定。
        for action in ToolAction.allCases {
            if let data = defaults.data(forKey: "key." + action.rawValue) {
                chords[action] = try? JSONDecoder().decode(KeyChord.self, from: data)
            }
        }
        for action in ToolAction.allCases where defaults.data(forKey: "key." + action.rawValue) == nil {
            guard let chord = action.initial else { continue }
            if chords.values.contains(where: { $0.sameBinding(chord) }) {
                errors[action] = "默认组合键已被其他命令使用"
            } else { chords[action] = chord }
        }
    }
    func handle(_ action: ToolAction, isDown: Bool) {
        if action == .clipboard || action == .recording || action == .audioRecording || action == .keepAwake || action == .micPin {
            if isDown {
                guard pressedToggleActions.insert(action).inserted else { return }
            } else {
                pressedToggleActions.remove(action)
                return
            }
        }
        if isDown { pressed(action) }
    }
    func sync(_ enabled: (ToolAction) -> Bool) {
        for a in ToolAction.allCases {
            if !enabled(a) { unregister(a) }
            else if refs[a] == nil, let chord = chords[a] { _ = set(a, chord, persist: false) }
        }
    }
    nonisolated static func systemBindings(
        read: (UnsafeMutablePointer<Unmanaged<CFArray>?>?) -> OSStatus = CopySymbolicHotKeys
    ) -> [KeyChord] {
        var raw: Unmanaged<CFArray>?
        let status = read(&raw)
        let list = raw?.takeRetainedValue()
        guard status == noErr, let rows = list as? [Any] else { return [] }
        return rows.compactMap { entry in
            guard let row = entry as? [String: Any],
                  let enabled = row[kHISymbolicHotKeyEnabled as String] as? NSNumber,
                  CFGetTypeID(enabled) == CFBooleanGetTypeID(), enabled.boolValue,
                  let code = row[kHISymbolicHotKeyCode as String] as? NSNumber,
                  CFGetTypeID(code) == CFNumberGetTypeID(), let keyCode = code as? UInt32,
                  let modifiers = row[kHISymbolicHotKeyModifiers as String] as? NSNumber,
                  CFGetTypeID(modifiers) == CFNumberGetTypeID(), let mask = modifiers as? UInt32 else { return nil }
            return KeyChord(code: keyCode, modifiers: mask, label: "")
        }
    }
    func isRegistered(_ action: ToolAction) -> Bool { refs[action] != nil }
    func unregister(_ a: ToolAction) {
        pressedToggleActions.remove(a)
        if let ref = refs.removeValue(forKey: a) { _ = unregisterHotKey(ref) }
    }
    @discardableResult func set(_ action: ToolAction, _ chord: KeyChord?, persist: Bool = true) -> Bool {
        // 相同键位可沿用已有注册，显示名称和保存的偏好仍要同步。
        if let chord, refs[action] == nil || chords[action]?.sameBinding(chord) != true {
            guard events != nil else { errors[action] = "快捷键监听未启动，请重新打开 Puar"; return false }
            if chords.contains(where: { $0.key != action && $0.value.sameBinding(chord) }) {
                errors[action] = "已被 Puar 中的其他命令使用"; return false
            }
            guard let index = ToolAction.allCases.firstIndex(of: action) else {
                errors[action] = "无法识别快捷键命令"; return false
            }
            let id = EventHotKeyID(signature: 0x53424b59, id: UInt32(index + 1))
            let allowsSharedRetry = action == .window(.windowFullScreen) &&
                chord.code == UInt32(kVK_Space) && chord.modifiers == UInt32(controlKey | optionKey)
            var registeredRef: EventHotKeyRef?
            var status = registerHotKey(chord.code, chord.modifiers, id, GetApplicationEventTarget(),
                                        OptionBits(kEventHotKeyExclusive), &registeredRef)
            var newRef = status == noErr ? registeredRef : nil
            if newRef == nil && allowsSharedRetry && status == OSStatus(eventHotKeyExistsErr) {
                var sharedRef: EventHotKeyRef?
                status = registerHotKey(chord.code, chord.modifiers, id, GetApplicationEventTarget(), 0, &sharedRef)
                if status == noErr { newRef = sharedRef }
            }
            guard let newRef else {
                errors[action] = "系统或其他应用已使用此组合键"; return false
            }
            unregister(action)
            refs[action] = newRef
        } else if chord == nil { unregister(action) }
        chords[action] = chord
        errors[action] = nil
        if persist { defaults.set(chord.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "key." + action.rawValue) }
        return true
    }
    func usesDefault(for action: ToolAction) -> Bool {
        guard let initial = action.initial else { return chords[action] == nil }
        return chords[action]?.sameBinding(initial) == true
    }

    @discardableResult
    func restoreDefault(for action: ToolAction) -> Bool {
        guard set(action, action.initial, persist: false) else { return false }
        // 移除这项自定义记录，让以后的键位升级仍能采用产品默认值。
        defaults.removeObject(forKey: "key." + action.rawValue)
        return true
    }

    func restoreDefaults() -> Bool {
        let previous = chords
        let previouslyActive = Set(refs.keys)
        for action in ToolAction.allCases { unregister(action) }
        chords = [:]; errors = [:]
        for action in ToolAction.allCases {
            guard set(action,action.initial,persist:false) else {
                let conflicts = errors
                for registered in ToolAction.allCases { unregister(registered) }
                chords = previous; errors = conflicts
                for registered in previouslyActive { _ = set(registered,previous[registered],persist:false) }
                errors.merge(conflicts) { _, reason in reason }
                return false
            }
        }
        for action in ToolAction.allCases { defaults.removeObject(forKey:"key." + action.rawValue) }
        return true
    }
    func shutdown() {
        endTracking()
        trackingObservers.forEach { NotificationCenter.default.removeObserver($0) }
        trackingObservers.removeAll()
        for a in ToolAction.allCases { unregister(a) }
        if let events { RemoveEventHandler(events) }
        events = nil
    }
}
