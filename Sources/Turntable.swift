import SwiftUI

struct TurntableMotion {
    static let transitionDuration = 0.95
    private static let turnStart = 0.63
    private static let degreesPerSecond = 200.0

    private var progress = 0.0
    private var angle = 0.0
    private var anchor = 0.0
    private var engaged = false

    struct Frame {
        var progress: Double
        var angle: Double

        var swing: Double { TurntableMotion.smooth((progress - 0.05) / 0.38) }
        var lowering: Double { TurntableMotion.smooth((progress - 0.43) / 0.20) }
    }

    mutating func setEngaged(_ value: Bool, at time: Double) {
        let current = frame(at: time)
        progress = current.progress
        angle = current.angle
        anchor = time
        engaged = value
    }

    func frame(at time: Double) -> Frame {
        let duration = Self.transitionDuration
        let elapsed = max(0, time - anchor)
        let direction = engaged ? 1.0 : -1.0
        let position = progress + direction * elapsed / duration
        let clamped = min(1, max(0, position))
        let ramp = direction * duration * (Self.integral(clamped) - Self.integral(progress))
        let fullSpeed = engaged ? max(0, position - 1) * duration : 0
        let rotation = (angle + (ramp + fullSpeed) * Self.degreesPerSecond).truncatingRemainder(dividingBy: 360)
        return Frame(progress: clamped, angle: rotation)
    }

    private static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private static func integral(_ progress: Double) -> Double {
        let span = 1 - turnStart
        let t = max(0, (progress - turnStart) / span)
        return span * t * t * t * (1 - t / 2)
    }
}

@MainActor
private final class TurntableAnimation: ObservableObject {
    @Published private(set) var parked = true
    private var motion = TurntableMotion()

    func frame() -> TurntableMotion.Frame {
        motion.frame(at: ProcessInfo.processInfo.systemUptime)
    }

    func update(engaged: Bool) async {
        motion.setEngaged(engaged, at: ProcessInfo.processInfo.systemUptime)
        if engaged {
            parked = false
        } else if !parked {
            try? await Task.sleep(for: .seconds(TurntableMotion.transitionDuration + 0.04))
            if !Task.isCancelled { parked = true }
        }
    }
}

struct TurntableView<Record: View>: View {
    let engaged: Bool
    let skin: StudioSkin
    let record: Record
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var animation = TurntableAnimation()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || animation.parked)) { _ in
            let frame = reduceMotion
                ? TurntableMotion.Frame(progress: engaged ? 1 : 0, angle: 0)
                : animation.frame()
            ZStack(alignment: .topLeading) {
                if skin != .studio {
                    DeckSurface(skin: skin)
                        .equatable()
                        .shadow(color: .black.opacity(0.27), radius: 7, y: 5)
                }
                record
                    .frame(width: skin == .studio ? 261 : 252, height: skin == .studio ? 261 : 252)
                    .rotationEffect(.degrees(frame.angle))
                    .shadow(color: .black.opacity(0.58), radius: 15, y: 10)
                    .position(x: 135, y: 145)
                if skin == .chrome {
                    LinearTonearm(swing: frame.swing, lowering: frame.lowering)
                } else {
                    Tonearm(skin: skin, swing: frame.swing, lowering: frame.lowering)
                }
            }
            .frame(width: 305, height: 286)
        }
        .task(id: engaged) { await animation.update(engaged: engaged) }
        .accessibilityHidden(true)
    }
}

private struct Tonearm: View {
    let skin: StudioSkin
    let swing: Double
    let lowering: Double

    var body: some View {
        Canvas { context, _ in
            let pivot = CGPoint(x: 263, y: 49)
            let rest = CGPoint(x: 272, y: 170)
            func circle(center: CGPoint, radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                       width: 2 * radius, height: 2 * radius))
            }

            context.fill(circle(center: rest, radius: 9), with: .color(.black.opacity(0.65)))
            context.stroke(circle(center: rest, radius: 9), with: .color(.white.opacity(0.12)), lineWidth: 1)
            context.fill(circle(center: pivot, radius: 24).offsetBy(dx: 0, dy: 5), with: .color(.black.opacity(0.55)))
            context.fill(circle(center: pivot, radius: 22), with: .linearGradient(
                Gradient(colors: [Color(white: 0.29), Color(white: 0.10)]),
                startPoint: CGPoint(x: 251, y: 29), endPoint: CGPoint(x: 275, y: 71)
            ))
            context.stroke(circle(center: pivot, radius: 22), with: .color(.white.opacity(0.19)), lineWidth: 1)
            context.fill(circle(center: pivot, radius: 14), with: .color(Color(white: 0.11)))
            context.stroke(circle(center: pivot, radius: 14), with: .color(.white.opacity(0.08)), lineWidth: 1)

