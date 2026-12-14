import CoreGraphics
import Foundation

@main
struct WorkspaceTests {
    static func main() throws {
        let id = UUID()
        let saved = """
            [{"id":"\(UUID())","name":"旧版","targets":[{"id":"\(id)","name":"外屏","brightness":30}]}]
            """
        let old = try JSONDecoder().decode([DisplayScene].self, from: Data(saved.utf8))
        precondition(old.first?.options == nil && old.first?.targets.first?.mode == nil)
        print("PASS: 兼容未带工作区字段的旧场景")
        var scene = old[0]
        scene.targets[0].origin = ScreenOrigin(x: 0, y: 0)
        scene.targets[0].mode = HiDPIMode(
            number: 2, flags: 1, width: 1920, height: 1080, depth: 8,
            refresh: 144, refreshApproximate: false, density: 2, backend: .skyLight)
        scene.options = DeskOptions(
            builtin: false,
            windows: [
                WindowSlot(
                    app: "test", index: 0, screen: id,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 1))
            ], awakeMinutes: 30, shade: 0.25)
        var rule = DeskRule(
            trigger: .app, screen: id, pluggedOnly: true, scene: scene.id, app: "io.test")
        precondition(rule.accepts(.app, screens: [id], powered: true, bundle: "io.test"))
        precondition(!rule.accepts(.app, screens: [], powered: true, bundle: "io.test"))
        precondition(!rule.accepts(.app, screens: [id], powered: false, bundle: "io.test"))
        precondition(!rule.accepts(.app, screens: [id], powered: true, bundle: "io.other"))
        print("PASS: 应用、设备及供电条件必须同时匹配")
        rule.trigger = .dim
        precondition(rule.crossed(100, 90) && !rule.crossed(90, 80) && !rule.crossed(nil, 40))
        rule.trigger = .angle
        precondition(rule.crossed(89, 90) && !rule.crossed(90, 91))
        print("PASS: 只在越过角度或光照阈值时触发")
        let direct = DeskRule(trigger: .shortcut, scene: UUID(), shortcut: .rescue)
        precondition(DeskBackup(scenes: [], rules: [direct]).valid())
        print("PASS: 直接操作快捷键不依赖已保存场景")
        let original = DeskBackup(scenes: [scene], rules: [rule])
        let bytes = try JSONEncoder().encode(original)
        var copy = try JSONDecoder().decode(DeskBackup.self, from: bytes)
        precondition(copy.valid() && copy.scenes == original.scenes && copy.rules == original.rules)
        print("PASS: 备份往返保留窗口、主屏、模式、效果和规则")
        copy.rules[0].scene = UUID()
        precondition(!copy.valid())
        copy = original
        copy.scenes[0].options?.shade = 1
        precondition(!copy.valid())
        copy = original
        copy.scenes[0].targets.append(scene.targets[0])
        precondition(!copy.valid())
        copy = original
        copy.rules[0].key = 10
        precondition(!copy.valid())
        copy = original
        copy.version = 2
        precondition(!copy.valid())
        print("PASS: 拒绝悬空引用、遮黑全屏、重复设备、越界键位和未知版本")
    }
}
