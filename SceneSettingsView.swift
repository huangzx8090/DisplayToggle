import SwiftUI

func confirmSceneDevice(_ target: SceneDisplayTarget, _ device: SceneDevice) -> Bool {
    let alert = NSAlert()
    alert.messageText = "这是预设中的「\(target.name)」吗？"
    alert.informativeText = "当前接口的设备标识不同，无法用序列号确认。若只是更换了接口，可关联当前「\(device.name)」，保留原有亮度和色彩选项。"
    alert.addButton(withTitle: "关联此接口")
    alert.addButton(withTitle: "跳过").keyEquivalent = "\u{1b}"
    NSApp.activate(ignoringOtherApps: true)
    return alert.runModal() == .alertFirstButtonReturn
}

private typealias SceneViewState<Value> = SwiftUI.State<Value>

struct SceneSettingsActions {
    let readDisplays: @MainActor () async -> [SceneDisplaySettings]
    let apply: (UUID) -> Void
    let didEdit: () -> Void
}

private struct SceneEditorSession: Identifiable {
    let draft: DisplayScene
    let displays: [SceneDisplaySettings]
    let isNew: Bool

    var id: UUID { draft.id }
}

struct SceneSettingsView: View {
    @ObservedObject var model: DisplaySceneModel
    let actions: SceneSettingsActions
    @ObservedObject var desk: DeskCoordinator
    @Binding var createScene: Bool
    @SceneViewState<SceneEditorSession?> private var editor: SceneEditorSession? = nil
    @SceneViewState<DisplayScene?> private var deleting: DisplayScene? = nil
    @SceneViewState<Bool> private var reading = false
    @SceneViewState<String?> private var message: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                if reading {
                    ProgressView().controlSize(.small)
                    Text("正在读取显示设置…").foregroundStyle(.secondary)
                }
                Spacer()
                if model.presets.isEmpty {
                    Button { openEditor(template: .current) } label: {
                        Label("从当前显示新建", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(reading || model.isApplying)
                } else {
                    Menu {
                        Button("从当前显示新建") { openEditor(template: .current) }
                        Button("从日间模板新建") { openEditor(template: .day) }
                        Button("从夜间模板新建") { openEditor(template: .night) }
                    } label: {
                        Label("新建预设", systemImage: "plus")
                    }
                    .fixedSize()
                    .disabled(reading || model.isApplying)
                }
            }
            if model.presets.isEmpty {
                HStack(spacing: 14) {
                    template(.day, title: "日间", brightness: "70%", icon: "sun.max")
                    template(.night, title: "夜间", brightness: "25%", icon: "moon")
                }
                .disabled(reading || model.isApplying)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.presets) { preset in
                        Divider()
                        row(preset)
                    }
                    Divider()
                }
            }
            if let message {
                Label(message, systemImage: "exclamationmark.circle")
                    .fixedSize(horizontal: false, vertical: true)
            } else if let result = model.lastReport {
                VStack(alignment: .leading, spacing: 7) {
                    Label(result.title, systemImage: result.issues.isEmpty ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.headline)
                    ForEach(Array(result.issues.enumerated()), id: \.offset) { _, issue in
                        Text(issue).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .onAppear {
            guard createScene else { return }
            createScene = false
            if !model.isApplying { openEditor(template: .current) }
        }
        .sheet(item: $editor) { session in
            SceneEditor(session: session, desk:desk) { draft in
                if let error = model.save(draft) { return error }
                actions.didEdit()
                return nil
            }
        }
        .confirmationDialog("删除预设", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { preset in
            Button("删除", role: .destructive) {
                message = model.remove(preset.id)
                if message == nil { actions.didEdit() }
            }
        } message: { preset in
            Text("删除「\(preset.name)」？")
        }
    }

    private func template(_ choice: SceneTemplate, title: String, brightness: String, icon: String) -> some View {
        Button {
            openEditor(template: choice)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text("亮度 \(brightness)").foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(15)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("从\(title)模板新建，亮度\(brightness)")
    }

    private func row(_ preset: DisplayScene) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(preset.name).font(.headline)
                if let options = preset.options {
                    Text(options.summary).font(.callout).foregroundStyle(.secondary)
                }
                ForEach(preset.targets) { display in
                    Text("\(display.name)  \(display.description)")
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 12)
            if model.applyingID == preset.id { ProgressView().controlSize(.small) }
            Button(model.applyingID == preset.id ? "应用中…" : "应用") {
                message = nil
                actions.apply(preset.id)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("应用\(preset.name)")
            Menu {
                Button("编辑…") { openEditor(preset) }
                Button("删除…", role: .destructive) { deleting = preset }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("\(preset.name)预设操作")
        }
        .padding(.vertical, 13)
        .disabled(reading || model.isApplying)
    }

    private func openEditor(_ preset: DisplayScene? = nil, template: SceneTemplate = .current) {
        reading = true
        message = nil
        Task { @MainActor in
            let displays = await actions.readDisplays()
            reading = false
            if preset == nil && displays.isEmpty {
                message = "未读到可保存的设置。请唤醒或连接显示器后重试。"
                return
            }
            var draft = preset ?? template.draft(from: displays)
            if preset == nil {
                let name = draft.name
                var n = 2
                while model.presets.contains(where: { $0.name == draft.name }) {
                    draft.name = "\(name) \(n)"
                    n += 1
                }
            }
            if preset != nil {
                draft = draft.resolved(on: displays.map(\.device), confirm: confirmSceneDevice)
                let existing = Set(draft.targets.map(\.id))
                draft.targets += displays.filter { !existing.contains($0.id) }.map {
                    SceneDisplayTarget(id: $0.id, name: $0.name, hardware: $0.hardware)
                }
            }
            editor = SceneEditorSession(draft: draft, displays: displays, isNew: preset == nil)
        }
    }
}

private struct SceneEditor: View {
    let session: SceneEditorSession
    let desk: DeskCoordinator
    let save: (DisplayScene) -> String?
    @Environment(\.dismiss) private var dismiss
    @SceneViewState<DisplayScene> private var draft: DisplayScene
    @SceneViewState<String?> private var error: String? = nil

    init(session: SceneEditorSession, desk: DeskCoordinator, save: @escaping (DisplayScene) -> String?) {
        self.session = session
        self.desk = desk
        self.save = save
        _draft = SceneViewState(wrappedValue: session.draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(session.isNew ? "新建预设" : "编辑预设").font(.title2.weight(.semibold))
            TextField("预设名称", text: $draft.name)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    SceneExtras(desk:desk,draft:$draft,options:draft.options ?? DeskOptions())
                    Divider()
                    ForEach($draft.targets) { $target in
                        if let display = session.displays.first(where: { $0.id == target.id }) {
                            deviceEditor($target, display: display)
                        } else {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Label(target.name, systemImage: "display").font(.headline)
                                    Text("当前不可调  \(target.description)").foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("移出预设") {
                                    // 保留行绑定，保存时过滤掉未选择任何设置的显示器。
                                    target.brightness = nil
                                    target.profile = nil
                                    target.mode = nil
                                    target.origin = nil
                                }
                                .disabled(target.isEmpty)
                            }
                        }
                        Divider()
                    }
                }
                .padding(.trailing, 8)
            }
            .frame(minHeight: 125, idealHeight: 390, maxHeight: 460)
            if let error {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    error = save(draft)
                    if error == nil { dismiss() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          (draft.targets.allSatisfy(\.isEmpty) && draft.options?.isEmpty != false))
            }
        }
        .padding(24)
        .frame(width: 540)
    }

    private func deviceEditor(_ target: Binding<SceneDisplayTarget>, display: SceneDisplaySettings) -> some View {
        let initial = max(SceneDisplayTarget.brightnessRange.lowerBound, display.brightness ?? 50)
        return VStack(alignment: .leading, spacing: 10) {
            Label(display.name, systemImage: display.isBuiltin ? "macbook" : "display").font(.headline)
            if let snapshot = desk.snapshots().first(where: { $0.display.uuid == display.id }) {
                SceneModes(target:target,snapshot:snapshot)
            }
            if display.brightness != nil || target.wrappedValue.brightness != nil {
                Toggle("保存亮度", isOn: Binding(
                    get: { target.wrappedValue.brightness != nil },
                    set: { target.wrappedValue.brightness = $0 ? initial : nil }
                ))
                if let brightness = target.wrappedValue.brightness {
                    HStack {
                        Slider(value: Binding(
                            get: { Double(target.wrappedValue.brightness ?? initial) },
                            set: { target.wrappedValue.brightness = Int($0) }
                        ), in: 10...100, step: 1) {
                            Text("亮度")
                        }
                        Text("\(brightness)%").monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
            }
            if display.profile != nil || target.wrappedValue.profile != nil {
                Picker("色彩描述文件", selection: target.profile) {
                    Text("保持当前").tag(nil as SceneColorProfile?)
                    ForEach(display.profiles, id: \.self) { profile in
                        Text(profile.name).tag(Optional(profile))
                    }
                    if let saved = target.wrappedValue.profile, !display.profiles.contains(saved) {
                        Text("\(saved.name)（已保存）").tag(Optional(saved))
                    }
                }
            }
        }
    }
}