            var arm = context
            arm.translateBy(x: pivot.x, y: pivot.y)
            arm.rotate(by: .degrees(20.8 * swing))
            let lift = lowering * 3
            let bend = skin == .porcelain ? 5.0 : 18.0
            var tube = Path()
            tube.move(to: CGPoint(x: 0, y: -14))
            tube.addLine(to: CGPoint(x: 0, y: 105))
            tube.addQuadCurve(to: CGPoint(x: bend * 0.55, y: 143), control: CGPoint(x: 0, y: 125))
            tube.addLine(to: CGPoint(x: bend, y: 163 + lift))
            let shadow = StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round)
            arm.stroke(tube.offsetBy(dx: 3 - 2 * lowering, dy: 5 - 3 * lowering),
                       with: .color(.black.opacity(0.55)), style: shadow)
            arm.stroke(tube, with: .linearGradient(
                Gradient(colors: skin.armColors),
                startPoint: CGPoint(x: -6, y: 0), endPoint: CGPoint(x: 18, y: 139)
            ), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            arm.stroke(tube.offsetBy(dx: -1.1, dy: 0), with: .color(.white.opacity(0.36)),
                       style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            arm.fill(Path(roundedRect: CGRect(x: -9, y: -27, width: 18, height: 29), cornerRadius: 5),
                     with: .linearGradient(Gradient(colors: [Color(white: 0.39), Color(white: 0.13)]),
                                           startPoint: CGPoint(x: -9, y: -23), endPoint: CGPoint(x: 9, y: -1)))
            arm.fill(circle(center: .zero, radius: 6), with: .color(Color(white: 0.52)))
            arm.stroke(circle(center: .zero, radius: 6), with: .color(.white.opacity(0.3)), lineWidth: 1)

            arm.translateBy(x: bend, y: 161 + lift)
            arm.rotate(by: .degrees(skin == .porcelain ? -5 : -16))
            arm.fill(Path(roundedRect: CGRect(x: -10, y: 0, width: 20, height: 24), cornerRadius: 4),
                     with: .color(Color(red: 0.12, green: 0.13, blue: 0.14)))
            arm.stroke(Path(roundedRect: CGRect(x: -10, y: 0, width: 20, height: 24), cornerRadius: 4),
                       with: .color(.white.opacity(0.25)), lineWidth: 1)
            arm.fill(Path(roundedRect: CGRect(x: -7, y: 16, width: 14, height: 7), cornerRadius: 2),
                     with: .color(skin.labelColors[1]))
            arm.fill(circle(center: CGPoint(x: 0, y: 6), radius: 1.6), with: .color(Color(white: 0.58)))
        }
    }
}


private struct LinearTonearm: View {
    let swing: Double
    let lowering: Double

    var body: some View {
        Canvas { context, _ in
            let x = 282.0
            let y = 168.0 + 5 * swing
            let reach = 18.0 + 19 * swing
            let tip = CGPoint(x: x - reach, y: y + 2 * lowering)
            let rail = Path(roundedRect: CGRect(x: x - 7, y: 34, width: 14, height: 204), cornerRadius: 3)
            context.fill(rail, with: .color(Color(rgb: 0x24343e)))
            context.stroke(rail, with: .color(.white.opacity(0.62)), lineWidth: 0.7)

            let groove = Path(CGRect(x: x - 1, y: 39, width: 2, height: 194))
            context.fill(groove, with: .color(Color(rgb: 0x849299)))
            let carriage = Path(roundedRect: CGRect(x: x - 14, y: y - 8, width: 25, height: 17), cornerRadius: 3)
            let silver = Gradient(colors: StudioSkin.chrome.armColors)
            let start = CGPoint(x: x - 14, y: y - 8)
            let end = CGPoint(x: x + 4, y: y + 8)
            context.fill(carriage, with: .linearGradient(silver, startPoint: start, endPoint: end))
            context.stroke(carriage, with: .color(.black.opacity(0.62)), lineWidth: 0.8)

            var arm = Path()
            arm.move(to: CGPoint(x: x - 6, y: y))
            arm.addLine(to: CGPoint(x: tip.x + 4, y: tip.y))
            context.stroke(arm.offsetBy(dx: 1, dy: 2.6 - 1.9 * lowering),
                           with: .color(.black.opacity(0.34)), lineWidth: 7)
            context.stroke(arm, with: .linearGradient(silver, startPoint: start, endPoint: end),
                           style: StrokeStyle(lineWidth: 6, lineCap: .round))
            let pickup = Path(roundedRect: CGRect(x: tip.x - 6, y: tip.y - 4, width: 14, height: 8), cornerRadius: 1.5)
            context.fill(pickup, with: .color(Color(rgb: 0x18242b)))
            context.stroke(pickup, with: .color(.white.opacity(0.43)), lineWidth: 0.65)
            context.fill(Path(CGRect(x: tip.x - 4, y: tip.y - 1.6, width: 4, height: 3.2)),
                         with: .color(Color(rgb: 0x83b1ba)))
        }
    }
}
