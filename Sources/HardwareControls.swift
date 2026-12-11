import SwiftUI

struct DeckKeyStyle: ButtonStyle {
    let skin: StudioSkin
    var active = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        let palette = skin.palette
        let isPhysical = skin == .graphite || skin == .chrome || skin == .walnut
        let radius: CGFloat = isPhysical ? 5 : skin == .porcelain ? 12 : 9
        let housing = RoundedRectangle(cornerRadius: radius)
        let fill = keyColors(palette)
        let text = prominent && (skin == .studio || skin == .porcelain) ? palette.onButton
            : (active || prominent ? palette.accent : palette.text)
        return configuration.label
            .foregroundStyle(text)
            .background(housing.fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom)))
            .overlay(housing.strokeBorder(active ? palette.accent.opacity(0.42) : palette.border))
            .overlay(alignment: .top) {
                if isPhysical {
                    Capsule().fill(Color.white.opacity(skin == .chrome ? 0.87 : 0.20))
                        .frame(height: 0.7)
                        .padding(.horizontal, 3)
                        .padding(.top, 1)
                }
            }
            .shadow(color: .black.opacity(isPhysical ? 0.24 : 0), radius: 1, y: configuration.isPressed ? 0 : 2)
            .brightness(configuration.isPressed ? (palette.scheme == .dark ? 0.07 : -0.08) : 0)
            .offset(y: isPhysical && configuration.isPressed ? 1 : 0)
            .contentShape(housing)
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
            .fill(enabled ? skin.palette.accent : inactive)
            .frame(width: 6, height: 6)
            .shadow(color: enabled ? skin.palette.accent.opacity(0.62) : .clear, radius: 3)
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
        let base = CGRect(x: left, y: y - 2, width: width, height: 4)
        context.fill(Path(roundedRect: base, cornerRadius: 2), with: .color(palette.border))
        context.fill(Path(roundedRect: CGRect(x: left, y: y - 2, width: width * position, height: 4), cornerRadius: 2),
                     with: .color(palette.accent))
        let cap = Path(ellipseIn: CGRect(x: thumb - 6, y: y - 6, width: 12, height: 12))
        context.fill(cap, with: .color(skin == .porcelain ? palette.panel : palette.button))
        context.stroke(cap, with: .color(palette.accent), lineWidth: 1.3)
    }

    private func drawVertical(_ context: GraphicsContext, _ size: CGSize) {
        let palette = skin.palette
        let x = size.width / 2
        let height = size.height - 16
        let rail = Path(roundedRect: CGRect(x: x - 2.5, y: 5, width: 5, height: size.height - 10), cornerRadius: 2)
        context.fill(rail, with: .color(.black.opacity(0.66)))
        context.stroke(rail, with: .color(palette.border), lineWidth: 0.8)
        for mark in 0...8 {
            let y = 8 + height * Double(mark) / 8
            let length = mark.isMultiple(of: 4) ? 10.0 : 6.0
            for sign in [-1.0, 1.0] {
                let start = x + sign * 8
                var tick = Path()
                tick.move(to: CGPoint(x: start, y: y))
                tick.addLine(to: CGPoint(x: start + sign * length, y: y))
                context.stroke(tick, with: .color(palette.secondary.opacity(mark.isMultiple(of: 4) ? 0.76 : 0.39)), lineWidth: 0.7)
            }
        }
        let top = 8 + height * (1 - position) - 5
        let cap = Path(roundedRect: CGRect(x: x - 13, y: top, width: 26, height: 10), cornerRadius: 2)
        context.fill(cap, with: .linearGradient(Gradient(colors: [Color(rgb: 0x93a2aa), Color(rgb: 0x38454c)]),
                                                startPoint: CGPoint(x: x, y: top), endPoint: CGPoint(x: x, y: top + 10)))
        context.fill(Path(CGRect(x: x - 10, y: top + 4.5, width: 20, height: 1)), with: .color(palette.accent))
    }

    private func drawDial(_ context: GraphicsContext, _ size: CGSize) {
        let palette = skin.palette
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = min(size.width, size.height) / 2 - 4
        func point(_ angle: Double, _ radius: Double) -> CGPoint {
            let rad = angle * .pi / 180
            return CGPoint(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
        }
        for index in 0...20 {
            let angle = 135 + 270 * Double(index) / 20
            var tick = Path()
            tick.move(to: point(angle, r - 2))
            tick.addLine(to: point(angle, r + 1))
            context.stroke(tick, with: .color(Double(index) / 20 <= position ? palette.accent : palette.border), lineWidth: 1)
        }
        let cap = Path(ellipseIn: CGRect(x: center.x - r + 4, y: center.y - r + 4,
                                         width: (r - 4) * 2, height: (r - 4) * 2))
        let colors = skin == .walnut ? [Color(rgb: 0xe0be8f), Color(rgb: 0x786045), Color(rgb: 0xb79263)]
                                     : [Color(rgb: 0x59534b), Color(rgb: 0x292623), Color(rgb: 0x120f0e)]
        context.fill(cap, with: .linearGradient(Gradient(colors: colors), startPoint: point(215, r), endPoint: point(40, r)))
        context.stroke(cap, with: .color(.black.opacity(0.57)), lineWidth: 1.1)
        var indexMark = Path()
        let angle = 135 + 270 * position
        indexMark.move(to: point(angle, r * 0.40))
        indexMark.addLine(to: point(angle, r - 5))
        context.stroke(indexMark, with: .color(skin == .walnut ? Color(rgb: 0x251a11) : palette.accent),
                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    private func drawWheel(_ context: GraphicsContext, _ size: CGSize) {
        let palette = skin.palette
        let width = min(78.0, size.width - 8)
        let rect = CGRect(x: (size.width - width) / 2, y: (size.height - 18) / 2, width: width, height: 18)
        let face = Path(roundedRect: rect, cornerRadius: 4)
        context.fill(face, with: .linearGradient(Gradient(colors: [Color(rgb: 0x596d79), Color(rgb: 0xe2edf3), Color(rgb: 0x899ba6)]),
                                                 startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        context.stroke(face, with: .color(palette.border), lineWidth: 1)
        let phase = (position * 35).truncatingRemainder(dividingBy: 5)
        for index in 0..<14 {
            let x = rect.minX + 4 + Double(index) * 5 + phase
            if x < rect.maxX - 3 {
                context.fill(Path(CGRect(x: x, y: rect.minY + 3, width: 0.65, height: rect.height - 6)), with: .color(.black.opacity(0.42)))
            }
        }
        let mark = rect.minX + 3 + (rect.width - 6) * position
        context.fill(Path(CGRect(x: mark - 1, y: rect.maxY - 2, width: 2, height: 4)), with: .color(palette.accent))
    }
}
