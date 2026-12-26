import Foundation

/// 截图宿主与主应用共用的偏好。
enum CapturePreferences {
    static let defaultBoxKey = "capture.defaultBox"

    /// 读取默认标注工具偏好。
    ///
    /// UserDefaults 会把数值桥接为 NSNumber，因此只检查 `as? Bool`
    /// 可能错误接受普通数值。通过 Core Foundation 类型标识区分两者。
    static func defaultBox(in defaults: UserDefaults = .standard) -> Bool {
        guard let value = defaults.object(forKey: defaultBoxKey) as? NSNumber,
              CFGetTypeID(value) == CFBooleanGetTypeID() else {
            return true
        }
        return value.boolValue
    }
}
