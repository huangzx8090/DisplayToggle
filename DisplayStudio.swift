import AppKit
import SwiftUI
import ScreenCaptureKit
import AVFoundation

private final class PreviewSink: NSObject, SCStreamOutput, SCStreamDelegate {
    let layer = AVSampleBufferDisplayLayer()
    var failed: ((Error) -> Void)?

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.failed?(error) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid, buffer.imageBuffer != nil else { return }
        #if compiler(>=5.9)
        if #available(macOS 14, *) {
            let renderer = layer.sampleBufferRenderer
            if renderer.requiresFlushToResumeDecoding { renderer.flush() }
            if renderer.isReadyForMoreMediaData { renderer.enqueue(buffer) }
            return
        }
        #endif
        if layer.requiresFlushToResumeDecoding { layer.flush() }
        if layer.isReadyForMoreMediaData { layer.enqueue(buffer) }
    }
}

@MainActor
private final class DisplayStudio: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = DisplayStudio()
    @Published var virtual: NSObject?
    @Published var message = ""
    @Published var busy = false
    @Published var preview: NSWindow?
    @Published var sources: SCShareableContent?
    @Published var screens = NSScreen.screens
    @Published var profiles: [SceneColorProfile] = []
    private var stream: SCStream?
    private var sink: PreviewSink?

    func refresh() {
        screens = NSScreen.screens
        sources = nil
    }

    func toggleVirtual(width: Int, retina: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = ""
        if virtual != nil {
            stop()
            virtual = nil
        } else {
            virtual = PHCreateScreen(UInt32(width), UInt32(width * 9 / 16), retina)
            guard let virtual else {
                message = "系统无法创建虚拟屏。"
                return
            }
            // WindowServer 注册显示器后才会公布可用模式。
            for _ in 0..<12 {
                try? await Task.sleep(nanoseconds: 180_000_000)
                if PHSelectMode(virtual, UInt32(width), UInt32(width * 9 / 16), retina) {
                    refresh()
                    return
                }
            }
            self.virtual = nil
            message = "未找到目标显示模式，已移除虚拟屏。"
        }
        refresh()
    }

    func loadSources() async {
        busy = true
        defer { busy = false }
        do {
            sources = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            message = ""
        } catch {
            message = "无法获取画面，请在系统设置中允许屏衡录制屏幕，再重新打开屏衡。"
        }
    }

    func start(_ filter: SCContentFilter, size: CGSize, hdr: Bool) async {
        guard !busy, size.width > 0, size.height > 0 else { return }
        busy = true
        defer { busy = false }
        stop()
        let config: SCStreamConfiguration
        #if compiler(>=6.0)
        if #available(macOS 15, *), hdr {
            config = SCStreamConfiguration(preset: .captureHDRStreamCanonicalDisplay)
        } else { config = SCStreamConfiguration() }
        #else
        config = SCStreamConfiguration()
        #endif
        let scale = min(1, 1920 / max(size.width, size.height))
        config.width = max(2, Int(size.width * scale) / 2 * 2)
        config.height = max(2, Int(size.height * scale) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.capturesAudio = false
        let output = PreviewSink()
        let capture = SCStream(filter: filter, configuration: config, delegate: output)
        do {
            try capture.addStreamOutput(output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "studio.video"))
            try await capture.startCapture()
        } catch {
            message = error.localizedDescription
            return
        }
        stream = capture
        sink = output
        output.failed = { [weak self, weak output] error in
            guard let self, self.sink === output else { return }
            self.stop()
            self.message = error.localizedDescription
        }
        let ratio = min(560 / size.width, 360 / size.height)
        let rect = NSRect(x: 0, y: 0, width: size.width * ratio, height: size.height * ratio)
        let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "屏衡 · 画中画"
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.contentAspectRatio = rect.size
        window.level = .floating
        window.collectionBehavior = [.fullScreenPrimary]
        let view = NSView(frame: rect)
        output.layer.videoGravity = .resizeAspect
        view.layer = output.layer
        view.wantsLayer = true
        window.contentView = view
        window.delegate = self
        preview = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        message = ""
    }

    func windowWillClose(_ notification: Notification) { stop() }

    func stop() {
        sink?.failed = nil
        stream?.stopCapture(completionHandler: { _ in })
        stream = nil
        sink = nil
        preview?.delegate = nil
        preview?.orderOut(nil)
        preview = nil
    }

    func apply(_ profile: SceneColorProfile, to display: SceneDisplay) async {
        guard !busy, display.isAvailable else { return }
        busy = true
        defer { busy = false }
        let error = await Task.detached { SceneColorService.set(profile, on: display) }.value
        message = error ?? "已应用「\(profile.name)」"
    }
}

