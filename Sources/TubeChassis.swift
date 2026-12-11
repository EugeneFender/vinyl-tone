import SwiftUI

struct TubeLighting<Content: View>: View {
    @ObservedObject var presentation: AmplifierPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let content: ([Double]) -> Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24,
                                paused: reduceMotion || !presentation.animatingTubes)) { _ in
            let time = ProcessInfo.processInfo.systemUptime
            let intensities = (0..<4).map {
                presentation.thermals.glow(of: $0, at: time, reducedMotion: reduceMotion)
            }
            content(intensities)
        }
        .accessibilityHidden(true)
    }
}

struct TubeChassis: View {
    let model: TubeModel
    let glow: [Double]
    var height: CGFloat = 170

    var body: some View {
        Canvas { context, size in
            let fit = min(size.width / 448, size.height / 170)
            var drawing = context
            drawing.translateBy(x: (size.width - 448 * fit) / 2, y: (size.height - 170 * fit) / 2)
            drawing.scaleBy(x: fit, y: fit)

            ChassisDrawing(context: drawing, glow: glow).draw(model)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct ChassisDrawing {
    let context: GraphicsContext
    let glow: [Double]

    private let copper = Color(rgb: 0xf0803f)
    private let filament = Color(rgb: 0xffcf83)

    func draw(_ model: TubeModel) {
        let field = CGRect(x: 0, y: 0, width: 448, height: 170)
        let halo: Color
        switch model {
        case .singleEnded: halo = Color(rgb: 0x6b3c21)
        case .pushPull: halo = Color(rgb: 0x394753)
        case .chime: halo = Color(rgb: 0x553424)
        }
        context.fill(panel(field, 10), with: .radialGradient(
            Gradient(colors: [halo, Color(rgb: 0x12161a), Color(rgb: 0x090c0e)]),
            center: CGPoint(x: 224, y: 89), startRadius: 3, endRadius: 242
        ))
        context.stroke(panel(field.insetBy(dx: 0.5, dy: 0.5), 10), with: .color(.white.opacity(0.10)), lineWidth: 1)
        context.fill(oval(CGRect(x: 40, y: 135, width: 369, height: 27)), with: .radialGradient(
            Gradient(colors: [.black.opacity(0.62), .clear]),
            center: CGPoint(x: 224, y: 150), startRadius: 1, endRadius: 180
        ))
        switch model {
        case .singleEnded: singleEnded()
        case .pushPull: pushPull()
        case .chime: chime()
        }
    }

    private func singleEnded() {
        let gold = Color(rgb: 0xb98550)
        let shadow = Color(rgb: 0x332116)
        gradient(CGRect(x: 56, y: 93, width: 336, height: 42), radius: 10,
                 colors: [shadow, gold, Color(rgb: 0x4e2f17)])
        for x in [101.0, 301.0] {
            cap(x: x, y: 62, width: 48, height: 34, colors: [0x494039, 0x181618, 0x251b14])
        }
        valve(CGRect(x: 159, y: 23, width: 48, height: 78), style: .bulb, intensity: glow[0])
        valve(CGRect(x: 241, y: 23, width: 48, height: 78), style: .bulb, intensity: glow[1])
        gradient(CGRect(x: 50, y: 107, width: 348, height: 45), radius: 6,
                 colors: [Color(rgb: 0x6c4e2d), Color(rgb: 0x282322), Color(rgb: 0x141317)])
        sheen(CGRect(x: 55, y: 108, width: 338, height: 1), color: Color(rgb: 0xf3b972).opacity(0.77))
        bronzeKnob(x: 105, y: 130, radius: 12)
        bronzeKnob(x: 341, y: 130, radius: 14)
        let screen = CGRect(x: 175, y: 120, width: 98, height: 20)
        gradient(screen, radius: 3, colors: [Color(rgb: 0x06080a), Color(rgb: 0x1b211e)])
        context.stroke(panel(screen, 3), with: .color(.white.opacity(0.13)), lineWidth: 0.7)
        indicator(x: 287, y: 130, intensity: max(glow[0], glow[1]), color: filament)
    }

    private func pushPull() {
        for x in [87.0, 177.0, 267.0] {
            cap(x: x, y: 52, width: 83, height: 56, colors: [0x4f5860, 0x151b20, 0x252a30])
        }
        gradient(CGRect(x: 55, y: 102, width: 340, height: 30), radius: 7,
                 colors: [Color(rgb: 0x6b818e), Color(rgb: 0xe9f4f6), Color(rgb: 0x65717a)])
        for (index, x) in [106.0, 167, 228, 289].enumerated() {
            valve(CGRect(x: x, y: 33, width: 39, height: 78), style: .shouldered, intensity: glow[index])
        }
        gradient(CGRect(x: 57, y: 113, width: 335, height: 36), radius: 5,
                 colors: [Color(rgb: 0xeef8fa), Color(rgb: 0x8e9ca5), Color(rgb: 0xc0cdd3),
                          Color(rgb: 0x43525e)])
        let panel = CGRect(x: 92, y: 121, width: 263, height: 19)
        gradient(panel, radius: 3, colors: [Color(rgb: 0x1d262c), Color(rgb: 0x090e12)])
        for (index, x) in [182.0, 209, 237, 265].enumerated() {
            indicator(x: x, y: 130, intensity: glow[index], color: Color(rgb: 0x94e8bb))
        }
        for x in [69.0, 380.0] {
            context.fill(oval(CGRect(x: x - 2, y: 128, width: 4, height: 4)), with: .color(Color(rgb: 0x52616a)))
        }
    }

    private func chime() {
        gradient(CGRect(x: 57, y: 24, width: 334, height: 129), radius: 10,
                 colors: [Color(rgb: 0x373332), Color(rgb: 0x16171b), Color(rgb: 0x23201e)])
        context.stroke(panel(CGRect(x: 62, y: 29, width: 324, height: 119), 8),
                       with: .color(Color(rgb: 0xa77643).opacity(0.44)), lineWidth: 0.8)

        let opening = CGRect(x: 78, y: 34, width: 292, height: 57)
        gradient(opening, radius: 4, colors: [Color(rgb: 0x07090a), Color(rgb: 0x392519), Color(rgb: 0x17120f)])
        var vent = context
        vent.clip(to: panel(opening.insetBy(dx: 1, dy: 1), 4))
        let inside = ChassisDrawing(context: vent, glow: glow)
        for (index, x) in [137.0, 178, 219, 260].enumerated() {
            inside.valve(CGRect(x: x, y: 38, width: 26, height: 51), style: .narrow, intensity: glow[index])
        }

        let cloth = CGRect(x: 76, y: 93, width: 296, height: 43)
        gradient(cloth, radius: 4, colors: [Color(rgb: 0x46312b), Color(rgb: 0x281822), Color(rgb: 0x3a2824)])
        var weave = context
        weave.clip(to: panel(cloth, 4))
        for start in stride(from: -44.0, through: 300.0, by: 10) {
            let x = cloth.minX + start
            var cross = Path()
            cross.move(to: CGPoint(x: x, y: cloth.minY))
            cross.addLine(to: CGPoint(x: x + 44, y: cloth.maxY))
            cross.move(to: CGPoint(x: x + 44, y: cloth.minY))
            cross.addLine(to: CGPoint(x: x, y: cloth.maxY))
            weave.stroke(cross, with: .color(Color(rgb: 0xc8946b).opacity(0.43)), lineWidth: 0.75)
        }
        context.stroke(panel(cloth, 4), with: .color(Color(rgb: 0xd1a162).opacity(0.81)), lineWidth: 1.1)
        sheen(CGRect(x: 77, y: 91, width: 294, height: 1.3), color: Color(rgb: 0xdcb782))
        indicator(x: 366, y: 141, intensity: glow.max() ?? 0, color: copper)
    }

    private enum ValveStyle { case bulb, shouldered, narrow }

    private func valve(_ bounds: CGRect, style: ValveStyle, intensity: Double) {
        let x = bounds.midX, top = bounds.minY, bottom = bounds.maxY, h = bounds.height, w = bounds.width
        let glassBottom = bottom - h * 0.16
        var glass = Path()
        glass.move(to: CGPoint(x: x - w * 0.24, y: glassBottom))
        switch style {
        case .bulb:
            glass.addCurve(to: CGPoint(x: x - w * 0.24, y: top + 8),
                           control1: CGPoint(x: bounds.minX - 4, y: top + h * 0.59),
                           control2: CGPoint(x: bounds.minX - 1, y: top + h * 0.20))
            glass.addQuadCurve(to: CGPoint(x: x + w * 0.24, y: top + 8), control: CGPoint(x: x, y: top - 6))
            glass.addCurve(to: CGPoint(x: x + w * 0.24, y: glassBottom),
                           control1: CGPoint(x: bounds.maxX + 2, y: top + h * 0.20),
                           control2: CGPoint(x: bounds.maxX + 4, y: top + h * 0.63))
        case .shouldered, .narrow:
            let shoulder = style == .shouldered ? 0.43 : 0.35
            glass.addQuadCurve(to: CGPoint(x: x - w * shoulder, y: top + h * 0.25),
                               control: CGPoint(x: x - w * shoulder, y: top + h * 0.66))
            glass.addQuadCurve(to: CGPoint(x: x, y: top), control: CGPoint(x: x - w * 0.35, y: top))
            glass.addQuadCurve(to: CGPoint(x: x + w * shoulder, y: top + h * 0.25),
                               control: CGPoint(x: x + w * 0.35, y: top))
            glass.addQuadCurve(to: CGPoint(x: x + w * 0.24, y: glassBottom),
                               control: CGPoint(x: x + w * shoulder, y: top + h * 0.66))
        }
        glass.closeSubpath()

        let filY = top + h * 0.67
        if intensity > 0 {
            let aura = CGRect(x: x - w * 0.85, y: filY - h * 0.40, width: w * 1.7, height: h * 0.8)
            context.fill(oval(aura), with: .radialGradient(
                Gradient(colors: [copper.opacity(0.38 * intensity), copper.opacity(0.07 * intensity), .clear]),
                center: CGPoint(x: x, y: filY), startRadius: 2, endRadius: max(w, h * 0.48)
            ))
        }
        context.fill(glass, with: .linearGradient(Gradient(colors: [
            Color(rgb: 0x657884).opacity(0.67), Color(rgb: 0x172229).opacity(0.86),
            Color(rgb: 0x191615).opacity(0.83), Color(rgb: 0x52616e).opacity(0.71)
        ]), startPoint: CGPoint(x: bounds.minX, y: top + 9),
            endPoint: CGPoint(x: bounds.maxX, y: glassBottom)))
        var inside = context
        inside.clip(to: glass)
        inside.fill(panel(CGRect(x: x - w * 0.18, y: top + h * 0.34, width: w * 0.36, height: h * 0.34), 2),
                    with: .color(Color(rgb: 0x151417).opacity(0.82)))
        inside.fill(oval(CGRect(x: x - w * 0.48, y: filY - h * 0.34, width: w * 0.96, height: h * 0.68)),
                    with: .radialGradient(Gradient(colors: [
                        filament.opacity(0.86 * intensity), copper.opacity(0.32 * intensity), .clear
                    ]), center: CGPoint(x: x, y: filY), startRadius: 0, endRadius: w * 0.52))

        let core = Path { path in
            path.move(to: CGPoint(x: x - w * 0.12, y: glassBottom - 5))
            path.addLine(to: CGPoint(x: x - w * 0.09, y: filY - 7))
            path.addLine(to: CGPoint(x: x, y: filY + 2))
            path.addLine(to: CGPoint(x: x + w * 0.09, y: filY - 7))
            path.addLine(to: CGPoint(x: x + w * 0.12, y: glassBottom - 5))
        }
        inside.stroke(core, with: .color(filament.opacity(0.25 + 0.75 * intensity)), lineWidth: 1.1)
        context.stroke(glass, with: .color(Color(rgb: 0xa9b8c1).opacity(0.65)), lineWidth: 0.65)

        let reflections = Path { path in
            path.move(to: CGPoint(x: x - w * 0.26, y: top + h * 0.26))
            path.addQuadCurve(to: CGPoint(x: x - w * 0.24, y: top + h * 0.57),
                              control: CGPoint(x: x - w * 0.32, y: top + h * 0.40))
        }
        inside.stroke(reflections, with: .color(.white.opacity(0.51)),
                      style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
        gradient(CGRect(x: x - w * 0.28, y: glassBottom - 2, width: w * 0.56, height: h * 0.16 + 2), radius: 2,
                 colors: [Color(rgb: 0x676c6c), Color(rgb: 0x1b1d1f)])
        sheen(CGRect(x: x - w * 0.23, y: glassBottom, width: w * 0.46, height: 0.7), color: .white.opacity(0.37))
    }

    private func panel(_ bounds: CGRect, _ radius: Double) -> Path { Path(roundedRect: bounds, cornerRadius: radius) }
    private func oval(_ bounds: CGRect) -> Path { Path(ellipseIn: bounds) }

    private func gradient(_ bounds: CGRect, radius: Double, colors: [Color]) {
        context.fill(panel(bounds, radius), with: .linearGradient(Gradient(colors: colors),
                                                                  startPoint: CGPoint(x: bounds.midX, y: bounds.minY),
                                                                  endPoint: CGPoint(x: bounds.midX, y: bounds.maxY)))
    }

    private func sheen(_ bounds: CGRect, color: Color) {
        context.fill(panel(bounds, bounds.height / 2), with: .color(color))
    }

    private func cap(x: Double, y: Double, width: Double, height: Double, colors: [UInt32]) {
        let bounds = CGRect(x: x, y: y, width: width, height: height)
        gradient(bounds, radius: 5, colors: colors.map { Color(rgb: $0) })
        context.stroke(panel(bounds, 5), with: .color(.white.opacity(0.15)), lineWidth: 0.7)
        sheen(CGRect(x: x + 4, y: y + 2, width: width - 8, height: 1), color: .white.opacity(0.25))
    }

    private func bronzeKnob(x: Double, y: Double, radius: Double) {
        let bounds = CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
        let colors = [Color(rgb: 0xe0b278), Color(rgb: 0x593518), Color(rgb: 0xae7845)]
        context.fill(oval(bounds), with: .linearGradient(Gradient(colors: colors),
                                                        startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                                                        endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)))
        context.stroke(oval(bounds.insetBy(dx: 1.3, dy: 1.3)), with: .color(.black.opacity(0.43)), lineWidth: 0.7)
        sheen(CGRect(x: x - 0.55, y: y - radius + 3, width: 1.1, height: 5),
              color: Color(rgb: 0x352418))
    }

    private func indicator(x: Double, y: Double, intensity: Double, color: Color) {
        context.fill(oval(CGRect(x: x - 2, y: y - 2, width: 4, height: 4)),
                     with: .color(color.opacity(0.13 + intensity * 0.87)))
    }
}
