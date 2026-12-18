import AppKit
import SwiftUI

typealias DeskLocal<Value> = SwiftUI.State<Value>

private struct PorcelainDisplay: View {
    let laptop: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @DeskLocal private var risen = false
    @DeskLocal private var hovering = false

    var body: some View {
        GeometryReader { proxy in
            let h = proxy.size.height
            let w = proxy.size.width
            let rim = min(7, h * 0.045)
            let shape = RoundedRectangle(cornerRadius: rim * 1.55)
            ZStack(alignment: .top) {
                DisplayWallpaper(height: h, risen: risen, hovering: hovering)
                if laptop {
                    RoundedRectangle(cornerRadius: rim / 2).fill(Color(white: 0.09)).frame(
                        width: w * 0.13, height: rim * 2)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color(white: 0.09), lineWidth: rim))
            .overlay(shape.strokeBorder(Color(white: 0.63), lineWidth: 1))
            .overlay(alignment: .bottom) {
                if laptop {
                    Capsule().fill(
                        LinearGradient(colors: [.gray, .white, .gray], startPoint: .top, endPoint: .bottom)
                    )
                    .frame(width: w * 1.12, height: rim * 1.15).offset(y: rim * 0.8)
                } else {
                    VStack(spacing: 0) {
                        Rectangle().fill(Color.gray.gradient).frame(width: w * 0.16, height: rim * 1.5)
                        Capsule().fill(.gray).frame(width: w * 0.38, height: 2)
                    }.offset(y: rim * 1.5 + 2)
                }
            }
            .shadow(color: .black.opacity(0.18), radius: 7, y: 6)
        }
        .scaleEffect(hovering && !reduced ? 1.035 : 1)
        .onAppear { withAnimation(reduced ? nil : .easeOut(duration: 0.75)) { risen = true } }
        .onHover { inside in
            guard !reduced else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) { hovering = inside }
        }
    }
}

struct ScreenMap: View {

    var body: some View {
        let screens = NSScreen.screens
        let union = screens.reduce(CGRect.null) { $0.union($1.frame) }
        let main = CGMainDisplayID()
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                Label("主显示器", systemImage: "display").font(.callout.weight(.medium)).foregroundStyle(Color.deskTint)
                Text(
                    CGDisplayIsBuiltin(main) != 0
                        ? "MacBook 内屏" : screens.first(where: { $0.screenID == main })?.localizedName ?? "外接显示器"
                )
                .font(.system(size: 22, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                if let mode = CGDisplayCopyDisplayMode(main) {
                    Text(
                        "\(mode.width) × \(mode.height)" + (mode.pixelWidth > mode.width ? "  ·  HiDPI" : "")
                            + (mode.refreshRate > 0 ? String(format: "  ·  %.1f Hz", mode.refreshRate) : "")
                    )
                    .monospacedDigit().foregroundStyle(.secondary)
                }
                if screens.count > 1 {
                    Text("白线标记主屏，点按屏幕可移入鼠标。").font(.callout).foregroundStyle(.secondary)
                }
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("排列显示器", systemImage: "arrow.up.right").labelStyle(.titleAndIcon)
                }.buttonStyle(.link)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 28)
            GeometryReader { proxy in
                let w = proxy.size.width
                let h = proxy.size.height
                let scale = min((w - 52) / max(1, union.width), (h - 42) / max(1, union.height))
                ForEach(screens, id: \.screenID) { screen in
                    let f = screen.frame
                    Button {
                        let bounds = CGDisplayBounds(screen.screenID)
                        CGWarpMouseCursorPosition(CGPoint(x: bounds.midX, y: bounds.midY))
                    } label: {
                        PorcelainDisplay(laptop: CGDisplayIsBuiltin(screen.screenID) != 0)
                            .frame(width: max(12, f.width * scale - 12), height: max(12, f.height * scale - 9))
                    }.buttonStyle(.plain)
                        .overlay(alignment: .top) {
                            if screens.count > 1 && screen.screenID == main {
                                Capsule().fill(.white).frame(height: 3).padding(.horizontal, 9).padding(.top, 8)
                                    .allowsHitTesting(false)
                            }
                        }
                        .accessibilityLabel("将鼠标移到" + screen.localizedName)
                        .help("点按定位鼠标 · " + screen.localizedName)
                        .position(
                            x: w / 2 + (f.midX - union.midX) * scale, y: h / 2 - (f.midY - union.midY) * scale - 3)
                }
            }
        }.frame(height: 164)
            .background(
                LinearGradient(
                    colors: [Color(white: 0.979), Color(red: 0.91, green: 0.94, blue: 1)], startPoint: .leading,
                    endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct SceneTileStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @DeskLocal private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.tide.opacity(hovering ? 0.09 : 0.04), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.tide.opacity(hovering ? 0.32 : 0.07)))
            .scaleEffect(configuration.isPressed && !reduced ? 0.975 : 1)
            .onHover { hovering = $0 }
            .animation(reduced ? nil : .easeOut(duration: 0.17), value: hovering)
            .animation(reduced ? nil : .spring(response: 0.22), value: configuration.isPressed)
    }
}

