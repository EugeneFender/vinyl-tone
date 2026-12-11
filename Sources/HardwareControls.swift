import SwiftUI

struct DeckKeyStyle: ButtonStyle {
    let skin: StudioSkin
    var active = false
    var prominent = false
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    func makeBody(configuration: Configuration) -> some View {
        let palette = skin.palette
        let radius: CGFloat = skin == .porcelain ? 11 : skin == .studio ? 8 : 5
        let housing = RoundedRectangle(cornerRadius: radius)
        let text = prominent && (skin == .studio || skin == .porcelain) ? palette.onButton
            : (active || prominent ? palette.accent : palette.text)
        let travel: CGFloat = configuration.isPressed ? 1.3 : 0

        return configuration.label
            .foregroundStyle(text)
            .offset(y: travel * 0.7)
            .background {
                Canvas { context, size in
                    let outer = CGRect(origin: .zero, size: size)
                    let rim = Path(roundedRect: outer, cornerRadius: radius)
                    let base = skin == .porcelain || skin == .chrome
                        ? palette.secondary.opacity(0.46) : Color.black.opacity(0.68)
                    context.fill(rim, with: .color(base))

                    let face = CGRect(x: 1, y: 1 + travel, width: max(0, size.width - 2),
                                      height: max(0, size.height - 3 - travel))
                    let cap = Path(roundedRect: face, cornerRadius: max(1, radius - 1))
                    context.fill(cap, with: .linearGradient(Gradient(colors: keyColors(palette)),
                        startPoint: CGPoint(x: 0, y: face.minY), endPoint: CGPoint(x: size.width * 0.10, y: face.maxY)))
                    let material: SurfaceMaterial = skin == .walnut ? .brushed : .plinth(for: skin)
                    material.draw(in: context, bounds: face, clip: cap,
                                  opacity: skin == .chrome ? 0.38 : prominent ? 0.10 : 0.20, blend: .overlay)
                    context.stroke(cap, with: .linearGradient(Gradient(colors: [
                        .white.opacity(skin == .chrome || skin == .porcelain ? 0.85 : 0.40),
                        .white.opacity(0.08), .black.opacity(0.35)
                    ]), startPoint: CGPoint(x: 0, y: face.minY), endPoint: CGPoint(x: 0, y: face.maxY)), lineWidth: 1)
                    if active {
                        let seat = Path(roundedRect: outer.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius)
                        context.stroke(seat, with: .color(palette.accent.opacity(0.63)), lineWidth: 0.85)
                    }
                }
                .accessibilityHidden(true)
            }
            .shadow(color: .black.opacity(configuration.isPressed ? 0.12 : 0.25),
                    radius: configuration.isPressed ? 0.5 : 1.7, y: configuration.isPressed ? 0 : 1.5)
            .contentShape(housing)
            .animation(reducedMotion ? nil : .spring(response: 0.21, dampingFraction: 0.76), value: configuration.isPressed)
    }

    private func keyColors(_ palette: StudioPalette) -> [Color] {
        switch skin {
        case .studio:
            prominent ? [palette.button, palette.button.opacity(0.9)]
                : [palette.accent.opacity(active ? 0.17 : 0.04), palette.accent.opacity(active ? 0.09 : 0.02)]
        case .graphite:
            active || prominent ? [Color(rgb: 0x34434b), Color(rgb: 0x182127)]
                : [Color(rgb: 0x273039), Color(rgb: 0x11171d)]
        case .porcelain:
            prominent ? [palette.button, palette.button] : [active ? palette.inset : palette.panel,
                                                              active ? palette.inset : palette.panel]
        case .chrome:
            active || prominent ? [Color(rgb: 0xf4fafc), Color(rgb: 0xc0cdd5), Color(rgb: 0xe5edf2)]
                : [Color(rgb: 0xecf3f7), Color(rgb: 0xb7c4ce)]
        case .walnut:
            active || prominent ? [Color(rgb: 0x76563a), Color(rgb: 0x443022)]
                : [Color(rgb: 0x513b2a), Color(rgb: 0x2d2017)]
        }
    }
}

