import Combine
import Foundation

struct SettingsHardwareControl: Equatable, Identifiable {
    let id: String
    let title: String
    let percent: Double
}

struct SettingsDisplay: Equatable, Identifiable {
    let id: UInt32
    let name: String
    let current: HiDPIMode
    let details: String
    let hiDPI: [HiDPIMode]
    let loDPI: [HiDPIMode]
    let refreshRates: [HiDPIMode]
    let restriction: String?
    let hardware: [SettingsHardwareControl]
    let hardwareMessage: String?
    let hardwareBusy: Bool
}

struct DisplaySettingsState: Equatable {
    var builtinActive = true
    var builtinVisible = true
    var externalCount = 0
    var activeExternalCount = 0
    var lidClosed: Bool?
    var angle: Int?
    var externalMode = ExternalDisplayMode.angle
    var angleThreshold = 100
    var autoRestore = true
    var keepOnWhenClosed = false
    var autoTrueTone = true
    var trueToneStatus = "检测中"
    var keyboardStatus: String?
    var loginEnabled = false
    var version = "—"
    var displays: [SettingsDisplay] = []
    var displaysLoaded = false
    var displayModeBusy = false
    var hardwareReading = false
    var keysEnabled = false
    var keysActive = false

    var pose: LidPose { LidPose.resolve(angle: angle, isClosed: lidClosed) }

    var canToggleBuiltin: Bool {
        if builtinActive {
            return activeExternalCount > 0 && !(keepOnWhenClosed && lidClosed == true)
        }
        return lidClosed != true || keepOnWhenClosed
    }

    var policySummary: String {
        switch externalMode {
        case .angle: return "接外屏后，开盖至 \(angleThreshold)° 开启内屏，降至 \(angleThreshold - 5)° 后关闭。"
        case .externalOnly: return "外屏稳定显示后，自动关闭内屏。"
        case .manual: return "接外屏时由你手动切换内屏。"
        }
    }

    var externalHint: String {
        if externalCount == 0 { return "连接显示器后，可在这里调节亮度和刷新率。" }
        if !displaysLoaded { return "正在读取外接显示器…" }
        return "未读到显示模式，请唤醒外屏后重新读取。"
    }

    var builtinHint: String {
        if keepOnWhenClosed && lidClosed == true { return "合盖保持已开启，内屏优先保持点亮。" }
        if builtinActive && activeExternalCount == 0 {
            return externalCount == 0 ? "接上外屏并确认有画面后，才能关闭内屏。" : "外屏已连接但没有画面，请先唤醒外屏。"
        }
        if !builtinActive && lidClosed == true { return "请先打开盖子，再开启内屏。" }
        return "手动切换优先 5 分钟，期间仍会执行安全恢复。"
    }
}

struct SettingsActions {
    let setBuiltin: (Bool) -> Void
    let selectMode: (ExternalDisplayMode) -> Void
    let setThreshold: (Int) -> Void
    let setAutoRestore: (Bool) -> Void
    let setKeepOnWhenClosed: (Bool) -> Void
    let setAutoTrueTone: (Bool) -> Void
    let setBrightnessKeys: (Bool) -> Void
    let setLoginEnabled: (Bool) -> Void
    let selectDisplayMode: (UInt32, HiDPIMode) -> Void
    let setHardware: (UInt32, String, Double) -> Void
    let refreshDisplays: () -> Void
    let openLog: () -> Void
    let exportDiagnostics: () -> Void
    let checkUpdates: () -> Void
}

final class DisplaySettingsModel: ObservableObject {
    @Published private(set) var state: DisplaySettingsState
    let actions: SettingsActions

    init(state: DisplaySettingsState, actions: SettingsActions) {
        self.state = state
        self.actions = actions
    }

    func updateAngle(_ angle: Int?) {
        guard state.angle != angle else { return }
        state.angle = angle
    }

    func update(_ state: DisplaySettingsState) {
        // 现有采样器持续运行，只有状态改变时才让窗口重绘。
        if self.state != state { self.state = state }
    }
}
