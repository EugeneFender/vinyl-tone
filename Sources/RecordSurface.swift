import SwiftUI

private struct RecordGeometry {
    let center: CGPoint
    let rim: CGFloat

    init(_ size: CGSize) {
        center = CGPoint(x: size.width / 2, y: size.height / 2)
        rim = min(size.width, size.height) / 2 - 1
    }

    var radius: CGFloat { rim - 4.5 }
    var label: CGFloat { radius * 0.303 }

    func circle(_ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    func point(radius: CGFloat, angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }
}

enum Pressing: String, CaseIterable {
    case black, oxblood, amber, jade, cobalt, pearl, orchid

    var pigment: UInt32 {
        switch self {
        case .black: 0x17181a
        case .oxblood: 0xbd183e
        case .amber: 0xfaa32a
        case .jade: 0x22b89d
        case .cobalt: 0x285cdf
        case .pearl: 0xf2e6cc
        case .orchid: 0xab59cf
        }
    }

    var next: Self {
        let choices = Self.allCases
        return choices[((choices.firstIndex(of: self) ?? 0) + 1) % choices.count]
    }
}

struct RecordView: View {
    let skin: StudioSkin
    let artwork: CGImage?
    var pressing: Pressing = .black
    var unlit = false

    var body: some View {
        Canvas { context, size in
            let disc = RecordGeometry(size)
            let edge = disc.circle(disc.rim)
            let metal = skin == .studio ? [Color(rgb: 0x646461), Color(rgb: 0x23282a), Color(rgb: 0x8b8a7d)]
                : skin.armColors
            if unlit {
                context.fill(edge, with: .color(Color(rgb: pressing.pigment)))
            } else {
                context.fill(edge, with: .linearGradient(Gradient(colors: metal), startPoint: .zero,
                                                         endPoint: CGPoint(x: size.width, y: size.height)))
            }
            context.stroke(edge, with: .color(.black.opacity(0.77)), lineWidth: 1)
            if skin == .graphite || skin == .chrome { drawStrobe(in: context, disc: disc) }

            let vinyl = disc.circle(disc.radius)
            context.fill(vinyl, with: .radialGradient(Gradient(colors: [
                Color(rgb: 0x2a2925), Color(rgb: 0x121317), Color(rgb: 0x191b1d), Color(rgb: 0x08090a)
            ]), center: disc.center, startRadius: disc.label, endRadius: disc.radius + 2))
            context.stroke(vinyl, with: .color(.black.opacity(0.85)), lineWidth: 1.1)
            context.stroke(disc.circle(disc.radius - 1.3), with: .color(.white.opacity(0.21)), lineWidth: 0.55)
            if pressing != .black {
                let dye = Color(rgb: pressing.pigment)
                if unlit {
                    context.fill(vinyl, with: .color(dye.opacity(0.84)))
                } else {
                    context.fill(vinyl, with: .conicGradient(Gradient(colors: [
                        dye, dye.opacity(0.65), dye, dye.opacity(0.82), dye, dye.opacity(0.52), dye
                    ]), center: disc.center, angle: .degrees(32)))
                }
                context.stroke(disc.circle(disc.radius - 1), with: .color(.white.opacity(0.38)), lineWidth: 1)
            }
            drawGrooves(in: context, disc: disc)
            drawLabel(in: context, disc: disc)
        }
        .drawingGroup()
    }