struct DeckPowerLabel: View {
    let skin: StudioSkin
    let enabled: Bool
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            switch skin {
            case .studio:
                Image(systemName: "power")
            case .graphite:
                indicator(inactive: Color(rgb: 0x3c5552), square: true)
                Image(systemName: enabled ? "stop.fill" : "play.fill")
                    .font(.system(size: 9))
            case .porcelain:
                Capsule()
                    .fill(enabled ? .white.opacity(0.40) : .black.opacity(0.20))
                    .overlay(alignment: enabled ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 9, height: 9).padding(2)
                    }
                    .frame(width: 23, height: 13)
            case .chrome:
                indicator(inactive: Color(rgb: 0x983a35), square: false)
                Image(systemName: enabled ? "stop.fill" : "play.fill")
                    .font(.system(size: 9))
            case .walnut:
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(rgb: 0x221710))
                    .frame(width: 21, height: 15)
                    .overlay(alignment: enabled ? .trailing : .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LinearGradient(colors: [Color(rgb: 0xe0c396), Color(rgb: 0x8e6a43)],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(width: 10, height: 11)
                            .padding(2)
                    }
            }
            Text(title)
                .lineLimit(1)
        }
        .font(.system(size: 12, weight: .semibold))
        .frame(minWidth: 118)
        .padding(.horizontal, 8)
        .frame(height: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    private func indicator(inactive: Color, square: Bool) -> some View {
        RoundedRectangle(cornerRadius: square ? 1 : 4)
            .fill(RadialGradient(colors: [enabled ? .white : inactive, enabled ? skin.palette.accent : .black.opacity(0.7)],
                                 center: .topLeading, startRadius: 0, endRadius: 7))
            .frame(width: 7, height: 7)
            .overlay(RoundedRectangle(cornerRadius: square ? 1 : 4).strokeBorder(.black.opacity(0.35), lineWidth: 0.7))
            .shadow(color: enabled ? skin.palette.accent.opacity(0.82) : .clear, radius: 4)
            .accessibilityHidden(true)
    }
}

@MainActor
private final class KnobTracking: ObservableObject {
    var origin: Double?
}

struct DeckAdjustment: View {
    let skin: StudioSkin
    let title: String
    let renderedValue: String
    @Binding var position: Double
    var accessibilityStep = 0.05
    var compact = false
    @StateObject private var tracking = KnobTracking()
    @FocusState private var focused: Bool

    private enum Mechanism { case horizontal, vertical, dial, wheel }

    private var mechanism: Mechanism {
        switch skin {
        case .studio, .walnut: .dial
        case .graphite: compact ? .horizontal : .vertical
        case .porcelain: .horizontal
        case .chrome: .wheel
        }
    }

    var body: some View {
        let height: CGFloat = switch mechanism {
        case .horizontal: 27
        case .vertical: 57
        case .dial: compact ? 40 : 52
        case .wheel: 30
        }
        let palette = skin.palette
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Text(title).lineLimit(1).foregroundStyle(palette.text)
                Spacer(minLength: 2)
                Text(renderedValue).monospacedDigit().foregroundStyle(palette.accent)
            }
            .font(.system(size: 11, weight: .medium))
            .accessibilityHidden(true)

            GeometryReader { geometry in
                Canvas { context, size in
                    switch mechanism {
                    case .horizontal: drawHorizontal(context, size)
                    case .vertical: drawVertical(context, size)
                    case .dial: drawDial(context, size)
                    case .wheel: drawWheel(context, size)
                    }
                }
                .background(focused ? palette.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { movement in
                        let width = geometry.size.width
                        let height = geometry.size.height
                        switch mechanism {
                        case .horizontal:
                            set((movement.location.x - 8) / max(1, width - 16))
                        case .vertical:
                            set(1 - (movement.location.y - 8) / max(1, height - 16))
                        case .dial, .wheel:
                            if tracking.origin == nil { tracking.origin = position }
                            let delta = movement.translation.width - movement.translation.height
                            set((tracking.origin ?? position) + delta / 140)
                        }
                    }
                    .onEnded { _ in tracking.origin = nil })
            }
            .frame(height: height)
            .focusable()
            .focused($focused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { key in
                let increasing = key.key == .rightArrow || key.key == .upArrow
                adjust(increasing ? 1 : -1)
                return .handled
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(renderedValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(1)
            case .decrement: adjust(-1)
            @unknown default: break
            }
        }
    }

    private func adjust(_ direction: Double) { set(position + direction * accessibilityStep) }
    private func set(_ value: Double) { position = min(1, max(0, value)) }

