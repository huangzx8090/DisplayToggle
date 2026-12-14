import AppKit
import SceneKit

@main
struct MacBookAssetTests {
    static func expect(_ condition: Bool, _ message: String) {
        precondition(condition, message)
        print("PASS: \(message)")
    }

    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Assets/MacBook")
        let model = try MacBookScene(resourceDirectory: directory)
        expect(model.scene.rootNode.childNode(withName: "base", recursively: true) != nil,
               "Blender 模型的底座和上盖可分别载入")
        var triangleCount = 0
        model.scene.rootNode.enumerateChildNodes { node, _ in
            triangleCount += node.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
        }
        expect(triangleCount == 30244, "完整载入 Blender 网格")
        func material(_ name: String) -> SCNMaterial? {
            model.scene.rootNode.childNode(withName: name, recursively: true)?.geometry?.firstMaterial
        }
        for name in ["keys", "screen", "shadow"] {
            expect(material(name)?.diffuse.contents is NSImage, "\(name) 本地贴图载入")
        }
        model.setPose(angle: 113, screenOn: false)
        expect(material("screen")?.diffuse.contents is NSColor, "息屏隐藏壁纸")
        model.setPose(angle: 113, screenOn: true)
        expect(material("screen")?.diffuse.contents is NSImage, "亮屏恢复壁纸")
        let hinge = SCNVector3(0, 0.0022, -0.105)
        for angle in [0.0, 30, 90, 113, 135, 180] {
            model.setPose(angle: angle, screenOn: true)
            let matrix = SCNMatrix4Mult(SCNMatrix4Invert(model.lid.pivot), model.lid.transform)
            let actual = SCNVector3(matrix.m41, matrix.m42, matrix.m43)
            let radians = CGFloat(angle) * .pi / 180
            expect(abs(matrix.m22 - sin(radians)) < 0.00001 &&
                   abs(matrix.m23 - cos(radians)) < 0.00001, "上盖方向符合 \(Int(angle))°")
            expect(abs(actual.x - hinge.x) < 0.00001 && abs(actual.y - hinge.y) < 0.00001 &&
                   abs(actual.z - hinge.z) < 0.00001,
                   "载入后的模型在 \(Int(angle))° 时绕固定铰链旋转")
        }
        expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("studio_small_09_1k.hdr").path),
               "离线摄影棚环境已随资源提供")
        print("模型资源与铰链集成测试全部通过；未执行 GPU 渲染或实机开合。")
    }
}
