import AppKit
import IOKit.hid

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

    static func hardware(page: UInt32, usage: UInt32) -> Int? {
        guard page == 7 else { return nil }
        switch usage {
        case 58: return -1
        case 59: return 1
        default: return nil
        }
    }

    static func target(current: Double, steps: Int, increment: Int = 5) -> Double {
        let next = current + Double(steps) * Double([1, 2, 5, 10].contains(increment) ? increment : 5)
        return min(100, max(min(current, 10), next))
    }
}

final class BrightnessKeys {
    var onVolume: ((Int) -> Void)?
    var onStep: ((Int) -> Void)?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var manager: IOHIDManager?
    private var repeating: Timer?
    private var held: Int?
    private var lastHardwareTime = -Double.infinity
    private var mediaTap: CFMachPort?
    private var mediaSource: CFRunLoopSource?
    var active: Bool { manager != nil || mediaTap != nil }
    private var hud: NSPanel?
    private var hide: DispatchWorkItem?

    func stop() {
        cancelRepeat()
        if let mediaSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), mediaSource, .commonModes) }
        if let mediaTap { CFMachPortInvalidate(mediaTap) }
        mediaSource = nil
        mediaTap = nil
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, 0)
            self.manager = nil
        }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }

    func start() {
        stop()
        let trusted = AXIsProcessTrusted()
        let canListen = CGPreflightListenEventAccess()
        if canListen { installHardwareKeys() }
        if trusted || canListen { installMediaTap(trusted: trusted) }
        if mediaTap == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
                self?.receive(event)
                return event
            }
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
                self?.receive(event)
            }
        }
        dtlog("brightness keys HID=\(manager != nil), input monitoring=\(canListen), AX=\(trusted), mediaTap=\(mediaTap != nil)")
    }

    private func installMediaTap(trusted: Bool) {
        // 仅订阅系统媒体事件，不订阅普通键盘输入，也不吞掉原事件。
        let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: trusted ? .defaultTap : .listenOnly, eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<BrightnessKeys>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = owner.mediaTap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else if type.rawValue == NSEvent.EventType.systemDefined.rawValue,
                          let key = NSEvent(cgEvent: event) {
                    owner.receive(key)
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        mediaTap = tap
        mediaSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func installHardwareKeys() {
        let manager = IOHIDManagerCreate(nil, 0)
        // Magic Keyboard 蓝牙和 USB 的厂商编号不同。仅订阅键盘页上的 F1、F2。
        let devices = [0x4c, 0x05ac].map {
            ["VendorID": $0, "PrimaryUsagePage": 1, "PrimaryUsage": 6]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, devices as CFArray)
        let elements = [58, 59].map { ["ElementUsagePage": 7, "ElementUsage": $0] }
        IOHIDManagerSetInputValueMatchingMultiple(manager, elements as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard let context, result == kIOReturnSuccess else { return }
            let element = IOHIDValueGetElement(value)
            let device = IOHIDElementGetDevice(element)
            guard (IOHIDDeviceGetProperty(device, "Built-In" as CFString) as? NSNumber)?.boolValue != true,
                  let step = BrightnessStep.hardware(page: IOHIDElementGetUsagePage(element),
                                                     usage: IOHIDElementGetUsage(element)) else { return }
            let owner = Unmanaged<BrightnessKeys>.fromOpaque(context).takeUnretainedValue()
            owner.hardwareKey(step, pressed: IOHIDValueGetIntegerValue(value) != 0)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, _ in
            if let context { Unmanaged<BrightnessKeys>.fromOpaque(context).takeUnretainedValue().cancelRepeat() }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let result = IOHIDManagerOpen(manager, 0)
        guard result == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, 0)
            dtlog("brightness HID open failed=\(result)")
            return
        }
        self.manager = manager
    }

    private func cancelRepeat() {
        repeating?.invalidate()
        repeating = nil
        held = nil
    }

    private func hardwareKey(_ step: Int, pressed: Bool) {
        if !pressed {
            if held == step { cancelRepeat() }
            return
        }
        let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn]
        guard held != step, CGEventSource.flagsState(.combinedSessionState).intersection(modifiers).isEmpty else { return }
        cancelRepeat()
        held = step
        lastHardwareTime = ProcessInfo.processInfo.systemUptime
        dtlog("brightness key HID step=\(step)")
        onStep?(step)
        // 设备断开或漏收释放事件时也限制连续调节时长。
        let timer = Timer(fire: Date().addingTimeInterval(0.45), interval: 0.16, repeats: true) { [weak self] timer in
            guard let self, self.held == step, ProcessInfo.processInfo.systemUptime - self.lastHardwareTime < 4 else {
                timer.invalidate()
                self?.cancelRepeat()
                return
            }
            self.onStep?(step)
        }
        repeating = timer
        RunLoop.main.add(timer, forMode: .default)
    }

    private func receive(_ key: NSEvent) {
        guard key.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return }
        if key.subtype.rawValue == 8, key.data1 & 0xff00 == 0x0a00, [0,1].contains(key.data1 >> 16) {
            onVolume?(key.data1 >> 16 == 0 ? 1 : -1)
            return
        }
        guard let step = BrightnessStep.decode(subtype: key.subtype.rawValue, data: key.data1) else { return }
        // 同一按键有时还会产生系统媒体事件，等待 HID 到达后去重。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self, self.localMonitor != nil || self.mediaTap != nil, self.held == nil,
                  ProcessInfo.processInfo.systemUptime - self.lastHardwareTime > 0.12 else { return }
            dtlog("brightness key media step=\(step)")
            self.onStep?(step)
        }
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


final class BrightnessBurst {
    private let lock = NSLock()
    private var target: Double
    init(_ value: Double) { target = value }
    var current: Double {
        lock.lock()
        defer { lock.unlock() }
        return target
    }
    func advance(_ steps: Int, increment: Int = 5) {
        lock.lock()
        defer { lock.unlock() }
        target = BrightnessStep.target(current: target, steps: steps, increment: increment)
    }
}
