import AppKit
import UniformTypeIdentifiers

final class DeskCoordinator: ObservableObject {
    let scenes: DisplaySceneModel
    var run: ((DisplayScene, Bool) -> Void)?
    var direct: ((DeskShortcut) -> Void)?
    var command: ((UInt32, UInt16?) -> Void)?
    var refresh: (() -> Void)?
    var readAngle: () -> Int? = { nil }
    var available: () -> Bool = { false }
    var snapshots: () -> [HiDPISnapshot] = { [] }
    var capture: (() -> DisplayScene?)?
    private let effects = DeskEffects()
    private let shortcuts = DeskShortcuts()
    private var undoApps: [String: DisplayScene] = [:]
    private var hidden: [NSRunningApplication] = []
    private var connected = Set<UUID>()
    private var powered = DeskSensors.powered
    private var angle: Int?
    private var lux: Int?
    private var minute = ""
    private var lastLightChange = Date.distantPast
    private var timer: Timer?
    private var wake: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private let axQueue = DispatchQueue(label: "displaytoggle.layout")
    @Published var message = ""
    @Published var shade = 0.0 { didSet { updateTint() } }
    @Published var warmth = 0.0 { didSet { updateTint() } }
    @Published var until: Date?
    @Published var rules: [DeskRule] = [] {
        didSet {
            if let bytes = try? JSONEncoder().encode(rules) {
                UserDefaults.standard.set(bytes, forKey: "deskRules")
            }
            register()
        }
    }
    @Published var syncBrightness = UserDefaults.standard.bool(forKey: "deskSync") {
        didSet { UserDefaults.standard.set(syncBrightness, forKey: "deskSync") }
    }
    @Published var remember = UserDefaults.standard.bool(forKey: "deskRemember") {
        didSet {
            UserDefaults.standard.set(remember, forKey: "deskRemember")
            if remember { saveMemory() }
        }
    }
    @Published var layout: [WindowSlot] = []
    @Published var privacy = false
    @Published var axBusy = false
    private var memories: [String: DisplayScene] = [:]
    private var pendingMemory: DispatchWorkItem?

    init(_ scenes: DisplaySceneModel) {
        self.scenes = scenes
        let store = UserDefaults.standard
        if let data = store.data(forKey: "deskRules"),
            let value = try? JSONDecoder().decode([DeskRule].self, from: data)
        {
            rules = value
        }
        if let data = store.data(forKey: "deskLayouts"),
            let value = try? JSONDecoder().decode([WindowSlot].self, from: data)
        {
            layout = value
        }
        if let data = store.data(forKey: "deskMemories"),
            let value = try? JSONDecoder().decode([String: DisplayScene].self, from: data)
        {
            memories = value
        }
    }

