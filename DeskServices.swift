import AppKit
import Carbon
import IOKit.ps
import IOKit.pwr_mgt

extension NSScreen {
    var screenID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    var desktopBounds: CGRect {
        let frame = visibleFrame
        return CGRect(
            x: frame.minX, y: CGDisplayBounds(CGMainDisplayID()).height - frame.maxY,
            width: frame.width, height: frame.height)
    }
}

enum DeskWindows {
    struct Item {
        let element: AXUIElement
        let app: String
        let index: Int
        let frame: CGRect
    }

    static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    private static func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, key as CFString, &result) == .success else {
            return nil
        }
        return result
    }

    static func list(_ apps: [NSRunningApplication]) -> [Item] {
        var items: [Item] = []
        for app in apps where app.activationPolicy == .regular && app.processIdentifier != getpid() {
            guard let bundle = app.bundleIdentifier else { continue }
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 0.25)
            guard let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            for (index, window) in windows.enumerated() {
                AXUIElementSetMessagingTimeout(window, 0.25)
                guard attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                    attribute(window, kAXMinimizedAttribute) as? Bool != true,
                    attribute(window, "AXFullScreen") as? Bool != true,
                    let p = attribute(window, kAXPositionAttribute),
                    let s = attribute(window, kAXSizeAttribute),
                    CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
                else { continue }
                var point = CGPoint.zero
                var size = CGSize.zero
                guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
                    AXValueGetValue(s as! AXValue, .cgSize, &size),
                    size.width > 0, size.height > 0
                else { continue }
                items.append(
                    Item(element: window, app: bundle, index: index, frame: CGRect(origin: point, size: size))
                )
            }
        }
        return items
    }

    static func capture(_ items: [Item], screens: [NSScreen]) -> [WindowSlot] {
        items.compactMap { item in
            func area(_ screen: NSScreen) -> CGFloat {
                let part = screen.desktopBounds.intersection(item.frame)
                return part.width * part.height
            }
            guard let screen = screens.max(by: { area($0) < area($1) }),
                let id = DisplayInfo.uuid(screen.screenID)
            else { return nil }
            let bounds = screen.desktopBounds
            let frame = item.frame
            return WindowSlot(
                app: item.app, index: item.index, screen: id,
                rect: CGRect(
                    x: (frame.minX - bounds.minX) / bounds.width,
                    y: (frame.minY - bounds.minY) / bounds.height,
                    width: frame.width / bounds.width, height: frame.height / bounds.height))
        }
    }

    static func restore(
        _ items: [Item], slots: [WindowSlot]?, screens: [UUID: CGRect],
        fallback: CGRect, lostOnly: Bool = false
    ) -> String {
        var moved = 0
        var failed = 0
        for item in items {
            var frame = item.frame
            var bounds = fallback
            if let slots {
                guard let slot = slots.first(where: { $0.app == item.app && $0.index == item.index }) else {
                    continue
                }
                bounds = screens[slot.screen] ?? fallback
                frame = CGRect(
                    x: bounds.minX + bounds.width * slot.rect.minX,
                    y: bounds.minY + bounds.height * slot.rect.minY,
                    width: bounds.width * slot.rect.width, height: bounds.height * slot.rect.height)
            } else if lostOnly
                && screens.values.contains(where: {
                    $0.contains(CGPoint(x: frame.midX, y: frame.minY + 12))
                })
            {
                continue
            }
            var size = CGSize(
                width: min(frame.width, bounds.width), height: min(frame.height, bounds.height))
            var point = CGPoint(
                x: max(bounds.minX, min(frame.minX, bounds.maxX - size.width)),
                y: max(bounds.minY, min(frame.minY, bounds.maxY - size.height)))
            guard let p = AXValueCreate(.cgPoint, &point), let s = AXValueCreate(.cgSize, &size) else {
                continue
            }
            let position = AXUIElementSetAttributeValue(item.element, kAXPositionAttribute as CFString, p)
            let resized =
                size == item.frame.size
                || AXUIElementSetAttributeValue(item.element, kAXSizeAttribute as CFString, s) == .success
            if position == .success && resized { moved += 1 } else { failed += 1 }
        }
        return "已调整 \(moved) 个窗口，\(failed) 个无法完整调整"
    }
}

