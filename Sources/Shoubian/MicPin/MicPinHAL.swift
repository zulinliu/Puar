import CoreAudio

struct MicPinDevice: Equatable, Sendable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transport: UInt32
    let inputChannels: Int
    let isAlive: Bool
    let canBeDefault: Bool

    init(id: AudioDeviceID, uid: String, name: String, transport: UInt32, inputChannels: Int,
         isAlive: Bool, canBeDefault: Bool) {
        self.id = id
        self.uid = uid
        self.name = Self.displayName(name)
        self.transport = transport
        self.inputChannels = inputChannels
        self.isAlive = isAlive
        self.canBeDefault = canBeDefault
    }

    var isSelectable: Bool {
        Self.validUID(uid) && transport != kAudioDeviceTransportTypeHDMI && inputChannels > 0 && isAlive && canBeDefault
    }

    var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }

    func matches(uid: String) -> Bool { self.uid.utf8.elementsEqual(uid.utf8) }

    static func validUID(_ uid: String) -> Bool { !uid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    static func displayName(_ name: String) -> String {
        let text = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "所选麦克风" : text
    }
}

enum MicPinEvent: Equatable, Sendable { case devices, defaultInput }

@MainActor protocol MicPinHAL: AnyObject {
    func devices() async throws -> [MicPinDevice]
    func defaultInput() async throws -> AudioDeviceID?
    func setDefaultInput(_ device: MicPinDevice) async throws
    func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws
    func stopListening()
}