    func start() {
        shortcuts.action = { [weak self] i in
            guard let self, self.rules.indices.contains(i) else { return }
            self.fire(self.rules[i])
        }
        register()
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
        ] {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    guard let self,
                        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                        let key = app.bundleIdentifier
                    else { return }
                    if name == NSWorkspace.didLaunchApplicationNotification {
                        self.trigger(.app, bundle: key)
                    } else if let scene = self.undoApps.removeValue(forKey: key) {
                        self.run?(scene, true)
                    }
                })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.poll()
        }
        timer?.tolerance = 0.6
    }

    func stop() {
        timer?.invalidate()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        _ = shortcuts.install([])
        restoreHidden()
        _ = effects.awake(0)
    }

    func register() {
        let failed = shortcuts.install(rules)
        if failed > 0 { message = "\(failed) 个快捷键冲突，请换一个组合" }
    }

    func reconcile() {
        let valid = Set(scenes.presets.map(\.id))
        var updated = rules.filter { $0.direct || valid.contains($0.scene) }
        for i in updated.indices where updated[i].exitScene.map({ !valid.contains($0) }) == true {
            updated[i].exitScene = nil
        }
        if rules != updated { rules = updated }
        refresh?()
    }

    private func poll() {
        if let until, until <= Date() { self.until = nil }
        guard rules.contains(where: { $0.enabled }) else { return }
        let next = DeskSensors.powered
        if next != powered {
            powered = next
            trigger(next ? .power : .battery)
        }
        let now = Date()
        let stamp = Int(now.timeIntervalSince1970 / 60)
        let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
        let time = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if minute != String(stamp) {
            minute = String(stamp)
            trigger(.clock, where: { $0.minute == time })
        }
        let value = readAngle()
        trigger(.angle, where: { $0.crossed(self.angle, value) })
        angle = value
        if rules.contains(where: { $0.enabled && [.light, .dim].contains($0.trigger) }) {
            let light = DeskSensors.lux
            if Date().timeIntervalSince(lastLightChange) >= 30 {
                for event in [DeskTrigger.light, .dim] {
                    if trigger(event, where: { $0.crossed(self.lux, light) }) { lastLightChange = Date() }
                }
                lux = light
            }
        }
    }

    // 同一台显示器的已确认接口共用记忆。多台设备同时在线时不合并标识。
    private func aliases(_ id: UUID) -> Set<UUID> {
        var all: Set<UUID> = [id]
        for target in scenes.presets.flatMap(\.targets) {
            let ids = Set([target.id] + (target.ports ?? []))
            if ids.contains(id) && ids.intersection(connected).count < 2 { all.formUnion(ids) }
        }
        return all
    }
    private var knownScreens: Set<UUID> { Set(connected.flatMap { aliases($0) }) }
    private var signature: String { connected.map(\.uuidString).sorted().joined(separator: ",") }
    private func memory() -> DisplayScene? {
        if let exact = memories[signature] { return exact }
        let matches = memories.values.filter { scene in
            let ids = scene.targets.compactMap { $0.hardware == nil ? nil : $0.id }
            return ids.count == connected.count && !ids.isEmpty && Set(ids).isSubset(of: knownScreens)
        }
        guard matches.count == 1, var scene = matches.first else { return nil }
        for i in scene.targets.indices where scene.targets[i].hardware != nil {
            scene.targets[i].ports = Array(aliases(scene.targets[i].id))
        }
        return scene
    }

    func topology(_ devices: [HiDPISnapshot]) {
        if shade > 0 || warmth > 0 { updateTint() }
        let ids = Set(devices.compactMap { $0.display.uuid })
        let added = ids.subtracting(connected)
        if ids != connected { pendingMemory?.cancel() }
        connected = ids
        if !added.isEmpty { schedule(.connect, added: added) }
    }

    func schedule(_ event: DeskTrigger, added: Set<UUID> = []) {
        wake?.cancel()
        pendingMemory?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.available() else { return }
            if self.trigger(
                event,
                where: { rule in
                    event != .connect
                        || (rule.screen.map { !self.aliases($0).isDisjoint(with: added) } ?? !added.isDisjoint(
                            with: self.connected))
                })
            {
                return
            }
            if self.remember, let scene = self.memory() {
                self.run?(scene, true)
            } else {
                self.saveMemory()
            }
        }
        wake = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func saveMemory() {
        guard remember, !connected.isEmpty else { return }
        pendingMemory?.cancel()
        let key = signature
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.remember, self.signature == key, self.available(),
                var scene = self.capture?()
            else { return }
            scene.options?.awakeMinutes = 0
            self.memories[key] = scene
            if let data = try? JSONEncoder().encode(self.memories) {
                UserDefaults.standard.set(data, forKey: "deskMemories")
            }
        }
        pendingMemory = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    @discardableResult
    private func trigger(
        _ event: DeskTrigger, bundle: String = "", where test: (DeskRule) -> Bool = { _ in true }
    ) -> Bool {
        guard !rules.isEmpty else { return false }
        guard
            let r = rules.first(where: {
                $0.accepts(event, screens: knownScreens, powered: powered, bundle: bundle) && test($0)
            })
        else { return false }
        fire(r)
        return true
    }

    private func fire(_ r: DeskRule) {
        if r.direct, let choice = r.shortcut {
            direct?(choice)
            return
        }
        guard available(), let scene = scenes.presets.first(where: { $0.id == r.scene }) else {
            message = "设备忙或场景不可用，已跳过"
            return
        }
        if r.trigger == .app {
            undoApps[r.app] = scenes.presets.first { $0.id == r.exitScene } ?? capture?()
        }
        message = "\(r.trigger.rawValue) · \(scene.name)"
        run?(scene, r.trigger != .shortcut)
    }

    func updateTint() { effects.tint(shade: shade, warmth: warmth) }
    func awake(_ minutes: Int) {
        if effects.awake(minutes) {
            until = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes) * 60)
        } else {
            message = "无法设置防休眠"
        }
    }

    func apply(_ options: DeskOptions, aliases: [UUID: UUID]) {
        shade = options.shade
        warmth = options.warmth
        awake(options.awakeMinutes)
        // 记忆恢复和其他场景不能擅自显示投屏时主动隐藏的窗口。
        if !options.hideApps.isEmpty { hide(options.hideApps) }
        if !options.windows.isEmpty { windows(slots: options.windows, aliases: aliases) }
    }

    func hide(_ bundles: [String]) {
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && bundles.contains(app.bundleIdentifier ?? "")
            && app.processIdentifier != getpid() && !app.isHidden
        {
            if app.hide() { hidden.append(app) }
        }
        privacy = !hidden.isEmpty
        message = "已隐藏 \(hidden.count) 个应用，可随时恢复"
    }
    func restoreHidden() {
        hidden.forEach { _ = $0.unhide() }
        hidden.removeAll()
        privacy = false
    }

    func windows(
        save: Bool = false, slots: [WindowSlot]? = nil, lostOnly: Bool = false,
        aliases: [UUID: UUID] = [:]
    ) {
        guard !axBusy else { return }
        guard AXIsProcessTrusted() else {
            message = "请允许屏衡使用辅助功能，再重试"
            DeskWindows.request()
            return
        }
        guard let main = NSScreen.main else { return }
        axBusy = true
        let apps = NSWorkspace.shared.runningApplications
        let screens = NSScreen.screens
        var map: [UUID: CGRect] = [:]
        for screen in screens {
            if let id = DisplayInfo.uuid(screen.screenID) { map[id] = screen.desktopBounds }
        }
        for (old, new) in aliases { map[old] = map[new] }
        let bounds = map
        let fallback = main.desktopBounds
        axQueue.async {
            let items = DeskWindows.list(apps)
            let report =
                save
                ? ""
                : DeskWindows.restore(
                    items, slots: slots, screens: bounds, fallback: fallback, lostOnly: lostOnly)
            DispatchQueue.main.async {
                self.axBusy = false
                if save {
                    let slots = DeskWindows.capture(items, screens: screens)
                    guard !slots.isEmpty else {
                        self.message = "未读取到可保存的普通窗口"
                        return
                    }
                    self.layout = slots
                    UserDefaults.standard.set(try? JSONEncoder().encode(slots), forKey: "deskLayouts")
                    self.message = "已保存 \(slots.count) 个窗口"
                } else {
                    self.message = report
                }
            }
        }
    }

    func backup(importing: Bool, previous: Bool = false) {
        let archive = DeskBackup(scenes: scenes.presets, rules: rules)
        do {
            if !importing {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "屏衡场景与规则.json"
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try JSONEncoder().encode(archive).write(to: url, options: .atomic)
                message = "已导出场景和规则"
                return
            }
            let data: Data
            if previous {
                guard let stored = UserDefaults.standard.data(forKey: "deskBeforeImport") else {
                    message = "没有导入前的副本"
                    return
                }
                data = stored
            } else {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                data = try Data(contentsOf: url, options: .mappedIfSafe)
            }
            guard data.count < 5_000_000 else {
                message = "文件过大"
                return
            }
            let incoming = try JSONDecoder().decode(DeskBackup.self, from: data)
            guard incoming.valid() else {
                message = "备份格式或内容无效"
                return
            }
            let alert = NSAlert()
            alert.messageText = "用 \(incoming.scenes.count) 个场景和 \(incoming.rules.count) 条规则替换当前配置？"
            alert.informativeText = "导入的规则默认关闭。现有配置会在本机留存一份副本。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "替换")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            UserDefaults.standard.set(try JSONEncoder().encode(archive), forKey: "deskBeforeImport")
            if let issue = scenes.restore(incoming) {
                message = issue
                return
            }
            rules = incoming.rules.map {
                var r = $0
                r.enabled = false
                return r
            }
            reconcile()
            message = "已导入，请检查后启用规则"
        } catch { message = error.localizedDescription }
    }
}