    private func drawHorizontal(_ context: GraphicsContext, _ size: CGSize) {
        let palette = skin.palette
        let left = 8.0
        let width = max(1, size.width - 16)
        let y = size.height / 2
        let thumb = left + width * position
        let track = CGRect(x: left, y: y - 3, width: width, height: 6)
        recessedTrack(in: context, bounds: track)
        let trace = Path(roundedRect: CGRect(x: left + 1, y: y - 0.65, width: max(0, width * position - 1), height: 1.3),
                         cornerRadius: 0.65)
        context.fill(trace, with: .color(palette.accent.opacity(0.79)))
        let bounds = CGRect(x: thumb - 6, y: y - 7.5, width: 12, height: 15)
        let face = Path(roundedRect: bounds, cornerRadius: skin == .porcelain ? 6 : 2)
        context.fill(face.offsetBy(dx: 0.5, dy: 2), with: .color(.black.opacity(0.46)))
        context.fill(face, with: .linearGradient(Gradient(colors: skin == .porcelain
            ? [.white, Color(rgb: 0xf2e8dd), Color(rgb: 0xa99c91)]
            : [Color(rgb: 0xb9c7cd), Color(rgb: 0x627078), Color(rgb: 0x2f383e)]),
            startPoint: CGPoint(x: thumb - 5, y: bounds.minY), endPoint: CGPoint(x: thumb + 4, y: bounds.maxY)))
        context.stroke(face, with: .color(palette.accent.opacity(0.71)), lineWidth: 0.75)
        context.fill(Path(roundedRect: CGRect(x: thumb - 0.55, y: y - 4, width: 1.1, height: 8), cornerRadius: 0.4),
                     with: .color(palette.accent.opacity(0.91)))
    }

    private func drawVertical(_ context: GraphicsContext, _ size: CGSize) {
        let palette = skin.palette
        let x = size.width / 2
        let height = size.height - 16
        recessedTrack(in: context, bounds: CGRect(x: x - 3, y: 5, width: 6, height: size.height - 10))
        for mark in 0...8 {
            let y = 8 + height * Double(mark) / 8
            let length = mark.isMultiple(of: 4) ? 11.0 : 6.0
            for sign in [-1.0, 1.0] {
                let start = x + sign * 8
                let tick = Path { path in
                    path.move(to: CGPoint(x: start, y: y))
                    path.addLine(to: CGPoint(x: start + sign * length, y: y))
                }
                context.stroke(tick.offsetBy(dx: 0, dy: 0.6), with: .color(.black.opacity(0.75)), lineWidth: 0.9)
                context.stroke(tick, with: .color(palette.secondary.opacity(mark.isMultiple(of: 4) ? 0.82 : 0.42)), lineWidth: 0.55)
            }
        }
        let top = 8 + height * (1 - position) - 5
        let bounds = CGRect(x: x - 15, y: top, width: 30, height: 11)
        let cap = Path(roundedRect: bounds, cornerRadius: 2.5)
        context.fill(cap.offsetBy(dx: 0, dy: 2.6), with: .color(.black.opacity(0.60)))
        context.fill(cap, with: .linearGradient(Gradient(colors: [Color(rgb: 0xd3dde0), Color(rgb: 0x77868b),
            Color(rgb: 0x444f54), Color(rgb: 0x21282d)]),
            startPoint: CGPoint(x: x, y: top), endPoint: CGPoint(x: x, y: top + 11)))
        SurfaceMaterial.brushed.draw(in: context, bounds: bounds, clip: cap, opacity: 0.32, blend: .overlay)
        context.stroke(cap, with: .color(.white.opacity(0.31)), lineWidth: 0.65)
        let index = Path(CGRect(x: x - 11, y: top + 4.5, width: 22, height: 1))
        context.fill(index.offsetBy(dx: 0, dy: 0.55), with: .color(.black.opacity(0.74)))
        context.fill(index, with: .color(palette.accent))
    }

    private func recessedTrack(in context: GraphicsContext, bounds: CGRect) {
        let corner = min(bounds.width, bounds.height) / 2
        let bezel = bounds.insetBy(dx: -1, dy: -0.9)
        context.fill(Path(roundedRect: bezel, cornerRadius: corner + 1), with: .linearGradient(
            Gradient(colors: [.black.opacity(0.65), .white.opacity(0.40)]),
            startPoint: CGPoint(x: bezel.minX, y: bezel.minY), endPoint: CGPoint(x: bezel.minX + 3, y: bezel.maxY)))
        let track = Path(roundedRect: bounds, cornerRadius: corner)
        context.fill(track, with: .linearGradient(Gradient(colors: [Color(rgb: 0x090807), Color(rgb: 0x292827)]),
            startPoint: CGPoint(x: bounds.minX, y: bounds.minY), endPoint: CGPoint(x: bounds.minX + 4, y: bounds.maxY)))
    }

