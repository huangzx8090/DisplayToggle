import AppKit

final class SystemHUD {
    private var glassHUD: AnyObject?
    private var connection: NSXPCConnection?
    private var sequence = 0
    func show(_ value: Double, on screen: UInt32, volume: Bool = false, fallback: @escaping () -> Void) {
        #if compiler(>=6.2)
        if #available(macOS 26, *), let target = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == screen
        }) {
            let panel = glassHUD as? GlassBrightnessHUD ?? GlassBrightnessHUD()
            glassHUD = panel
            panel.show(value, on: target, volume: volume)
            return
        }
        #endif
        if volume { fallback(); return }
        sequence += 1
        let ticket = sequence
        let link = connection ?? NSXPCConnection(machServiceName: "com.apple.OSDUIHelper")
        if connection == nil {
            link.remoteObjectInterface = NSXPCInterface(with: ScreenBrightnessHUD.self)
            link.resume()
            connection = link
        }
        let proxy = link.remoteObjectProxyWithErrorHandler { [weak self, weak link] _ in
            DispatchQueue.main.async {
                guard let self, ticket == self.sequence else { return }
                link?.invalidate()
                self.connection = nil
                fallback()
            }
        }
        guard let hud = proxy as? ScreenBrightnessHUD else {
            fallback()
            return
        }
        hud.showImage(
            1, onDisplayID: screen, priority: 500, msecUntilFade: 950,
            filledChiclets: UInt32(max(0, min(100, value.rounded()))), totalChiclets: 100, locked: false)
    }
}

#if compiler(>=6.2)
@available(macOS 26, *)
private final class GlassBrightnessHUD {
    private let panel: NSPanel
    private let icon = NSImageView(frame: NSRect(x: 20, y: 17, width: 30, height: 30))
    private let fill = NSView()
    private let percent = NSTextField(labelWithString: "")
    private let trackWidth: CGFloat = 174
    private var dismissal: DispatchWorkItem?

    init() {
        let frame = NSRect(x: 0, y: 0, width: 308, height: 64)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "屏衡亮度"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let glass = NSGlassEffectView(frame: frame)
        glass.style = .clear
        glass.cornerRadius = frame.height / 2
        glass.appearance = NSAppearance(named: .darkAqua)
        let content = NSView(frame: frame)
        glass.contentView = content
        panel.contentView = glass


        icon.symbolConfiguration = .init(pointSize: 24, weight: .medium)
        icon.contentTintColor = .white
        content.addSubview(icon)

        let track = NSView(frame: NSRect(x: 62, y: 29, width: trackWidth, height: 6))
        track.wantsLayer = true
        track.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.28).cgColor
        track.layer?.cornerRadius = 3
        track.layer?.masksToBounds = true
        fill.wantsLayer = true
        fill.layer?.backgroundColor = NSColor.white.cgColor
        fill.layer?.cornerRadius = 3
        track.addSubview(fill)
        content.addSubview(track)

        percent.frame = NSRect(x: 242, y: 22, width: 48, height: 20)
        percent.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        percent.textColor = .white
        percent.alignment = .right
        content.addSubview(percent)
    }

    func show(_ value: Double, on screen: NSScreen, volume: Bool) {
        let symbol = volume ? (value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill") : "sun.max.fill"
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: volume ? "外屏音量" : "外屏亮度")
        panel.title = volume ? "屏衡音量" : "屏衡亮度"
        dismissal?.cancel()
        let level = min(100, max(0, value))
        let bounds = screen.visibleFrame
        let origin = NSPoint(x: (bounds.midX - panel.frame.width / 2).rounded(),
                             y: bounds.maxY - panel.frame.height - 6)
        let animate = panel.isVisible && panel.screen == screen
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrameOrigin(origin)
        percent.stringValue = "\(Int(level.rounded()))%"
        let bar = NSRect(x: 0, y: 0, width: trackWidth * level / 100, height: 6)
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.09
                fill.animator().frame = bar
            }
        } else {
            fill.frame = bar
        }
        panel.orderFrontRegardless()
        let hide = DispatchWorkItem { [weak panel] in panel?.orderOut(nil) }
        dismissal = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: hide)
    }
}
#endif
