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

            context.fill(outline, with: .color(edgeColor))
            context.fill(plate, with: .linearGradient(Gradient(colors: skin.deskColors), startPoint: upper, endPoint: lower))
            var material = context
            material.clip(to: plate)
            drawMaterial(in: material, bounds: face)
            context.stroke(plate, with: .color(.white.opacity(skin == .chrome ? 0.65 : 0.24)), lineWidth: 0.8)
            context.stroke(outline, with: .color(.black.opacity(0.45)), lineWidth: 0.7)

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

    private func drawMaterial(in context: GraphicsContext, bounds: CGRect) {
        switch skin {
        case .studio:
            break
        case .graphite:
            strokeLines(in: context, bounds: bounds, count: miniature ? 15 : 214, metallic: false)
            let highlight = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height * 0.29)
            context.fill(Path(highlight), with: .linearGradient(
                Gradient(colors: [.white.opacity(0.09), .clear]),
                startPoint: CGPoint(x: 0, y: highlight.minY), endPoint: CGPoint(x: 0, y: highlight.maxY)
            ))
        case .porcelain:
            context.fill(Path(bounds), with: .linearGradient(Gradient(stops: [
                .init(color: .white.opacity(0.58), location: 0),
                .init(color: .white.opacity(0.14), location: 0.35),
                .init(color: .clear, location: 0.36),
                .init(color: .clear, location: 1)
            ]), startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                endPoint: CGPoint(x: bounds.midX, y: bounds.maxY)))
        case .chrome:
            context.fill(Path(bounds), with: .linearGradient(Gradient(stops: [
                .init(color: .white.opacity(0.65), location: 0),
                .init(color: .white.opacity(0.24), location: 0.27),
                .init(color: Color(rgb: 0x5a6f7e).opacity(0.59), location: 0.51),
                .init(color: .white.opacity(0.84), location: 0.60),
                .init(color: .white.opacity(0.18), location: 0.80),
                .init(color: Color(rgb: 0x2e424e).opacity(0.41), location: 1)
            ]), startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                endPoint: CGPoint(x: bounds.minX + bounds.width * 0.24, y: bounds.maxY)))
            strokeLines(in: context, bounds: bounds, count: miniature ? 18 : 290, metallic: true)
        case .walnut:
            drawWalnut(in: context, bounds: bounds)
        }
    }

    private func strokeLines(in context: GraphicsContext, bounds: CGRect, count: Int, metallic: Bool) {
        for line in 0..<count {
            let seed = Double((line * 91 + 17) % 127) / 127
            let y = bounds.minY + bounds.height * Double(line) / Double(count)
            let variation = bounds.width * (1 - seed) * 0.18
            var path = Path()
            path.move(to: CGPoint(x: bounds.minX + variation, y: y))
            path.addLine(to: CGPoint(x: bounds.maxX - variation * 0.36, y: y))
            let color: Color = line.isMultiple(of: 3) ? .white : .black
            let opacity = (metallic ? 0.13 : 0.043) * (0.20 + seed)
            context.stroke(path, with: .color(color.opacity(opacity)), lineWidth: metallic ? 0.42 : 0.62)
        }
    }

    private func drawWalnut(in context: GraphicsContext, bounds: CGRect) {
        let count = miniature ? 29 : 174
        for index in 0..<count {
            let level = Double(index) / Double(count)
            let phase = level * 9.1
            let grain = Double((index * 43 + 17) % 53) / 53
            var path = Path()
            for part in 0...17 {
                let x = Double(part) / 17
                let arch = sin(x * 4.9 + phase) * 0.047
                let wave = sin(x * 10.6 + phase * 2.2) * 0.018
                let fine = cos(x * 21.0 - phase * 2.7) * grain * 0.007
                let point = CGPoint(x: bounds.minX + x * bounds.width,
                                    y: bounds.minY + (level + arch + wave + fine) * bounds.height)
                if part == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            let color = index.isMultiple(of: 4) ? Color(rgb: 0xf4b87c) : Color(rgb: 0x2d150b)
            context.stroke(path, with: .color(color.opacity(0.10 + grain * 0.28)),
                           lineWidth: (index.isMultiple(of: 9) ? 1.35 : 0.50) * (miniature ? 0.59 : 1))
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
                let rim = Path(ellipseIn: CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7))
                context.fill(rim, with: .color(Color(rgb: 0x090e11)))
                context.stroke(rim, with: .color(.white.opacity(0.15)), lineWidth: 0.65)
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