struct DeskHome: View {
    @ObservedObject var model: DisplaySettingsModel
    @ObservedObject var desk: DeskCoordinator
    @ObservedObject var scenes: DisplaySceneModel
    let policy: () -> Void
    let external: () -> Void
    let edit: (Bool) -> Void

    var body: some View {
        let state = model.state
        VStack(alignment: .leading, spacing: 17) {
            ScreenMap()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(state.builtinActive ? "内屏已开启" : "内屏已关闭", systemImage: "laptopcomputer")
                        .font(.headline)
                    Spacer()
                    Button("设置切换方式", action: policy).buttonStyle(.link)
                    Button(state.builtinActive ? "关闭内屏" : "打开内屏") {
                        model.actions.setBuiltin(!state.builtinActive)
                    }.disabled(!state.canToggleBuiltin)
                }
                Text(state.policySummary)
                Text(state.builtinHint).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("外接显示器", systemImage: "display").font(.headline)
                    Spacer()
                    if state.displays.isEmpty && state.externalCount > 0 && state.displaysLoaded {
                        Button("重新读取", action: model.actions.refreshDisplays).disabled(state.hardwareReading)
                    }
                    Button("分辨率与刷新率", action: external).buttonStyle(.link)
                }
                if state.displays.isEmpty {
                    Text(state.externalHint).foregroundStyle(.secondary)
                }
                ForEach(state.displays) { display in
                    HStack {
                        Text(display.name).lineLimit(1)
                        Spacer()
                        Text(display.current.title).monospacedDigit().foregroundStyle(.secondary)
                    }
                    if let brightness = display.hardware.first(where: { $0.id == DDCFeature.brightness.rawValue }) {
                        HardwareSliderRow(control: brightness, busy: display.hardwareBusy) { value in
                            model.actions.setHardware(display.id, brightness.id, value)
                        }
                    } else {
                        Text(display.hardwareMessage ?? "未读到亮度，请检查显示器的 DDC/CI 设置。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Label("常用场景", systemImage: "rectangle.on.rectangle").font(.headline)
                    Text(scenes.presets.isEmpty ? "保存当前亮度和色彩，下次一键切换。" : "点按场景即可应用。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(scenes.presets.isEmpty ? "日间与夜间模板" : "管理场景") { edit(false) }.buttonStyle(.link)
                if scenes.presets.isEmpty {
                    Button("从当前显示新建") { edit(true) }
                        .buttonStyle(.borderedProminent).disabled(scenes.isApplying)
                }
            }
            if !scenes.presets.isEmpty {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 12), count: min(2, scenes.presets.count)),
                    spacing: 10
                ) {
                    ForEach(scenes.presets) { item in
                        Button {
                            desk.run?(item, false)
                        } label: {
                            HStack(spacing: 10) {
                                Image(
                                    systemName: item.name.contains("夜")
                                        ? "moon.stars.fill"
                                        : (item.name.contains("日") ? "sun.max.fill" : "rectangle.on.rectangle")
                                )
                                .foregroundStyle(Color.tide).font(.title3)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name).fontWeight(.medium).lineLimit(1)
                                    Text(item.targets.first?.description ?? item.options?.summary ?? "工作区").font(
                                        .caption
                                    ).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if scenes.applyingID == item.id {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "play.fill").font(.caption).foregroundStyle(Color.tide)
                                }
                            }.padding(16)
                        }.buttonStyle(SceneTileStyle()).disabled(scenes.isApplying)
                    }
                }
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Label("记住工作区", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                    Text("接回相同屏幕或唤醒时，恢复亮度、色彩、模式和排列。匹配的自动化优先。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("记住工作区", isOn: $desk.remember).labelsHidden().toggleStyle(.switch)
            }
            WindowTools(desk: desk)
            AwakeRow(desk: desk)
        }
    }
}

