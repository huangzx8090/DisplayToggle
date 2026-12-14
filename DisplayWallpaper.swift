import SwiftUI

extension Color {
    static let deskTint = Color(red: 0.10, green: 0.30, blue: 0.91)
    static let tide = deskTint
}

private struct Swell: Shape {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var wave = Path()
        wave.move(to: CGPoint(x: 0, y: rect.height))
        for index in 0...80 {
            let x = CGFloat(index) / 80
            let y = 0.56 + sin(6 * x + phase) * 0.11 + cos(10 * x + phase) * 0.035
            wave.addLine(to: CGPoint(x: x * rect.width, y: y * rect.height))
        }
        wave.addLine(to: CGPoint(x: rect.width, y: rect.height))
        wave.closeSubpath()
        return wave
    }
}

struct DisplayWallpaper: View {
    let height: CGFloat
    let risen: Bool
    let hovering: Bool

    var body: some View {
        let h = height
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.61, green: 0.74, blue: 1), Color(red: 0.87, green: 0.91, blue: 1), .white], startPoint: .topLeading,
                endPoint: .bottomTrailing)
            Circle().fill(.white).frame(width: h * 0.43, height: h * 0.43)
                .shadow(color: .white, radius: 10)
                .offset(y: h * (risen ? (hovering ? 0.10 : 0.18) : 0.65))
            Swell(phase: risen ? (hovering ? 1 : 0) : -2).fill(Color(red: 0.48, green: 0.68, blue: 1))
            Swell(phase: hovering ? 4 : 2.8).fill(Color.tide.gradient).offset(y: h * 0.10)
            Swell(phase: risen ? (hovering ? 6 : 5) : 3).fill(
                LinearGradient(
                    colors: [Color(red: 0.03, green: 0.10, blue: 0.54), .deskTint], startPoint: .leading,
                    endPoint: .trailing)
            ).offset(y: h * 0.22)
        }
    }
}
