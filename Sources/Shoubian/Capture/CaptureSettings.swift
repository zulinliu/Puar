import SwiftUI

/// 截图叠加层默认选中矩形标注的共用设置行，供工作台与设置页实时同步。
struct CaptureDefaultBoxRow: View {
    @AppStorage(CapturePreferences.defaultBoxKey) private var defaultBox = true

    var body: some View {
        PreferenceSwitch(
            title: "截图后默认选中矩形标注",
            detail: "仅作用于截图叠加层，不影响贴图标注编辑器默认值。",
            icon: "square",
            enabled: $defaultBox
        )
    }
}
