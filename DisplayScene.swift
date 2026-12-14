import Combine
import Foundation

enum SceneColorProfile: Codable, Hashable {
    case factory
    case installed(name: String, url: URL)

    var name: String {
        switch self {
        case .factory: return "显示器默认"
        case .installed(let name, _): return name
        }
    }
}

struct SceneHardware: Codable, Equatable {
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32
}

struct SceneDevice {
    let id: UUID
    let name: String
    let hardware: SceneHardware?
}

struct SceneDisplaySettings: Identifiable {
    let id: UUID
    let name: String
    let isBuiltin: Bool
    let brightness: Int?
    let profile: SceneColorProfile?
    let profiles: [SceneColorProfile]
    var hardware: SceneHardware? = nil
    var device: SceneDevice { SceneDevice(id: id, name: name, hardware: hardware) }
}

struct SceneDisplayTarget: Codable, Equatable, Identifiable {
    var id: UUID
    let name: String
    var brightness: Int?
    var profile: SceneColorProfile?
    var hardware: SceneHardware?
    var ports: [UUID]?
    var mode: HiDPIMode?
    var origin: ScreenOrigin?

    static let brightnessRange = 10...100

    var isEmpty: Bool { brightness == nil && profile == nil && mode == nil && origin == nil }

    var description: String {
        [brightness.map { "\($0)%" }, profile?.name, mode?.title, origin.map { $0.x == 0 && $0.y == 0 ? "主屏" : "排列" }].compactMap { $0 }.joined(separator: "，")
    }
}

struct DisplayScene: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var targets: [SceneDisplayTarget]
    var options: DeskOptions?

    init(id: UUID = UUID(), name: String, targets: [SceneDisplayTarget]) {
        self.id = id
        self.name = name
        self.targets = targets
    }
}

extension DisplayScene {
    // 先保留精确匹配。候选必须双向唯一，防止两个旧目标同时写入同一块屏。
    func resolved(on devices: [SceneDevice], confirm: (SceneDisplayTarget, SceneDevice) -> Bool) -> DisplayScene {
        var result = self
        let candidates = targets.map { target -> [SceneDevice] in
            if let exact = devices.first(where: { $0.id == target.id }) { return [exact] }
            let known = devices.filter { target.ports?.contains($0.id) == true }
            if !known.isEmpty { return known }
            return devices.filter { device in
                guard let hardware = device.hardware, hardware.vendor != 0, hardware.model != 0,
                      device.name == target.name, !device.name.isEmpty else { return false }
                return target.hardware == nil || target.hardware == hardware
            }
        }
        for (index, target) in targets.enumerated() {
            guard candidates[index].count == 1, let device = candidates[index].first else { continue }
            if device.id != target.id {
                guard !targets.contains(where: { $0.id == device.id }),
                      candidates.filter({ $0.contains(where: { $0.id == device.id }) }).count == 1 else { continue }
                let known = target.ports?.contains(device.id) == true
                if !known && (target.hardware == nil || device.hardware?.serial == 0) &&
                    !confirm(target, device) { continue }
                result.targets[index].ports = Array(Set((target.ports ?? []) + [target.id])).filter { $0 != device.id }
                result.targets[index].id = device.id
            }
            result.targets[index].hardware = device.hardware ?? target.hardware
        }
        return result
    }
}

enum SceneTemplate {
    case current, day, night

    func draft(from displays: [SceneDisplaySettings]) -> DisplayScene {
        let name: String
        let recommendedBrightness: Int?
        switch self {
        case .current: (name, recommendedBrightness) = ("当前显示", nil)
        case .day: (name, recommendedBrightness) = ("日间", 70)
        case .night: (name, recommendedBrightness) = ("夜间", 25)
        }
        let targets = displays.map { display in
            let brightness = display.brightness
                .map { recommendedBrightness ?? $0 }
                .flatMap { SceneDisplayTarget.brightnessRange.contains($0) ? $0 : nil }
            return SceneDisplayTarget(id: display.id, name: display.name, brightness: brightness,
                                      profile: display.profile, hardware: display.hardware)
        }
        return DisplayScene(name: name, targets: targets)
    }
}

struct SceneApplyReport {
    let name: String
    var applied = 0
    var issues: [String] = []

    var title: String {
        if issues.isEmpty { return "已应用「\(name)」" }
        if applied > 0 { return "「\(name)」已应用部分设置" }
        return "未能应用「\(name)」"
    }

    mutating func record(_ issue: String?, field: String, display: String) {
        if let issue {
            issues.append("\(display) 的\(field)：\(issue)")
        } else {
            applied += 1
        }
    }
}

final class DisplaySceneModel: ObservableObject {
    @Published private(set) var presets: [DisplayScene]
    @Published var applyingID: UUID?
    @Published var lastReport: SceneApplyReport?

    private static let key = "displayScenePresets"
    private let preferences: UserDefaults

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        presets = preferences.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([DisplayScene].self, from: $0) } ?? []
    }

    var isApplying: Bool { applyingID != nil }

    func save(_ draft: DisplayScene) -> String? {
        guard !isApplying else { return "请等待当前预设应用完成。" }
        var scene = draft
        scene.name = scene.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !scene.name.isEmpty, scene.name.count <= 40 else { return "请输入 1 至 40 个字符的名称。" }
        guard !presets.contains(where: {
            $0.id != scene.id && $0.name.localizedCaseInsensitiveCompare(scene.name) == .orderedSame
        }) else { return "这个名称已用于其他预设。" }
        scene.targets.removeAll(where: \.isEmpty)
        guard !scene.targets.isEmpty || scene.options?.isEmpty == false else { return "至少选择一项要保存的设置。" }
        guard Set(scene.targets.map(\.id)).count == scene.targets.count,
              scene.targets.allSatisfy({
                  $0.brightness.map(SceneDisplayTarget.brightnessRange.contains) ?? true
              }) else { return "预设的显示器或亮度设置无效。" }
        var updated = presets
        if let index = updated.firstIndex(where: { $0.id == scene.id }) {
            updated[index] = scene
        } else {
            updated.append(scene)
        }
        return write(updated)
    }

    @discardableResult
    func remove(_ id: UUID) -> String? {
        guard !isApplying else { return "请等待当前预设应用完成。" }
        return write(presets.filter { $0.id != id })
    }

    // 同一台屏的所有预设共用已确认的接口，保留原 UUID 和各自的亮度、色彩。
    func rememberPorts(original: DisplayScene, resolved: DisplayScene) -> String? {
        var updated = presets
        for (old, new) in zip(original.targets, resolved.targets) where old != new {
            for i in updated.indices {
                guard let j = updated[i].targets.firstIndex(where: { $0.id == old.id }),
                      !updated[i].targets.contains(where: { $0.id == new.id && new.id != old.id }) else { continue }
                updated[i].targets[j].hardware = new.hardware
                if old.id != new.id {
                    let previous = updated[i].targets[j].ports ?? []
                    updated[i].targets[j].ports = Array(Set(previous + [new.id])).sorted { $0.uuidString < $1.uuidString }
                }
            }
        }
        return updated == presets ? nil : write(updated)
    }

    func restore(_ backup: DeskBackup) -> String? {
        guard !isApplying, backup.valid() else { return "备份无效或正在应用场景" }
        return write(backup.scenes)
    }

    private func write(_ updated: [DisplayScene]) -> String? {
        do {
            preferences.set(try JSONEncoder().encode(updated), forKey: Self.key)
            presets = updated
            return nil
        } catch {
            return "无法保存场景预设。"
        }
    }
}