    private func drawStrobe(in context: GraphicsContext, disc: RecordGeometry) {
        for index in 0..<120 {
            let angle = Double(index) * .pi / 60
            let location = disc.point(radius: disc.rim - 2.35, angle: angle)
            let dot = CGRect(x: location.x - 0.73, y: location.y - 0.73, width: 1.46, height: 1.46)
            context.fill(Path(ellipseIn: dot.offsetBy(dx: 0.3, dy: 0.55)), with: .color(.black.opacity(0.75)))
            context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(index.isMultiple(of: 4) ? 0.88 : 0.55)))
        }
    }

    private func drawGrooves(in context: GraphicsContext, disc: RecordGeometry) {
        let lead = disc.radius - 3
        let runout = disc.label + 6
        for index in 0..<132 {
            let fraction = Double(index) / 132
            let variation = Double((index * 29 + 11) % 31) / 31
            let radius = lead - fraction * (lead - runout) + (variation - 0.5) * 0.35
            let betweenTracks = index.isMultiple(of: 23) || index.isMultiple(of: 17)
            context.stroke(disc.circle(radius + 0.28), with: .color(.black.opacity(0.32 + variation * 0.28)),
                           lineWidth: betweenTracks ? 0.72 : 0.40)
            context.stroke(disc.circle(radius), with: .color(.white.opacity((betweenTracks ? 0.17 : 0.031) + variation * 0.063)),
                           lineWidth: betweenTracks ? 0.48 : 0.32)
        }
        for index in 0..<29 {
            let angle = Double((index * 73 + 12) % 97) * .pi / 48.5
            let radius = runout + Double((index * 59 + 7) % 67) / 67 * (lead - runout)
            let p = disc.point(radius: radius, angle: angle)
            let speck = CGRect(x: p.x, y: p.y, width: index.isMultiple(of: 7) ? 0.75 : 0.42, height: 0.40)
            context.fill(Path(ellipseIn: speck), with: .color(.white.opacity(index.isMultiple(of: 7) ? 0.22 : 0.11)))
        }
    }

    private func drawLabel(in context: GraphicsContext, disc: RecordGeometry) {
        let label = disc.circle(disc.label)
        let top = disc.point(radius: disc.label, angle: -.pi * 0.65)
        let bottom = disc.point(radius: disc.label, angle: .pi * 0.35)
        context.fill(label, with: .linearGradient(Gradient(colors: skin.labelColors), startPoint: top, endPoint: bottom))
        context.stroke(disc.circle(disc.label + 0.7), with: .color(.black.opacity(0.54)), lineWidth: 1.4)
        if let artwork {
            var print = context
            print.clip(to: label)
            let scale = 2 * disc.label / CGFloat(min(artwork.width, artwork.height))
            let width = CGFloat(artwork.width) * scale, height = CGFloat(artwork.height) * scale
            print.draw(Image(decorative: artwork, scale: 1).interpolation(.high),
                       in: CGRect(x: disc.center.x - width / 2, y: disc.center.y - height / 2, width: width, height: height))
        } else {
            let ink = Color(rgb: skin == .studio ? 0x451f0e : 0x20211e)
            context.draw(Text("VT").font(.system(size: 19, weight: .semibold, design: .serif))
                .tracking(1.1).foregroundStyle(ink), at: CGPoint(x: disc.center.x, y: disc.center.y - 14))
            for (offset, width) in [(13.0, 23.0), (16.0, 23.0), (19.0, 10.0)] {
                let mark = CGRect(x: disc.center.x - width / 2, y: disc.center.y + offset, width: width, height: 0.55)
                context.fill(Path(mark), with: .color(ink.opacity(0.63)))
            }
        }
        SurfaceMaterial.porcelain.draw(in: context,
                                       bounds: CGRect(x: disc.center.x - disc.label, y: disc.center.y - disc.label,
                                                      width: disc.label * 2, height: disc.label * 2),
                                       clip: label, opacity: artwork == nil ? 0.33 : 0.12, blend: .overlay)
        context.stroke(disc.circle(disc.label - 3.4), with: .color(.black.opacity(0.23)), lineWidth: 0.55)
        context.stroke(disc.circle(disc.label - 4.0), with: .color(.white.opacity(0.14)), lineWidth: 0.35)
    }
}

// The light reflections are fixed relative to the plinth as the record turns beneath them.
struct RecordLight: View {
    let skin: StudioSkin

    var body: some View {
        Canvas { context, size in
            let disc = RecordGeometry(size)
            var grooves = disc.circle(disc.radius)
            grooves.addPath(disc.circle(disc.label + 1.8))
            let warm = skin.palette.accent
            context.fill(grooves, with: .conicGradient(Gradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.10),
                .init(color: warm.opacity(0.23), location: 0.15),
                .init(color: .white.opacity(0.29), location: 0.18),
                .init(color: .white.opacity(0.13), location: 0.205),
                .init(color: .clear, location: 0.29),
                .init(color: .clear, location: 0.55),
                .init(color: .white.opacity(0.095), location: 0.62),
                .init(color: Color(rgb: 0xc4dae8).opacity(0.22), location: 0.65),
                .init(color: .clear, location: 0.74),
                .init(color: .clear, location: 1)
            ]), center: disc.center, angle: .degrees(21)), style: FillStyle(eoFill: true))
            context.fill(disc.circle(5.2).offsetBy(dx: 0.65, dy: 1.0), with: .color(.black.opacity(0.34)))
            context.fill(disc.circle(3.8), with: .linearGradient(
                Gradient(colors: [Color(rgb: 0xe0e1d9), Color(rgb: 0x7d8079), Color(rgb: 0x303431)]),
                startPoint: disc.point(radius: 3.8, angle: -2.2), endPoint: disc.point(radius: 3.8, angle: 0.9)))
            context.stroke(disc.circle(3.3), with: .color(.white.opacity(0.36)), lineWidth: 0.45)
        }
        .allowsHitTesting(false)
    }
}