struct WindowTools: View {
    @ObservedObject var desk: DeskCoordinator
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("窗口布局", systemImage: "macwindow.on.rectangle").font(.headline)
                Spacer()
                if desk.axBusy { ProgressView().controlSize(.small) }
                Text(desk.layout.isEmpty ? "尚未保存" : "已记录 \(desk.layout.count) 个窗口").foregroundStyle(
                    .secondary)
            }
            HStack {
                Button("保存当前布局") { desk.windows(save: true) }
                Button("恢复布局") { desk.windows(slots: desk.layout) }.disabled(desk.layout.isEmpty)
                Button("召回全部") { desk.windows() }
                Button("找回屏外窗口") { desk.windows(lostOnly: true) }
            }.disabled(desk.axBusy)
            Text("需要辅助功能权限。按应用和窗口顺序匹配普通窗口，跳过最小化和全屏窗口。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct AwakeRow: View {
    @ObservedObject var desk: DeskCoordinator
    var body: some View {
        HStack {
            Label("保持唤醒", systemImage: "cup.and.saucer").font(.headline)
            Spacer()
            if let end = desk.until {
                Text("至 " + end.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary)
                Button("结束") { desk.awake(0) }
            } else {
                Menu("选择时长") {
                    ForEach([15, 30, 60, 120, 240], id: \.self) { n in Button("\(n) 分钟") { desk.awake(n) } }
                }.fixedSize()
            }
        }
    }
}

private var regularApps: [NSRunningApplication] {
    NSWorkspace.shared.runningApplications.filter {
        $0.activationPolicy == .regular && $0.processIdentifier != getpid()
            && $0.bundleIdentifier != nil
    }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
}

struct PrivacyApps: View {
    @Binding var bundles: [String]
    var body: some View {
        Menu("选择应用（\(bundles.count)）") {
            ForEach(regularApps, id: \.processIdentifier) { app in
                if let id = app.bundleIdentifier {
                    Toggle(
                        app.localizedName ?? id,
                        isOn: Binding(
                            get: { bundles.contains(id) },
                            set: { add in
                                if add { bundles.append(id) } else { bundles.removeAll { $0 == id } }
                            }))
                }
            }
            Divider()
            Button("清空选择") { bundles = [] }
        }.fixedSize()
    }
}

struct DeskTools: View {
    @ObservedObject var desk: DeskCoordinator
    @DeskLocal private var apps: [String] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            Text("柔光与色温").font(.title3.bold())
            Slider(value: $desk.shade, in: 0...0.65) { Label("调暗", systemImage: "moon") }
            Slider(value: $desk.warmth, in: 0...0.45) { Label("暖色", systemImage: "sun.horizon") }
            HStack {
                Text("柔光覆盖所有屏幕，不改写硬件亮度或色彩文件。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("还原") {
                    desk.shade = 0
                    desk.warmth = 0
                }
            }
            Divider()
            DisplayStudioTools()
            Divider()
            Text("投屏前隐藏应用").font(.title3.bold())
            HStack {
                PrivacyApps(bundles: $apps)
                Button("隐藏所选") { desk.hide(apps) }.disabled(apps.isEmpty)
                Button("恢复显示") { desk.restoreHidden() }.disabled(!desk.privacy)
            }
            Text("只隐藏当前窗口，重新打开应用或收到通知时仍可能出现在画面中。").foregroundStyle(.secondary)
            Divider()
            AwakeRow(desk: desk)
            Divider()
            WindowTools(desk: desk)
            Divider()
            HStack {
                Label("场景与规则", systemImage: "externaldrive")
                Spacer()
                Button("恢复导入前副本") { desk.backup(importing: true, previous: true) }
                Button("导入…") { desk.backup(importing: true) }
                Button("导出…") { desk.backup(importing: false) }
            }
        }
    }
}

struct QuickDesk: View {
    @ObservedObject var model: DisplaySettingsModel
    @ObservedObject var desk: DeskCoordinator
    @ObservedObject var scenes: DisplaySceneModel
    let settings: () -> Void
    let apply: (UUID) -> Void
    private func hasRateChoice(_ display: SettingsDisplay) -> Bool {
        display.restriction == nil && display.refreshRates.contains { !$0.matches(display.current) }
    }

