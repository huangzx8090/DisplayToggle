import AppKit

enum BrightnessStep {
    static func decode(subtype: Int16, data: Int) -> Int? {
        // NX_SUBTYPE_AUX_CONTROL_BUTTONS，按下及长按重复均为 0x0a。
        guard subtype == 8, (data >> 8) & 0xff == 0x0a else { return nil }
        switch (data >> 16) & 0xffff {
        case 2: return 1
        case 3: return -1
        default: return nil
        }
    }

    static func target(current: Double, steps: Int) -> Double {
        let next = current + Double(steps) * 5
        return min(100, max(min(current, 10), next))
    }
}

final class BrightnessKeys {
    var onStep: ((Int) -> Void)?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    var active: Bool { localMonitor != nil && globalMonitor != nil }
    private var hud: NSPanel?
    private var hide: DispatchWorkItem?

    func stop() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }

    func start() {
        guard !active else { return }
        stop()
        // 系统媒体键可能直接派发给后台应用，也可能发往其他应用。两条路径都不吞键。
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            self?.receive(event)
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            self?.receive(event)
        }
        dtlog("brightness keys monitors installed=\(active)")
    }

    private func receive(_ key: NSEvent) {
        guard key.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              let step = BrightnessStep.decode(subtype: key.subtype.rawValue, data: key.data1) else { return }
        onStep?(step)
    }

    func show(_ text: String, display: CGDirectDisplayID) {
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display
        }) else { return }
        let panel = hud ?? NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 48),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hud = panel
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let label = NSTextField(labelWithString: text)
        label.alignment = .center
        label.font = .monospacedDigitSystemFont(ofSize: 16, weight: .medium)
        label.textColor = .white
        label.frame = NSRect(x: 0, y: 13, width: 200, height: 22)
        let background = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 48))
        background.wantsLayer = true
        background.layer?.cornerRadius = 16
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        background.addSubview(label)
        panel.contentView = background
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX - 100, y: screen.visibleFrame.minY + 80))
        panel.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem { [weak panel] in panel?.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: work)
    }
}