final class DeskEffects {
    private var assertion = IOPMAssertionID(0)
    private var end: Timer?
    private var panels: [NSPanel] = []
    func awake(_ minutes: Int) -> Bool {
        end?.invalidate()
        if assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
        guard minutes > 0 else { return true }
        guard
            IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn), "屏衡 · 临时保持显示" as CFString, &assertion)
                == kIOReturnSuccess
        else { return false }
        end = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: false) {
            [weak self] _ in _ = self?.awake(0)
        }
        return true
    }
    func tint(shade: Double, warmth: Double) {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        guard shade > 0 || warmth > 0 else { return }
        for screen in NSScreen.screens {
            let panel = NSPanel(
                contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.ignoresMouseEvents = true
            panel.isOpaque = false
            panel.hasShadow = false
            panel.level = .floating
            panel.collectionBehavior = [
                .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
            ]
            let alpha = min(0.65, shade + warmth)
            panel.backgroundColor = NSColor(
                srgbRed: warmth / alpha, green: warmth / alpha * 0.44, blue: 0, alpha: alpha)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }
}

final class DeskShortcuts {
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    deinit {
        refs.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
    var action: ((Int) -> Void)?
    func install(_ rules: [DeskRule]) -> Int {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        if handler == nil {
            var spec = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, context in
                    guard let context, let event else { return OSStatus(eventNotHandledErr) }
                    var id = EventHotKeyID()
                    guard
                        GetEventParameter(
                            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                            nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x5048_4454
                    else { return OSStatus(eventNotHandledErr) }
                    let keys = Unmanaged<DeskShortcuts>.fromOpaque(context).takeUnretainedValue()
                    keys.action?(Int(id.id))
                    return noErr
                }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let numbers = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let mods = [cmdKey | optionKey, controlKey | optionKey, cmdKey | shiftKey]
        var failed = 0
        for (index, r) in rules.enumerated() where r.enabled && r.trigger == .shortcut {
            var ref: EventHotKeyRef?
            guard handler != nil, (1...9).contains(r.key), mods.indices.contains(r.keyGroup),
                RegisterEventHotKey(
                    UInt32(numbers[r.key - 1]), UInt32(mods[r.keyGroup]),
                    EventHotKeyID(signature: 0x5048_4454, id: UInt32(index)), GetApplicationEventTarget(), 0,
                    &ref) == noErr,
                let ref
            else {
                failed += 1
                continue
            }
            refs.append(ref)
        }
        return failed
    }
}

enum DeskSensors {
    static var powered: Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? == "AC Power"
    }
    static var lux: Int? {
        for (name, key) in [
            ("AppleSPUVD6286", "CurrentLux"), ("AppleLMUController", "CurrentAmbientLight"),
        ] {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name))
            guard service != 0 else { continue }
            defer { IOObjectRelease(service) }
            if let number = IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?
                .takeRetainedValue() as? NSNumber,
                number.intValue >= 0
            {
                return number.intValue
            }
        }
        return nil
    }
}

enum DeskArrangement {
    static func restore(_ scene: DisplayScene) -> String? {
        let positions = scene.targets.compactMap { target -> (UUID, ScreenOrigin)? in
            target.origin.map { (target.id, $0) }
        }
        guard !positions.isEmpty else { return nil }
        let available = SceneDisplayService.displays()
        guard positions.count == available.count,
            positions.filter({ $0.1.x == 0 && $0.1.y == 0 }).count == 1,
            positions.allSatisfy({ available[$0.0]?.isAvailable == true })
        else { return "屏幕组合已变化，跳过主屏和排列" }
        if positions.allSatisfy({ pair in
            guard let screen = available[pair.0] else { return false }
            return CGDisplayBounds(screen.id).origin == CGPoint(x: Int(pair.1.x), y: Int(pair.1.y))
        }) {
            return nil
        }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else {
            return "无法创建排列配置"
        }
        var frames: [CGRect] = []
        for (id, position) in positions {
            guard let screen = available[id], screen.isAvailable else {
                CGCancelDisplayConfiguration(configuration)
                return "设备已断开"
            }
            let frame = CGRect(
                origin: CGPoint(x: Int(position.x), y: Int(position.y)),
                size: CGDisplayBounds(screen.id).size)
            guard !frames.contains(where: { $0.intersects(frame) }),
                CGConfigureDisplayOrigin(configuration, screen.id, position.x, position.y) == .success
            else {
                CGCancelDisplayConfiguration(configuration)
                return "显示区域重叠或排列不可用"
            }
            frames.append(frame)
        }
        // 每块屏幕都必须能沿相邻边连到主屏，避免导入的坐标造成鼠标无法跨屏。
        var reached = Set(frames.indices.filter { frames[$0].origin == .zero })
        while true {
            let next = frames.indices.filter { i in
                !reached.contains(i)
                    && reached.contains { j in
                        let a = frames[i]
                        let b = frames[j]
                        return a.insetBy(dx: -0.5, dy: 0).intersects(b)
                            || a.insetBy(dx: 0, dy: -0.5).intersects(b)
                    }
            }
            guard !next.isEmpty else { break }
            reached.formUnion(next)
        }
        guard reached.count == frames.count else {
            CGCancelDisplayConfiguration(configuration)
            return "屏幕之间存在空隙"
        }
        return CGCompleteDisplayConfiguration(configuration, CGConfigureOption(rawValue: 1)) == .success
            ? nil : "系统未接受排列"
    }
}