    private var displayListHeight: CGFloat {
        let height = model.state.displays.reduce(CGFloat.zero) { total, display in
            let messages = [display.hardwareMessage, display.restriction].compactMap { $0 }.count
            return total + 82 + CGFloat(58 * display.hardware.count + 32 * messages)
                + (hasRateChoice(display) ? 32 * CGFloat((display.refreshRates.count + 2) / 3) : 0)
        }
        return min(300, height)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("屏衡", systemImage: "display.2").font(.title3.bold())
                Spacer()
                Button(action: settings) { Label("设置…", systemImage: "gearshape") }.buttonStyle(.link)
            }
            Toggle(
                "MacBook 内屏",
                isOn: Binding(get: { model.state.builtinActive }, set: model.actions.setBuiltin)
            )
            .toggleStyle(.switch).disabled(!model.state.canToggleBuiltin)
            Text(model.state.builtinHint).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.state.displays.isEmpty {
                Text(model.state.externalHint).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(model.state.displays) { display in
                            Divider()
                            Text(display.name).font(.headline)
                            Text(display.current.title).foregroundStyle(.secondary)
                            if let message = display.hardwareMessage {
                                Text(message).font(.callout).foregroundStyle(.secondary)
                            }
                            if let reason = display.restriction {
                                Text(reason).font(.callout).foregroundStyle(.secondary)
                            }
                            ForEach(display.hardware) { control in
                                HardwareSliderRow(control: control, busy: display.hardwareBusy) { value in
                                    model.actions.setHardware(display.id, control.id, value)
                                }
                            }
                            if hasRateChoice(display) {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                                    ForEach(display.refreshRates.indices, id: \.self) { index in
                                        let mode = display.refreshRates[index]
                                        Button(mode.refreshTitle) {
                                            model.actions.selectDisplayMode(display.id, mode)
                                        }
                                        .disabled(
                                            mode.matches(display.current) || display.restriction != nil
                                                || model.state.displayModeBusy)
                                    }
                                }
                            }
                        }
                    }
                }.frame(height: displayListHeight)
            }
            Divider()
            if !scenes.presets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(scenes.presets) { p in Button(p.name) { apply(p.id) } } }
                }.frame(height: 26).disabled(scenes.isApplying)
            }
            AwakeRow(desk: desk)
            if desk.privacy { Button("恢复隐藏的应用") { desk.restoreHidden() } }
            if desk.shade > 0 || desk.warmth > 0 {
                Button("关闭柔光") {
                    desk.shade = 0
                    desk.warmth = 0
                }
            }
            HStack {
                Button("找回屏外窗口") { desk.windows(lostOnly: true) }
                Spacer()
                Text("右键图标查看全部操作").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(18).frame(width: 340).background(Color.white).tint(.deskTint).environment(\.colorScheme, .light)
    }
}

struct RulePage: View {
    @ObservedObject var desk: DeskCoordinator
    @ObservedObject var scenes: DisplaySceneModel
    @DeskLocal private var draft: DeskRule?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("触发顺序").font(.title3.bold())
                Spacer()
                Button {
                    if let first = scenes.presets.first {
                        draft = DeskRule(scene: first.id)
                    } else {
                        draft = DeskRule(trigger: .shortcut, scene: UUID(), shortcut: .panel)
                    }
                } label: {
                    Label("新建规则", systemImage: "plus")
                }.buttonStyle(.borderedProminent)
            }
            if desk.rules.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 38)).foregroundStyle(
                        Color.tide)
                    Text(scenes.presets.isEmpty ? "从一个快捷键开始，也可以先创建场景" : "让场景在合适的时候自动切换").font(.headline)
                    Text("例如每天 22:00 启用夜间场景，或在打开游戏时切换到高刷新率。")
                        .foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 55)
                    .background(Color.tide.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
            }
            ForEach(desk.rules) { rule in
                HStack(spacing: 14) {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { rule.enabled },
                            set: { value in
                                if let i = desk.rules.firstIndex(where: { $0.id == rule.id }) {
                                    desk.rules[i].enabled = value
                                }
                            })
                    ).labelsHidden().toggleStyle(.switch)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(label(rule)).font(.headline)
                        Text(
                            rule.direct
                                ? rule.shortcut?.rawValue ?? ""
                                : scenes.presets.first(where: { $0.id == rule.scene })?.name ?? "场景已移除"
                        ).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("编辑") { draft = rule }
                    Menu {
                        Button("移至最前") { desk.rules = [rule] + desk.rules.filter { $0.id != rule.id } }
                        Button("删除", role: .destructive) { desk.rules.removeAll { $0.id == rule.id } }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                Divider()
            }
            Text("同一事件按列表顺序执行第一条匹配规则。仅剩一块屏幕时，模式变更需确认；未确认会自动还原。")
                .font(.callout).foregroundStyle(.secondary)
        }.sheet(item: $draft) { initial in
            RuleForm(desk: desk, scenes: scenes, rule: initial)
        }
    }

    private func label(_ rule: DeskRule) -> String {
        switch rule.trigger {
        case .app: return "启动 " + rule.app
        case .clock: return String(format: "每天 %02d:%02d", rule.minute / 60, rule.minute % 60)
        case .shortcut: return ["⌥⌘", "⌃⌥", "⇧⌘"][max(0, min(2, rule.keyGroup))] + String(rule.key)
        case .angle: return "开盖达到 \(rule.threshold)°"
        case .dim, .light: return "\(rule.trigger.rawValue) · \(rule.threshold) lx"
        default: return rule.trigger.rawValue
        }
    }
}

