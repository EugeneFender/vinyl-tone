import SwiftUI

struct TubeLighting<Content: View>: View {
    @ObservedObject var presentation: AmplifierPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let content: ([Double]) -> Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30,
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
    var pointer = 0.0
    static let aspectRatio: CGFloat = 3

    var body: some View {
        let scaleFace = model == .headroom ? AnalogScale.face : nil
        Canvas { context, size in
            let scale = min(size.width / 1254, size.height / 418)
            var drawing = context
            drawing.translateBy(x: (size.width - 1254 * scale) / 2, y: (size.height - 418 * scale) / 2)
            drawing.scaleBy(x: scale, y: scale)
            let bounds = CGRect(x: 0, y: 0, width: 1254, height: 418)
            drawing.clip(to: Path(roundedRect: bounds, cornerRadius: 22))
            if let image = ChassisPortrait.images[model] {
                drawing.draw(image, in: bounds)
            }
            if let scaleFace {
                var gauge = drawing
                gauge.clip(to: Path(roundedRect: CGRect(x: 545, y: 270, width: 162, height: 69), cornerRadius: 4))
                gauge.draw(Image(decorative: scaleFace, scale: 1), in: CGRect(x: 545, y: 270, width: 162, height: 69))
                gauge.translateBy(x: 626, y: 337)
                gauge.rotate(by: .radians(AmplifierMotion.angle(pointer)))
                gauge.fill(Path(CGRect(x: -1, y: -57, width: 2, height: 58)), with: .color(.black))
                gauge.fill(Path(ellipseIn: CGRect(x: -8, y: -7, width: 16, height: 16)), with: .color(.black))
            }
            ChassisPortrait(model: model).light(in: drawing, glow: glow)
        }
        .accessibilityHidden(true)
    }
}

// These coordinates refer to the visible filament assemblies in the 1254 × 418 plates.
private struct ChassisPortrait {
    let model: TubeModel

    static let images: [TubeModel: Image] = Dictionary(uniqueKeysWithValues: TubeModel.allCases.compactMap { model in
        let file: String = switch model {
        case .singleEnded: "single-ended"
        case .pushPull: "push-pull"
        case .chime: "chime"
        case .headroom: "headroom"
        case .velvet: "velvet"
        }
        guard let url = Bundle.main.url(forResource: file, withExtension: "jpg", subdirectory: "Chassis"),
              let image = AssetPhoto.load(url) else { return nil }
        return (model, image)
    })

    private var valves: (centers: [Double], y: Double, bulb: Double, leads: Double) {
        switch model {
        case .singleEnded: ([430, 820], 179, 48, 17)
        case .pushPull: ([386, 544, 710, 870], 198, 37, 13)
        case .chime: ([430, 563, 694, 827], 198, 25, 9)
        case .headroom: ([403, 553, 704, 851], 188, 36, 12)
        case .velvet: ([388, 865], 161, 33, 11)
        }
    }

    func light(in context: GraphicsContext, glow: [Double]) {
        let valve = valves
        let warm = Color(rgb: 0xfb6126)
        let amber = Color(rgb: 0xffa64e)
        let core = Color(rgb: 0xffda8b)
        var light = context
        light.blendMode = .plusLighter

        for (x, intensity) in zip(valve.centers, glow) where intensity > 0.001 {
            let y = valve.y
            let radius = valve.bulb
            let center = CGPoint(x: x, y: y)
            let heat = min(1, max(0, intensity))
            let hot = heat * heat
            let glass = Path(ellipseIn: CGRect(x: x - radius, y: y - radius * 1.20,
                                               width: radius * 2, height: radius * 1.87))
            light.fill(glass, with: .radialGradient(Gradient(colors: [
                amber.opacity(hot * 0.49), warm.opacity(heat * 0.24), .clear
            ]), center: center, startRadius: 1, endRadius: radius))
            let reflectedY = y + radius * 0.93
            let reflection = Path(ellipseIn: CGRect(x: x - radius * 2.10, y: reflectedY - 10,
                                                   width: radius * 4.2, height: radius * 0.64))
            light.fill(reflection, with: .radialGradient(Gradient(colors: [
                warm.opacity(heat * 0.32), amber.opacity(hot * 0.13), .clear
            ]), center: CGPoint(x: x, y: reflectedY), startRadius: 0, endRadius: radius * 1.95))

            for sign in [-1.0, 1.0] {
                let lead = Path { path in
                    path.move(to: CGPoint(x: x + sign * valve.leads * 0.79, y: y + 11))
                    path.addQuadCurve(to: CGPoint(x: x + sign * valve.leads * 0.37, y: y - 12),
                                      control: CGPoint(x: x + sign * valve.leads, y: y - 4))
                    path.addLine(to: CGPoint(x: x + sign * valve.leads * 0.35, y: y - 17))
                }
                light.stroke(lead, with: .color(warm.opacity(heat * 0.63)),
                             style: StrokeStyle(lineWidth: 4.2, lineCap: .round))
                light.stroke(lead, with: .color(core.opacity(hot * 0.89)),
                             style: StrokeStyle(lineWidth: 1.45, lineCap: .round))
                let reflectionX = x + sign * radius * 0.71
                let glint = Path { path in
                    path.move(to: CGPoint(x: reflectionX - sign * 1.7, y: y + 11))
                    path.addQuadCurve(to: CGPoint(x: reflectionX + sign * 1.8, y: y - radius * 0.62),
                                      control: CGPoint(x: reflectionX + sign * 1.4, y: y + 1))
                }
                light.stroke(glint, with: .linearGradient(Gradient(colors: [amber.opacity(heat * 0.57), .clear]),
                    startPoint: CGPoint(x: x, y: y + 9), endPoint: CGPoint(x: x, y: y - radius * 0.62)),
                    style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
            }
        }
    }
}
