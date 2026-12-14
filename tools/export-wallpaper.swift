import SwiftUI

@main
struct ExportWallpaper {
    @MainActor static func main() throws {
        // 沿用工作区入场动画结束后的构图，裁掉由三维机身提供的边框。
        let wallpaper = DisplayWallpaper(height: 136, risen: true, hovering: false)
            .frame(width: 204, height: 136)
            .frame(width: 190, height: 122.5)
            .clipped()
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: wallpaper)
        renderer.scale = 3.2
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
    }
}