struct DisplayStudioTools: View {
    @ObservedObject private var studio = DisplayStudio.shared
    @DeskLocal private var width = 1920
    @DeskLocal private var retina = true
    @DeskLocal private var hdr = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("虚拟屏与画中画").font(.title3.bold())
            HStack {
                Picker("桌面大小", selection: $width) {
                    ForEach([1280, 1600, 1920, 2560], id: \.self) { Text("\($0) × \($0 * 9 / 16)") }
                }.frame(width: 240).disabled(studio.virtual != nil)
                Toggle("HiDPI", isOn: $retina).disabled(studio.virtual != nil)
                Spacer()
                Button(studio.virtual == nil ? "创建虚拟屏" : "移除虚拟屏") {
                    Task { await studio.toggleVirtual(width: width, retina: retina) }
                }
            }
            Text("虚拟屏随屏衡退出而移除。查看画面时可选择整屏或单个窗口，将预览拖到目标屏后点绿色按钮全屏镜像。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("读取可用画面") { Task { await studio.loadSources() } }
                if let sources = studio.sources { sourceMenu(sources) }
                if #available(macOS 15, *) { Toggle("HDR 预览", isOn: $hdr) }
                if studio.preview != nil { Button("停止预览") { studio.stop() } }
            }
            Divider()
            Text("显示色彩").font(.title3.bold())
            ForEach(studio.screens, id: \.self) { screen in
                if let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 {
                    HStack {
                        Text(screen.localizedName.isEmpty ? "虚拟屏" : screen.localizedName)
                        Spacer()
                        Text(screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1 ? "支持扩展动态范围" : "标准动态范围")
                            .foregroundStyle(.secondary)
                        if let uuid = DisplayInfo.uuid(id), DisplayService.externalExclusionReason(id) == nil {
                            let display = SceneDisplay(id: id, uuid: uuid, name: screen.localizedName, isBuiltin: false)
                            Menu("切换 ICC") {
                                ForEach([SceneColorProfile.factory] + studio.profiles, id: \.self) { choice in
                                    Button(choice.name) { Task { await studio.apply(choice, to: display) } }
                                }
                            }.fixedSize()
                        }
                    }
                }
            }
            if !studio.message.isEmpty { Text(studio.message).foregroundStyle(.secondary) }
        }
        .disabled(studio.busy)
        .onAppear {
            studio.refresh()
            studio.profiles = SceneColorService.installedProfiles()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            studio.refresh()
        }
    }

    private func sourceMenu(_ sources: SCShareableContent) -> some View {
        Menu("开始画中画") {
            ForEach(sources.displays, id: \.displayID) { display in
                let screen = studio.screens.first {
                    $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 == display.displayID
                }
                Button("\(screen?.localizedName ?? "屏幕") · \(display.displayID)") {
                    // 排除本应用的窗口，避免整屏预览无限套叠。
                    let own = sources.applications.filter { $0.processID == getpid() }
                    let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
                    Task { await studio.start(filter, size: display.frame.size, hdr: hdr) }
                }
            }
            Divider()
            ForEach(sources.windows, id: \.windowID) { window in
                if let app = window.owningApplication, app.processID != getpid(), window.windowLayer == 0,
                   let title = window.title, !title.isEmpty {
                    Button("\(app.applicationName) · \(title.prefix(48))") {
                        let filter = SCContentFilter(desktopIndependentWindow: window)
                        Task { await studio.start(filter, size: window.frame.size, hdr: hdr) }
                    }
                }
            }
        }.fixedSize()
    }
}
