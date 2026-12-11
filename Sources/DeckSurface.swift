import SwiftUI

struct DeckSurface: View, Equatable {
    let skin: StudioSkin
    var miniature = false
    var showsHardware = true

    var body: some View {
        Canvas { context, size in
            let surface = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            let radius: CGFloat = miniature ? 5 : cornerRadius
            let outline = Path(roundedRect: surface, cornerRadius: radius)
            let face = surface.insetBy(dx: miniature ? 0.6 : 3, dy: miniature ? 0.6 : 3)
            let plate = Path(roundedRect: face, cornerRadius: max(1, radius - 2))
            let upper = CGPoint(x: surface.minX, y: surface.minY)
            let lower = CGPoint(x: surface.maxX, y: surface.maxY)

            context.fill(outline, with: .linearGradient(Gradient(colors: [
                edgeColor, Color.black.opacity(0.90), edgeColor
            ]), startPoint: upper, endPoint: lower))
            context.stroke(outline, with: .linearGradient(Gradient(colors: [
                .white.opacity(0.50), .white.opacity(0.10), .black.opacity(0.65)
            ]), startPoint: upper, endPoint: lower), lineWidth: miniature ? 0.55 : 1.05)
            context.fill(plate, with: .linearGradient(Gradient(colors: skin.deskColors), startPoint: upper, endPoint: lower))
            drawMaterial(in: context, bounds: face, clip: plate)
            context.stroke(plate, with: .linearGradient(Gradient(colors: [
                .white.opacity(skin == .chrome || skin == .porcelain ? 0.82 : 0.43),
                .clear,
                .black.opacity(0.66)
            ]), startPoint: upper, endPoint: lower), lineWidth: miniature ? 0.4 : 1.15)
            let seam = Path(roundedRect: face.insetBy(dx: miniature ? 0.5 : 1.7, dy: miniature ? 0.5 : 1.7),
                            cornerRadius: max(1, radius - 3))
            context.stroke(seam, with: .color(.black.opacity(0.36)), lineWidth: miniature ? 0.28 : 0.75)

            if !miniature && showsHardware { drawHardware(in: context, bounds: face) }
        }
        .accessibilityHidden(true)
    }

    private var cornerRadius: CGFloat {
        switch skin {
        case .studio: 13
        case .graphite: 10
        case .porcelain: 17
        case .chrome: 8
        case .walnut: 11
        }
    }

    private var edgeColor: Color {
        switch skin {
        case .studio: Color(rgb: 0x161719)
        case .graphite: Color(rgb: 0x090d10)
        case .porcelain: Color(rgb: 0xa59a90)
        case .chrome: Color(rgb: 0x5b6b74)
        case .walnut: Color(rgb: 0x31190f)
        }
    }

    private func drawMaterial(in context: GraphicsContext, bounds: CGRect, clip: Path) {
        let strength: Double = switch skin {
        case .studio: 0.51
        case .graphite: 0.43
        case .porcelain: 0.71
        case .chrome: 0.79
        case .walnut: 0.91
        }
        let side = max(bounds.width, bounds.height)
        let swatch = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        SurfaceMaterial.plinth(for: skin).draw(in: context, bounds: swatch, clip: clip, opacity: strength)

        let light = CGPoint(x: bounds.minX + bounds.width * 0.21, y: bounds.minY + bounds.height * 0.12)
        context.fill(clip, with: .radialGradient(Gradient(colors: [
            .white.opacity(skin == .walnut ? 0.13 : 0.26),
            .clear,
            .black.opacity(skin == .porcelain ? 0.14 : 0.33)
        ]), center: light, startRadius: 0, endRadius: side * 1.02))

        if skin == .chrome || skin == .porcelain {
            let peak = skin == .chrome ? 0.70 : 0.50
            context.fill(clip, with: .linearGradient(Gradient(stops: [
                .init(color: .white.opacity(peak * 0.72), location: 0),
                .init(color: .clear, location: 0.29),
                .init(color: Color(rgb: 0x253544).opacity(0.31), location: 0.50),
                .init(color: .white.opacity(peak), location: 0.56),
                .init(color: .white.opacity(peak * 0.31), location: 0.69),
                .init(color: .black.opacity(0.21), location: 1)
            ]), startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                endPoint: CGPoint(x: bounds.minX + bounds.width * 0.14, y: bounds.maxY)))
        }
    }

    private func drawHardware(in context: GraphicsContext, bounds: CGRect) {
        switch skin {
        case .studio:
            break
        case .graphite:
            for center in [CGPoint(x: bounds.minX + 9, y: bounds.minY + 9),
                           CGPoint(x: bounds.maxX - 10, y: bounds.minY + 9),
                           CGPoint(x: bounds.minX + 9, y: bounds.maxY - 9),
                           CGPoint(x: bounds.maxX - 10, y: bounds.maxY - 9)] {
                machinedScrew(in: context, at: center, radius: 3.2, angle: .degrees(center.x + center.y))
            }
        case .porcelain:
            let seam = CGRect(x: bounds.minX + 13, y: bounds.maxY - 9, width: bounds.width - 26, height: 1)
            context.fill(Path(seam), with: .color(Color(rgb: 0x65554c).opacity(0.26)))
        case .chrome:
            let border = CGRect(x: bounds.maxX - 23, y: bounds.minY + 13, width: 8, height: bounds.height - 26)
            context.fill(Path(roundedRect: border, cornerRadius: 4), with: .color(Color(rgb: 0x283c47).opacity(0.75)))
            context.stroke(Path(roundedRect: border, cornerRadius: 4), with: .color(.white.opacity(0.74)), lineWidth: 0.65)
        case .walnut:
            let seam = Path(roundedRect: bounds.insetBy(dx: 5, dy: 5), cornerRadius: 5)
            context.stroke(seam, with: .color(Color(rgb: 0x2b140d).opacity(0.78)), lineWidth: 1)
            context.stroke(seam.offsetBy(dx: 0, dy: 1.7), with: .color(.white.opacity(0.16)), lineWidth: 0.75)
        }
    }
}
