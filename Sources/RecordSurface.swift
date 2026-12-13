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

    case lagoon, glitter, splatter, marble, eclipse, split, picture, smoke, bone, clear

    var title: TextKey {
        switch self {
        case .black: .discBlack
        case .oxblood: .discOxblood
        case .amber: .discAmber
        case .jade: .discJade
        case .cobalt: .discCobalt
        case .pearl: .discPearl
        case .orchid: .discOrchid
        case .lagoon: .discLagoon
        case .glitter: .discGlitter
        case .splatter: .discSplatter
        case .marble: .discMarble
        case .eclipse: .discEclipse
        case .split: .discSplit
        case .picture: .discPicture
        case .smoke: .discSmoke
        case .bone: .discBone
        case .clear: .discClear
        }
    }

    var isSpecial: Bool {
        switch self {
        case .black, .oxblood, .amber, .jade, .cobalt, .pearl, .orchid: false
        default: true
        }
    }

    var isLiquid: Bool { self == .lagoon || self == .glitter }

    var pigment: UInt32 {
        switch self {
        case .black: 0x17181a
        case .oxblood: 0xbd183e
        case .amber: 0xfaa32a
        case .jade: 0x22b89d
        case .cobalt: 0x285cdf
        case .pearl: 0xf2e6cc
        case .orchid: 0xab59cf
        case .lagoon: 0x04cfbf
        case .glitter: 0x9d358c
        case .splatter: 0xffdf99
        case .marble: 0x164477
        case .eclipse: 0xff6a2e
        case .split: 0xf24562
        case .picture: 0x212444
        case .smoke: 0x686584
        case .bone: 0xfff4dc
        case .clear: 0xc4f4ff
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
    var phase: Double = 0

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
            if pressing.isSpecial {
                var ink = context
                ink.clip(to: vinyl)
                ink.blendMode = .clear
                ink.fill(vinyl, with: .color(.black))
                ink.blendMode = .normal
                drawEdition(in: ink, disc: disc)
                context.stroke(vinyl, with: .color(.white.opacity(0.64)), lineWidth: 1)
                context.stroke(disc.circle(disc.radius - 2), with: .color(.black.opacity(0.4)), lineWidth: 0.7)
            } else {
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
            }
            var grooves = context
            if pressing.isSpecial { grooves.opacity = pressing == .clear ? 0.32 : 0.63 }
            drawGrooves(in: grooves, disc: disc)
            if pressing != .picture { drawLabel(in: context, disc: disc) }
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
            var labelInk = context
            labelInk.translateBy(x: disc.center.x, y: disc.center.y)
            labelInk.scaleBy(x: disc.label / 37, y: disc.label / 37)
            labelInk.translateBy(x: -disc.center.x, y: -disc.center.y)
            labelInk.draw(Text("VT").font(.system(size: 19, weight: .semibold, design: .serif))
                .tracking(1.1).foregroundStyle(ink), at: CGPoint(x: disc.center.x, y: disc.center.y - 14))
            for (offset, width) in [(13.0, 23.0), (16.0, 23.0), (19.0, 10.0)] {
                let mark = CGRect(x: disc.center.x - width / 2, y: disc.center.y + offset, width: width, height: 0.55)
                labelInk.fill(Path(mark), with: .color(ink.opacity(0.63)))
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

// Work in unit-disc coordinates so the same artwork scales to the room texture.
private extension RecordView {
    func drawEdition(in context: GraphicsContext, disc: RecordGeometry) {
        var c = context
        c.translateBy(x: disc.center.x, y: disc.center.y)
        c.scaleBy(x: disc.radius, y: disc.radius)
        let square = CGRect(x: -1, y: -1, width: 2, height: 2)
        let base = Color(rgb: pressing.pigment)
        func dot(_ x: Double, _ y: Double, _ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
        }
        // Fixed seed keeps droplets and pigment seams attached to the pressing.
        var seed: UInt32 = 1234
        func random() -> Double {
            seed = seed &* 1664525 &+ 1013904223
            return Double(seed) / 4294967296
        }
        func wash(_ colors: [Color]) {
            c.fill(Path(square), with: .linearGradient(Gradient(colors: colors),
                   startPoint: CGPoint(x: -0.45, y: -1), endPoint: CGPoint(x: 0.45, y: 1)))
        }
        switch pressing {
        case .lagoon, .glitter:
            wash([base.opacity(0.22), .white.opacity(0.3), base.opacity(0.24)])
            let deep = Color(rgb: pressing == .lagoon ? 0x004798 : 0x341056)
            var fluid = Path()
            for i in 0...100 {
                let x = Double(i) / 50 - 1
                let y = -0.32 + 0.12 * sin(4*x + phase) + 0.04 * cos(9*x - phase) + 0.11*x*sin(phase)
                let point = CGPoint(x: x, y: y)
                if i == 0 { fluid.move(to: point) } else { fluid.addLine(to: point) }
            }
            fluid.addLine(to: CGPoint(x: 1, y: 1))
            fluid.addLine(to: CGPoint(x: -1, y: 1))
            c.stroke(fluid, with: .color(.white.opacity(0.8)), lineWidth: 0.022)
            c.clip(to: fluid)
            wash([deep, base, deep])
            for i in 0..<(pressing == .glitter ? 230 : 58) {
                let offset = random() * 6.28
                let x = random()*2 - 1 + 0.06*sin(phase + offset)
                let y = random()*1.55 - 0.55 + 0.08*cos(phase + offset)
                let r = 0.007 + pow(random(), 4)*0.048
                if i < 48 {
                    c.fill(dot(x, y, r), with: .color(.black.opacity(0.2)))
                    c.stroke(dot(x, y, r), with: .color(.white.opacity(0.59)), lineWidth: 0.004)
                    c.fill(dot(x-r*0.4, y-r*0.42, r*0.3), with: .color(.white.opacity(0.84)))
                } else {
                    let gold = Color(rgb: i.isMultiple(of: 3) ? 0xffac46 : 0xffedaf)
                    c.fill(dot(x, y, 0.005+r*0.19), with: .color(gold.opacity(0.68+0.32*sin(phase*2+offset))))
                }
            }
        case .splatter:
            wash([base, .white, base])
            for i in 0..<86 {
                let color = Color(rgb: [0x101831, 0xe1154b, 0x009caa][i % 3])
                var ray = c
                ray.rotate(by: .radians(random()*6.283))
                let length = 0.35 + random()*0.65
                let width = 0.005 + pow(random(), 3)*0.06
                var streak = Path()
                streak.move(to: CGPoint(x: 0.22, y: -width))
                streak.addLine(to: CGPoint(x: length, y: 0))
                streak.addLine(to: CGPoint(x: 0.22, y: width))
                ray.fill(streak, with: .color(color))
                for _ in 0..<6 {
                    ray.fill(dot(length + random()*0.28-0.14, random()*0.12-0.06, 0.003+random()*0.018),
                             with: .color(color))
                }
            }
        case .marble, .smoke:
            let smoky = pressing == .smoke
            wash(smoky ? [.white.opacity(0.36), base.opacity(0.25)] : [base, Color(rgb: 0x098da3), base])
            for i in 0..<175 {
                var vein = Path()
                let t = Double(i)/60 - 1.45
                for j in 0...100 {
                    let x = Double(j)/50 - 1
                    let u = 4*x + 3*t + sin(6*t - x)
                    let y = t + 0.17*sin(u) + 0.085*sin(3*u + sin(11*t)) + 0.024*cos(8*u + 5*t)
                    let p = CGPoint(x: x, y: y)
                    if j == 0 { vein.move(to: p) } else { vein.addLine(to: p) }
                }
                let color: Color = i % 9 < 4 ? .white : Color(rgb: 0x100f29)
                c.stroke(vein, with: .color(color.opacity((smoky ? 0.13 : 0.51)*random())),
                         lineWidth: 0.003+0.032*random())
            }
        case .eclipse:
            wash([base, Color(rgb: 0xffca53), base])
            for i in 0..<7 {
                var core = Path()
                for j in 0...360 {
                    let a = Double(j)*Double.pi/180
                    let r = 0.69-0.011*Double(i)+0.027*sin(9*a)+0.017*sin(17*a)+random()*0.026
                    let p = CGPoint(x: r*cos(a), y: r*sin(a))
                    if j == 0 { core.move(to: p) } else { core.addLine(to: p) }
                }
                c.fill(core, with: .color(Color(rgb: 0x640029).opacity(0.48)))
            }
        case .split:
            c.fill(Path(square), with: .color(base))
            c.fill(Path(CGRect(x: 0, y: -1, width: 1, height: 2)), with: .color(Color(rgb: 0x54ebed)))
        case .picture:
            if let artwork {
                let scale = 2 / CGFloat(min(artwork.width, artwork.height))
                let w = CGFloat(artwork.width)*scale, h = CGFloat(artwork.height)*scale
                c.draw(Image(decorative: artwork, scale: 1), in: CGRect(x: -w/2, y: -h/2, width: w, height: h))
            } else {
                wash([base, Color(rgb: 0xbc486e), Color(rgb: 0xffbc68), base])
                c.fill(dot(0.28, -0.25, 0.37), with: .color(Color(rgb: 0xffdb88)))
                for i in 0..<6 {
                    var ridge = Path()
                    ridge.move(to: CGPoint(x: -1, y: 1))
                    for j in 0...90 {
                        let x = Double(j)/45-1
                        let y = 0.16*Double(i) + 0.14*sin(5*x+Double(i)*2) + 0.06*random()
                        ridge.addLine(to: CGPoint(x: x, y: y))
                    }
                    ridge.addLine(to: CGPoint(x: 1, y: 1))
                    c.fill(ridge, with: .color(base.opacity(0.42+Double(i)*0.1)))
                }
            }
        case .bone:
            wash([Color(rgb: 0xe3ca9c), base, Color(rgb: 0xf2dfbf)])
            for _ in 0..<160 {
                c.fill(dot(random()*2-1, random()*2-1, random()*0.009), with: .color(.brown.opacity(0.45)))
            }
        case .clear:
            c.fill(Path(square), with: .radialGradient(Gradient(colors: [
                base.opacity(0.45), .white.opacity(0.12), base.opacity(0.18), .white.opacity(0.52)
            ]), center: .zero, startRadius: 0.31, endRadius: 1))
        default: break
        }
    }
}