    private func drawDial(_ context: GraphicsContext, _ size: CGSize) {
        let palette = skin.palette
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = max(4, min(size.width, size.height) / 2 - 3)
        func point(_ angle: Double, _ radius: Double) -> CGPoint {
            let rad = angle * .pi / 180
            return CGPoint(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
        }
        func circle(_ radius: Double) -> Path {
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        let brass = skin == .walnut
        for index in 0...24 {
            let angle = 135 + 270 * Double(index) / 24
            let tick = Path { path in
                path.move(to: point(angle, r - (index.isMultiple(of: 6) ? 3.1 : 1.7)))
                path.addLine(to: point(angle, r + 1.4))
            }
            context.stroke(tick.offsetBy(dx: 0.3, dy: 0.5), with: .color(.black.opacity(0.82)), lineWidth: 1.15)
            context.stroke(tick, with: .color(Double(index) / 24 <= position ? palette.accent : palette.secondary.opacity(0.56)),
                           lineWidth: index.isMultiple(of: 6) ? 1.0 : 0.55)
        }
        let outside = r - 3.2
        context.fill(circle(outside + 0.9).offsetBy(dx: 1.2, dy: 2.4), with: .color(.black.opacity(0.68)))
        context.fill(circle(outside), with: .linearGradient(Gradient(colors: brass
            ? [Color(rgb: 0xf5d7a2), Color(rgb: 0x6b452b), Color(rgb: 0xc5a672)]
            : [Color(rgb: 0x77756c), Color(rgb: 0x16191b), Color(rgb: 0x4b4a44)]),
            startPoint: point(225, r), endPoint: point(48, r)))
        for index in 0..<54 {
            let angle = Double(index) * 360 / 54 + 135 + 270 * position
            let cut = Path { path in
                path.move(to: point(angle, outside - 2.4))
                path.addLine(to: point(angle, outside - 0.3))
            }
            context.stroke(cut, with: .color(.black.opacity(0.59)), lineWidth: 0.48)
        }
        let inner = outside - 2.1
        let cap = circle(inner)
        context.fill(cap, with: .conicGradient(Gradient(colors: brass
            ? [Color(rgb: 0x9b744f), Color(rgb: 0xf5d49a), Color(rgb: 0x886140), Color(rgb: 0xc8a46e), Color(rgb: 0x9b744f)]
            : [Color(rgb: 0x242524), Color(rgb: 0x66635a), Color(rgb: 0x191919), Color(rgb: 0x484741), Color(rgb: 0x242524)]),
            center: center, angle: .degrees(32)))
        for step in 0..<12 {
            context.stroke(circle(inner * (0.30 + Double(step) * 0.059)),
                           with: .color(.white.opacity(step.isMultiple(of: 3) ? 0.12 : 0.055)), lineWidth: 0.40)
        }
        context.stroke(cap, with: .color(.white.opacity(0.20)), lineWidth: 0.65)
        let angle = 135 + 270 * position
        let index = Path { path in
            path.move(to: point(angle, inner * 0.40))
            path.addLine(to: point(angle, inner - 0.4))
        }
        context.stroke(index.offsetBy(dx: 0, dy: 0.6), with: .color(.black.opacity(0.80)),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round))
        context.stroke(index, with: .color(brass ? Color(rgb: 0x3c291c) : palette.accent),
                       style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
    }

    private func drawWheel(_ context: GraphicsContext, _ size: CGSize) {
        let width = min(92.0, max(12, size.width - 10))
        let rect = CGRect(x: (size.width - width) / 2, y: (size.height - 18) / 2, width: width, height: 18)
        recessedTrack(in: context, bounds: rect.insetBy(dx: -2, dy: -1))
        let face = Path(roundedRect: rect, cornerRadius: 3)
        context.fill(face, with: .linearGradient(Gradient(stops: [
            .init(color: Color(rgb: 0x2e3a42), location: 0),
            .init(color: Color(rgb: 0x82949e), location: 0.23),
            .init(color: Color(rgb: 0xf1f7f9), location: 0.43),
            .init(color: Color(rgb: 0xabbcc3), location: 0.54),
            .init(color: Color(rgb: 0x6c7d86), location: 0.77),
            .init(color: Color(rgb: 0x2d373f), location: 1)
        ]), startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        var ribs = context
        ribs.clip(to: face)
        let step = 3.8
        let phase = (position * 71).truncatingRemainder(dividingBy: step)
        for tick in stride(from: rect.minX - step, to: rect.maxX + step, by: step) {
            let x = tick + phase
            let cut = Path(CGRect(x: x, y: rect.minY + 1.5, width: 0.85, height: rect.height - 3))
            ribs.fill(cut, with: .color(.black.opacity(0.58)))
            ribs.fill(cut.offsetBy(dx: 0.85, dy: 0), with: .color(.white.opacity(0.45)))
        }
        context.stroke(face, with: .color(.black.opacity(0.55)), lineWidth: 0.9)
        let mark = rect.minX + 3 + (rect.width - 6) * position
        let indicator = Path(CGRect(x: mark - 0.85, y: rect.maxY - 3, width: 1.7, height: 4))
        context.fill(indicator, with: .color(skin.palette.accent))
    }
}