private struct RuleForm: View {
    @ObservedObject var desk: DeskCoordinator
    @ObservedObject var scenes: DisplaySceneModel
    @DeskLocal var rule: DeskRule
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("自动化规则").font(.title2.bold())
            Picker("触发条件", selection: $rule.trigger) {
                ForEach(DeskTrigger.allCases, id: \.self) { event in Text(event.rawValue).tag(event) }
            }
            fields
            if rule.trigger != .shortcut {
                Picker("外屏条件", selection: $rule.screen) {
                    Text("不限设备").tag(nil as UUID?)
                    ForEach(desk.snapshots(), id: \.display) { d in
                        Text("\(d.name) · #\(d.display.id)").tag(d.display.uuid)
                    }
                    if let id = rule.screen, !desk.snapshots().contains(where: { $0.display.uuid == id }) {
                        Text("原设备暂离线").tag(Optional(id))
                    }
                }
                if rule.trigger != .battery { Toggle("仅接电源时", isOn: $rule.pluggedOnly) }
            }
            Divider()
            if rule.trigger == .shortcut {
                Picker("操作", selection: $rule.shortcut) {
                    if !scenes.presets.isEmpty { Text("应用场景").tag(nil as DeskShortcut?) }
                    ForEach(DeskShortcut.allCases, id: \.self) { action in
                        Text(action.rawValue).tag(Optional(action))
                    }
                }
            }
            if !rule.direct {
                if scenes.presets.isEmpty {
                    Text("请先到场景预设页新建场景。")
                } else {
                    Picker("应用场景", selection: $rule.scene) {
                        ForEach(scenes.presets) { p in Text(p.name).tag(p.id) }
                    }
                }
            }
            if rule.trigger == .app {
                Picker("应用退出后", selection: $rule.exitScene) {
                    Text("恢复之前的显示配置").tag(nil as UUID?)
                    ForEach(scenes.presets) { p in Text(p.name).tag(Optional(p.id)) }
                }
            }
            Toggle("启用规则", isOn: $rule.enabled)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if rule.trigger != .app { rule.exitScene = nil }
                    if rule.trigger == .battery { rule.pluggedOnly = false }
                    if rule.trigger == .shortcut {
                        rule.screen = nil
                        rule.pluggedOnly = false
                    }
                    if let index = desk.rules.firstIndex(where: { $0.id == rule.id }) {
                        desk.rules[index] = rule
                    } else {
                        desk.rules.append(rule)
                    }
                    dismiss()
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(
                        (rule.trigger == .app && rule.app.isEmpty) || (!rule.direct && scenes.presets.isEmpty)
                    )
                    .onAppear {
                        if !scenes.presets.contains(where: { $0.id == rule.scene }),
                            let first = scenes.presets.first
                        {
                            rule.scene = first.id
                        }
                    }
            }
        }.padding(26).frame(width: 460)
    }

    @ViewBuilder var fields: some View {
        switch rule.trigger {
        case .clock:
            DatePicker(
                "时间",
                selection: Binding(
                    get: {
                        Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(rule.minute) * 60)
                    },
                    set: { date in
                        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                        rule.minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                    }), displayedComponents: .hourAndMinute)
        case .shortcut:
            HStack {
                Picker("组合键", selection: $rule.keyGroup) {
                    Text("⌥⌘").tag(0)
                    Text("⌃⌥").tag(1)
                    Text("⇧⌘").tag(2)
                }
                Picker("数字", selection: $rule.key) { ForEach(1..<10) { n in Text(String(n)).tag(n) } }
            }
        case .app:
            HStack {
                Text(rule.app.isEmpty ? "尚未选择应用" : rule.app).lineLimit(1)
                Spacer()
                Button("选择应用…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.application]
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    if panel.runModal() == .OK, let url = panel.url,
                        let id = Bundle(url: url)?.bundleIdentifier
                    {
                        rule.app = id
                    }
                }
            }
        case .angle: Stepper("角度 \(rule.threshold)°", value: $rule.threshold, in: 1...180)
        case .light, .dim:
            Stepper("阈值 \(rule.threshold) lx", value: $rule.threshold, in: 1...5000, step: 10)
            if let lux = DeskSensors.lux {
                Text("当前传感器读数  \(lux) lx").foregroundStyle(.secondary)
            } else {
                Text("当前没有可读取的环境光数据，此规则暂不会触发。").foregroundStyle(.orange)
            }
        default: EmptyView()
        }
    }
}

