import CoreGraphics
import Foundation

struct ScreenOrigin: Codable, Equatable {
    var x: Int32
    var y: Int32
}

struct WindowSlot: Codable, Equatable {
    let app: String
    let index: Int
    let screen: UUID
    let rect: CGRect
}

struct DeskOptions: Codable, Equatable {
    var builtin: Bool?
    var windows: [WindowSlot] = []
    var hideApps: [String] = []
    var awakeMinutes = 0
    var shade = 0.0
    var warmth = 0.0
    var summary: String {
        var values = [String]()
        if let builtin { values.append(builtin ? "内屏开启" : "内屏关闭") }
        if !windows.isEmpty { values.append("\(windows.count) 个窗口") }
        if !hideApps.isEmpty { values.append("隐藏 \(hideApps.count) 个应用") }
        if awakeMinutes > 0 { values.append("保持唤醒 \(awakeMinutes) 分钟") }
        if shade > 0 || warmth > 0 { values.append("柔光") }
        return values.isEmpty ? "恢复默认桌面效果" : values.joined(separator: " · ")
    }
    var isEmpty: Bool {
        builtin == nil && windows.isEmpty && hideApps.isEmpty && awakeMinutes == 0 && shade == 0
            && warmth == 0
    }
}

enum DeskTrigger: String, CaseIterable, Codable {
    case connect = "接入显示器"
    case wake = "唤醒"
    case clock = "每天定时"
    case app = "应用启动"
    case power = "接通电源"
    case battery = "切到电池"
    case angle = "开盖角度达到"
    case dim = "环境变暗"
    case light = "环境变亮"
    case shortcut = "全局快捷键"
}

enum DeskShortcut: String, Codable, CaseIterable {
    case panel = "打开控制中心"
    case builtin = "切换内屏"
    case up = "提高外屏亮度"
    case down = "降低外屏亮度"
    case rate = "切到下一档刷新率"
    case rescue = "找回屏外窗口"
    case restore = "恢复窗口布局"
}

struct DeskRule: Identifiable, Codable, Equatable {
    var id = UUID()
    var enabled = true
    var trigger = DeskTrigger.connect
    var screen: UUID?
    var pluggedOnly = false
    var scene: UUID
    var exitScene: UUID?
    var app = ""
    var threshold = 90
    var minute = 1320
    var key = 1
    var keyGroup = 0
    var shortcut: DeskShortcut?
    var direct: Bool { trigger == .shortcut && shortcut != nil }

    func accepts(_ event: DeskTrigger, screens: Set<UUID>, powered: Bool, bundle: String = "") -> Bool {
        enabled && trigger == event && (!pluggedOnly || powered)
            && (screen.map(screens.contains) ?? true) && (event != .app || app == bundle)
    }
    func crossed(_ before: Int?, _ now: Int?) -> Bool {
        guard let before, let now else { return false }
        if trigger == .dim { return before > threshold && now <= threshold }
        return before < threshold && now >= threshold
    }
}

struct DeskBackup: Codable {
    var version = 1
    var scenes: [DisplayScene]
    var rules: [DeskRule]
    func valid() -> Bool {
        guard version == 1, scenes.count <= 200, rules.count <= 200,
            Set(scenes.map(\.id)).count == scenes.count, Set(rules.map(\.id)).count == rules.count,
            Set(scenes.map { $0.name.lowercased() }).count == scenes.count
        else { return false }
        let ids = Set(scenes.map(\.id))
        return scenes.allSatisfy { scene in
            guard !scene.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                scene.name.count <= 40, scene.targets.count <= 32,
                !scene.targets.isEmpty || scene.options?.isEmpty == false,
                Set(scene.targets.map(\.id)).count == scene.targets.count
            else { return false }
            if let o = scene.options {
                guard (0...240).contains(o.awakeMinutes), (0...0.65).contains(o.shade),
                    (0...0.45).contains(o.warmth), o.windows.count <= 500,
                    o.windows.allSatisfy({
                        $0.rect.width > 0 && $0.rect.height > 0 && $0.rect.width <= 10 && $0.rect.height <= 10
                            && abs($0.rect.minX) <= 10 && abs($0.rect.minY) <= 10
                    })
                else { return false }
            }
            return scene.targets.allSatisfy { t in
                if case .installed(_, let url) = t.profile {
                    guard url.isFileURL, ["icc", "icm"].contains(url.pathExtension.lowercased()) else {
                        return false
                    }
                }
                return !t.isEmpty && (t.brightness.map(SceneDisplayTarget.brightnessRange.contains) ?? true)
                    && (t.mode.map { $0.usable && $0.refresh < 2000 } ?? true)
                    && (t.origin.map { abs(Int($0.x)) < 65536 && abs(Int($0.y)) < 65536 } ?? true)
            }
        }
            && rules.allSatisfy { r in
                (r.direct || ids.contains(r.scene)) && (r.exitScene.map(ids.contains) ?? true)
                    && (0..<1440).contains(r.minute) && (1...9).contains(r.key)
                    && (0...2).contains(r.keyGroup)
            }
    }
}
