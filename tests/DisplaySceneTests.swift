import Foundation

@main
struct DisplaySceneTests {
    static func main() {
        let suite = "DisplaySceneTests.\(UUID().uuidString)"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let external = SceneDisplaySettings(id: UUID(), name: "外屏", isBuiltin: false,
                                            brightness: 18, profile: .factory, profiles: [.factory])
        let builtin = SceneDisplaySettings(id: UUID(), name: "内屏", isBuiltin: true,
                                           brightness: nil, profile: nil, profiles: [])

        let model = DisplaySceneModel(preferences: preferences)
        let day = SceneTemplate.day.draft(from: [external, builtin])
        let night = SceneTemplate.night.draft(from: [external, builtin])
        precondition(day.targets[0].brightness == 70 && night.targets[0].brightness == 25)
        precondition(night.targets[0].profile == .factory && night.targets[1].isEmpty)
        precondition(model.save(night) == nil)
        precondition(model.presets[0].targets.map(\.id) == [external.id])
        print("PASS: 模板保留实际色彩配置，不为不支持亮度的设备构造读数")

        var edited = model.presets[0]
        edited.targets[0].profile = .installed(name: "测试 ICC", url: URL(fileURLWithPath: "/tmp/test.icc"))
        precondition(model.save(edited) == nil && model.presets.count == 1)
        precondition(DisplaySceneModel(preferences: preferences).presets == [edited])
        precondition(model.save(DisplayScene(name: " 夜间 ", targets: edited.targets)) != nil)
        var invalid = edited
        invalid.targets[0].brightness = 0
        precondition(model.save(invalid) != nil && model.presets == [edited])
        print("PASS: 设备和 ICC 选择可持久化，重复名称和越界亮度不覆盖原预设")

        let hardware = SceneHardware(vendor: 1, model: 2, serial: 0)
        let port = SceneDevice(id: UUID(), name: external.name, hardware: hardware)
        let twin = SceneDevice(id: UUID(), name: external.name, hardware: hardware)
        let skip: (SceneDisplayTarget, SceneDevice) -> Bool = { _, _ in fatalError("不应询问") }
        precondition(edited.resolved(on: [port, twin], confirm: skip) == edited)
        precondition(edited.resolved(on: [port]) { _,_ in false } == edited)
        let linked = edited.resolved(on: [port]) { _,_ in true }
        precondition(linked.targets[0].id == port.id && linked.targets[0].ports == [external.id])
        precondition(model.save(day) == nil)
        precondition(model.rememberPorts(original: edited, resolved: linked) == nil)
        let saved = DisplaySceneModel(preferences: preferences).presets
        precondition(saved.count == 2 && saved.allSatisfy {
            $0.resolved(on: [port], confirm: skip).targets[0].id == port.id
        })
        precondition(saved[0].targets[0].profile == edited.targets[0].profile)
        let other = SceneDevice(id: UUID(), name: external.name, hardware: SceneHardware(vendor: 1, model: 3, serial: 0))
        precondition(saved[0].resolved(on: [other], confirm: skip) == saved[0])
        var two = edited
        two.targets.append(SceneDisplayTarget(id: UUID(), name: external.name, brightness: 50))
        precondition(two.resolved(on: [port], confirm: skip) == two)
        precondition(model.remove(day.id) == nil)
        print("PASS: 旧预设确认、跨接口复用、同名冲突和型号不符保护")

        var report = SceneApplyReport(name: night.name)
        report.record(nil, field: "色彩", display: external.name)
        report.record("已还原原亮度", field: "亮度", display: external.name)
        precondition(report.title.contains("部分") && report.issues.count == 1)
        precondition(model.remove(edited.id) == nil)
        precondition(DisplaySceneModel(preferences: preferences).presets.isEmpty)
        print("PASS: 部分完成有独立结果，删除后重新读取不再出现预设")
    }
}
