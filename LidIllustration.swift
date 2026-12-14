import AppKit
import SceneKit
import SwiftUI

struct LidIllustration: NSViewRepresentable {
    let angle: Double
    let screenOn: Bool
    let reduceMotion: Bool

    func makeNSView(context: Context) -> MacBookView { MacBookView() }

    func updateNSView(_ view: MacBookView, context: Context) {
        view.update(angle: angle, screenOn: screenOn, animated: !reduceMotion)
    }
}

final class MacBookView: SCNView {
    private let model: MacBookScene?
    private var previousAngle: Double?
    private var previousScreenOn: Bool?

    init() {
        model = try? MacBookScene()
        super.init(frame: .zero, options: nil)
        backgroundColor = .clear
        allowsCameraControl = false
        autoenablesDefaultLighting = false
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 30
        // 静态时不持续重绘；只有传感器变化触发短暂的 SceneKit 动画。
        rendersContinuously = false
        isPlaying = false
        scene = model?.scene
        pointOfView = model?.camera
        if model == nil {
            let label = NSTextField(labelWithString: "设备预览素材未能载入")
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: centerXAnchor),
                label.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    func update(angle: Double, screenOn: Bool, animated: Bool) {
        guard previousAngle != angle || previousScreenOn != screenOn else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated && previousAngle != nil ? 0.45 : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        model?.setPose(angle: angle, screenOn: screenOn)
        SCNTransaction.commit()
        previousAngle = angle
        previousScreenOn = screenOn
        needsDisplay = true
    }
}

final class MacBookScene {
    enum LoadError: Error { case missingResources, missingLid }

    let scene: SCNScene
    let camera = SCNNode()
    let lid: SCNNode
    private let screen: SCNMaterial
    private let wallpaper: NSImage

    init(resourceDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("MacBook")) throws {
        guard let directory = resourceDirectory else { throw LoadError.missingResources }
        scene = try SCNScene(url: directory.appendingPathComponent("model.scn"), options: nil)
        guard let lid = scene.rootNode.childNode(withName: "lid", recursively: true) else {
            throw LoadError.missingLid
        }
        self.lid = lid
        guard let screen = lid.childNode(withName: "screen", recursively: true)?.geometry?.firstMaterial,
              let keys = scene.rootNode.childNode(withName: "keys", recursively: true)?.geometry?.firstMaterial,
              let legends = NSImage(contentsOf: directory.appendingPathComponent("keys.png")),
              let shadow = scene.rootNode.childNode(withName: "shadow", recursively: true)?.geometry?.firstMaterial,
              let wallpaper = NSImage(contentsOf: directory.appendingPathComponent("screen.png")),
              let contact = NSImage(contentsOf: directory.appendingPathComponent("shadow.png")) else {
            throw LoadError.missingResources
        }
        self.screen = screen
        self.wallpaper = wallpaper
        keys.diffuse.contents = legends
        keys.diffuse.mipFilter = .linear
        keys.diffuse.maxAnisotropy = 8
        screen.diffuse.mipFilter = .linear
        screen.lightingModel = .constant
        shadow.lightingModel = .constant
        shadow.diffuse.contents = contact
        shadow.writesToDepthBuffer = false

        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = directory.appendingPathComponent("studio_small_09_1k.hdr")
        scene.lightingEnvironment.intensity = 0.5

        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 0.20
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 5
        camera.camera?.wantsHDR = true
        camera.camera?.wantsExposureAdaptation = false
        camera.position = SCNVector3(0.22, 0.30, 0.5)
        camera.look(at: SCNVector3(0, 0.097, -0.026))
        scene.rootNode.addChildNode(camera)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 250
        key.position = SCNVector3(-0.3, 0.8, 0.6)
        key.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(key)
        setPose(angle: 100, screenOn: true)
    }

    func setPose(angle: Double, screenOn: Bool) {
        lid.eulerAngles.x = CGFloat(LidGeometry.rotation(for: angle))
        screen.diffuse.contents = screenOn ? wallpaper : NSColor(white: 0.045, alpha: 1)
    }
}
