import AppKit

final class SystemHUD {
    private var connection: NSXPCConnection?
    private var sequence = 0
    func show(_ value: Double, on screen: UInt32, fallback: @escaping () -> Void) {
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