struct SceneExtras: View {
    @ObservedObject var desk: DeskCoordinator
    @Binding var draft: DisplayScene
    @DeskLocal var options: DeskOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("工作区").font(.headline)
                Spacer()
                Button("记录当前排列和主屏") {
                    for i in draft.targets.indices {
                        guard
                            let s = NSScreen.screens.first(where: {
                                DisplayInfo.uuid($0.screenID) == draft.targets[i].id
                            })
                        else { continue }
                        let point = CGDisplayBounds(s.screenID).origin
                        draft.targets[i].origin = ScreenOrigin(x: Int32(point.x), y: Int32(point.y))
                    }
                }
                if draft.targets.contains(where: { $0.origin != nil }) {
                    Button("清除排列") { for i in draft.targets.indices { draft.targets[i].origin = nil } }
                }
            }
            Picker("内屏状态", selection: $options.builtin) {
                Text("保持当前").tag(nil as Bool?)
                Text("开启").tag(Optional(true))
                Text("关闭").tag(Optional(false))
            }.pickerStyle(.segmented)
            Toggle(
                "恢复已保存的窗口布局（\(options.windows.isEmpty ? desk.layout.count : options.windows.count) 个）",
                isOn: Binding(
                    get: { !options.windows.isEmpty }, set: { options.windows = $0 ? desk.layout : [] }
                )
            ).disabled(desk.layout.isEmpty && options.windows.isEmpty)
            HStack {
                Picker("防休眠", selection: $options.awakeMinutes) {
                    Text("关闭").tag(0)
                    ForEach([15, 30, 60, 120, 240], id: \.self) { n in Text("\(n) 分钟").tag(n) }
                }
                Text("隐藏")
                PrivacyApps(bundles: $options.hideApps)
            }
            Slider(value: $options.shade, in: 0...0.65) { Text("调暗") }
            Slider(value: $options.warmth, in: 0...0.45) { Text("暖色") }
        }.onChange(of: options) { value in draft.options = value }
    }
}

struct SceneModes: View {
    @Binding var target: SceneDisplayTarget
    let snapshot: HiDPISnapshot
    @DeskLocal private var modes: [HiDPIMode] = []
    var body: some View {
        VStack(alignment: .leading) {
            Menu(target.mode.map { ($0.isHiDPI ? "HiDPI  " : "") + $0.title } ?? "分辨率和刷新率 · 保持当前") {
                Button("保持当前") { target.mode = nil }
                Button("当前模式 · " + snapshot.current.title) { target.mode = snapshot.current }
                ForEach(snapshot.hiDPI + snapshot.loDPI, id: \.number) { item in
                    Menu("\(item.isHiDPI ? "HiDPI" : "普通")  \(item.width)×\(item.height)") {
                        ForEach(ModeCatalog.group(modes, current: item).refreshRates, id: \.number) { m in
                            Button(m.refreshTitle) { target.mode = m }
                        }
                    }
                }
            }
        }.task {
            let d = snapshot.display
            modes = await Task.detached { HiDPIService.modes(for: d) }.value
        }
    }
}
