import SwiftUI

struct TurntableMotion {
    static let transitionDuration = 1.30
    private static let turnStart = 0.06
    private static let turnCruise = 0.62
    private static let sideDuration = 180.0
    private var degreesPerSecond = 200.0

    private var progress = 0.0
    private var angle = 0.0
    private var tracking = 0.0
    private var anchor = 0.0
    private var engaged = false

    struct Frame {
        var progress: Double
        var angle: Double
        var tracking: Double = 0

        var swing: Double { TurntableMotion.smooth((progress - 0.10) / 0.47) }
        var lowering: Double { TurntableMotion.smooth((progress - 0.59) / 0.29) }
    }

    mutating func setEngaged(_ value: Bool, at time: Double) {
        let current = frame(at: time)
        progress = current.progress
        angle = current.angle
        tracking = current.progress == 0 ? 0 : current.tracking
        anchor = time
        engaged = value
    }

    mutating func setSpeed(_ turns: Double, at time: Double) {
        setEngaged(engaged, at: time)
        degreesPerSecond = turns * 360
    }

    mutating func cue(_ value: Bool, at time: Double) {
        setEngaged(value, at: time)
        progress = value ? 0.57 : 0.10
        tracking = 0
    }

    func frame(at time: Double) -> Frame {
        let duration = Self.transitionDuration
        let elapsed = max(0, time - anchor)
        let direction = engaged ? 1.0 : -1.0
        let position = progress + direction * elapsed / duration
        let clamped = min(1, max(0, position))
        let ramp = direction * duration * (Self.integral(clamped) - Self.integral(progress))
        let fullSpeed = engaged ? max(0, position - 1) * duration : 0
        let rotation = (angle + (ramp + fullSpeed) * degreesPerSecond).truncatingRemainder(dividingBy: 360)
        let stylus = clamped == 0 ? 0 : min(1, tracking + fullSpeed / Self.sideDuration)
        return Frame(progress: clamped, angle: rotation, tracking: stylus)
    }

    private static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private static func integral(_ progress: Double) -> Double {
        let span = turnCruise - turnStart
        let t = min(1, max(0, (progress - turnStart) / span))
        return span * t * t * t * (1 - t / 2) + max(0, progress - turnCruise)
    }
}

@MainActor
final class TurntableAnimation: ObservableObject {
    @Published private(set) var parked = true
    private var motion = TurntableMotion()

    func frame() -> TurntableMotion.Frame {
        motion.frame(at: ProcessInfo.processInfo.systemUptime)
    }

    func setSpeed(_ turns: Double) {
        motion.setSpeed(turns, at: ProcessInfo.processInfo.systemUptime)
    }

    func cue(_ value: Bool) {
        motion.cue(value, at: ProcessInfo.processInfo.systemUptime)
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

struct TurntableView: View {
    let engaged: Bool
    let skin: StudioSkin
    let record: RecordView
    let strings: AppStrings
    @ObservedObject var animation: TurntableAnimation
    let showsDeck: Bool
    let changePressing: (Pressing) -> Void
    let setPower: (Bool) -> Void
    var playback: (() -> Double)? = nil
    var placeNeedle: ((Double) -> Void)? = nil
    var sizeRatio: Double = 1
    var mountedID: UUID? = nil
    var side = 0
    var empty = false
    var eject: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var previousID: UUID?
    @State private var previousSide = 0
    @State private var tilt = 0.0
    @State private var liftY: CGFloat = 0
    @State private var visibility = 1.0

    private var deckKey: String { (mountedID?.uuidString ?? "-") + String(side) }
    @GestureState private var drag: CGFloat?

    private func surface(_ angle: Double) -> RecordView {
        var view = record
        if view.pressing.isLiquid { view.phase = angle * .pi / 180 }
        return view
    }

    private func pickup(_ swing: Double, tracking: Double) -> CGPoint {
        if skin == .chrome {
            return CGPoint(x: 264 - (19 + 29 * tracking) * swing, y: 168 - (5 + 20 * tracking) * swing)
        }
        let angle = (20.8 + 16 * tracking) * swing * .pi / 180
        let bend = skin == .porcelain ? 6.0 : 21.0
        return CGPoint(x: 263 + bend * cos(angle) - 174 * sin(angle),
                       y: 49 + bend * sin(angle) + 174 * cos(angle))
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion || animation.parked)) { _ in
            let base = reduceMotion
                ? TurntableMotion.Frame(progress: engaged ? 1 : 0, angle: 0)
                : animation.frame()
            // Media timestamps may jump or arrive late. Only the stylus follows seeks.
            let frame = TurntableMotion.Frame(progress:base.progress,angle:base.angle,
                tracking:playback?() ?? base.tracking)
            let start = (1-sizeRatio)*(skin == .chrome ? 3.6 : 2.45)
            let tracking = start + frame.tracking*sizeRatio
            let reach = skin == .chrome ? 19 + 29 * tracking : 62 + 44 * tracking
            let swing = min(1, max(0, frame.swing - (drag ?? 0) / reach))
            let lift = drag == nil ? frame.lowering : 0
            ZStack(alignment: .topLeading) {
                if showsDeck {
                    DeckSurface(skin: skin)
                        .equatable()
                        .shadow(color: .black.opacity(0.27), radius: 7, y: 5)
                }
                let full: CGFloat = skin == .studio ? 261 : 252
                let diameter = full * sizeRatio
                if sizeRatio < 1 || empty || mountedID != nil {
                    Circle().fill(LinearGradient(colors:[Color(white:0.16),Color(white:0.055)],startPoint:.topLeading,endPoint:.bottomTrailing))
                        .overlay(Circle().stroke(.white.opacity(0.2),lineWidth:1))
                        .overlay(Circle().inset(by:6).stroke(.black.opacity(0.45),lineWidth:2))
                        .frame(width:full,height:full).position(x:135,y:145)
                }
                ZStack {
                surface(frame.angle)
                    .frame(width: diameter, height: diameter)
                    .rotationEffect(.degrees(frame.angle))
                    .shadow(color: .black.opacity(0.82), radius: 3.5, x: 1, y: 4)
                    .shadow(color: .black.opacity(0.55), radius: 12, x: 3, y: 9)
                    .position(x: 135, y: 145)
                RecordLight(skin: skin)
                    .frame(width: diameter, height: diameter)
                    .position(x: 135, y: 145)
                Circle().fill(.clear)
                    .frame(width: diameter, height: diameter)
                    .contentShape(Circle())
                    .simultaneousGesture(DragGesture(minimumDistance:24).onEnded { v in
                        if mountedID != nil && v.translation.height < -65 && abs(v.translation.width) < -v.translation.height {
                            eject()
                        }
                    })
                    .onTapGesture { changePressing(record.pressing.next) }
                    .contextMenu {
                        ForEach(Pressing.allCases, id: \.self) { edition in
                            if edition == .lagoon { Divider() }
                            Button { changePressing(edition) } label: {
                                Label(strings[edition.title], systemImage: edition == record.pressing ? "checkmark" : "circle.fill")
                                    .foregroundStyle(Color(rgb: edition.pigment))
                            }
                        }
                    }
                    .position(x: 135, y: 145)
                }
                .frame(width:305,height:286)
                .rotation3DEffect(.degrees(tilt),axis:(x:0,y:1,z:0),anchor:UnitPoint(x:135.0/305,y:145.0/286),perspective:0.36)
                .scaleEffect(liftY < 0 ? 1.045 : 1)
                .offset(y:empty && !reduced ? -165 : liftY)
                .opacity(empty ? 0 : visibility)
                .allowsHitTesting(!empty)
                .animation(.easeInOut(duration:reduced ? 0.12 : 0.42),value:empty)
                .onAppear { previousID = mountedID; previousSide = side }
                .task(id:deckKey) {
                    let old = previousID, n = previousSide
                    previousID = mountedID; previousSide = side
                    tilt = 0; visibility = 1; liftY = 0
                    guard let mountedID, let old, !reduced, old != mountedID || n != side else { return }
                    let flip = old == mountedID && n/2 == side/2
                    withAnimation(.easeIn(duration:0.32)) {
                        tilt = flip ? 90 : -12
                        liftY = flip ? -18 : -156
                        visibility = flip ? 1 : 0
                    }
                    try? await Task.sleep(for:.milliseconds(325))
                    guard !Task.isCancelled else { return }
                    tilt = flip ? -90 : 12
                    try? await Task.sleep(for:.milliseconds(20))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration:0.38)) { tilt = 0; liftY = 0; visibility = 1 }
                }
                .background {
                    if mountedID != nil {
                        Button("Eject", action:eject)
                            .keyboardShortcut("e",modifiers:.command)
                            .frame(width:1,height:1).opacity(0).allowsHitTesting(false)
                    }
                }
                if skin == .chrome {
                    LinearTonearm(swing: swing, lowering: lift, tracking: tracking)
                        .allowsHitTesting(false)
                } else {
                    Tonearm(skin: skin, swing: swing, lowering: lift, tracking: tracking)
                        .allowsHitTesting(false)
                }
                Circle().fill(.clear)
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
                    .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("plinth"))
                        .updating($drag) { value, offset, _ in offset = value.translation.width }
                        .onEnded { value in
                            if engaged, let placeNeedle, value.location.x < pickup(1,tracking:start).x + 7 {
                                let span = skin == .chrome ? 29.0 : 44.0
                                placeNeedle(min(1,max(0,frame.tracking - Double(value.translation.width)/(span*sizeRatio))))
                                return
                            }
                            let destination = frame.swing - value.translation.width / reach
                            let target = destination >= 0.5
                            guard abs(value.translation.width) >= 6, target != engaged else { return }
                            animation.cue(target)
                            setPower(target)
                        })
                    .position(pickup(swing, tracking: tracking))
            }
            .frame(width: 305, height: 286)
            .coordinateSpace(name: "plinth")
        }
        .accessibilityHidden(true)
    }
}

private struct Tonearm: View {
    let skin: StudioSkin
    let swing: Double
    let lowering: Double
    let tracking: Double

    var body: some View {
        Canvas { context, _ in
            let pivot = CGPoint(x: 263, y: 49)
            let rest = CGPoint(x: 272, y: 170)
            func circle(center: CGPoint, radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                       width: 2 * radius, height: 2 * radius))
            }

            let restSocket = circle(center: rest, radius: 8)
            context.fill(restSocket.offsetBy(dx: 1, dy: 2), with: .color(.black.opacity(0.62)))
            context.fill(restSocket, with: .linearGradient(Gradient(colors: [Color(rgb: 0x646969), Color(rgb: 0x222625), .black]),
                startPoint: CGPoint(x: rest.x - 4, y: rest.y - 8), endPoint: CGPoint(x: rest.x + 4, y: rest.y + 8)))
            context.stroke(restSocket, with: .color(.white.opacity(0.22)), lineWidth: 0.6)
            context.fill(circle(center: rest, radius: 4.1), with: .color(.black.opacity(0.79)))

            let base = circle(center: pivot, radius: 23)
            context.fill(base.offsetBy(dx: 2, dy: 5), with: .color(.black.opacity(0.69)))
            context.fill(base, with: .conicGradient(Gradient(colors: [
                Color(rgb: 0x1c201f), Color(rgb: 0x69716c), Color(rgb: 0x303837), Color(rgb: 0x525955), Color(rgb: 0x1c201f)
            ]), center: pivot, angle: .degrees(32)))
            context.stroke(base, with: .color(.white.opacity(0.33)), lineWidth: 0.7)
            context.fill(circle(center: pivot, radius: 16.2), with: .color(Color(rgb: 0x101312)))
            for radius in [14.7, 17.0, 18.2, 20.4, 21.1] {
                context.stroke(circle(center: pivot, radius: radius), with: .color(.white.opacity(0.16)), lineWidth: 0.42)
            }
            machinedScrew(in: context, at: CGPoint(x: pivot.x - 16.5, y: pivot.y + 9.0), radius: 2.2)
            machinedScrew(in: context, at: CGPoint(x: pivot.x + 17.0, y: pivot.y + 8.5), radius: 2.2, angle: .degrees(32))

            var arm = context
            arm.translateBy(x: pivot.x, y: pivot.y)
            arm.rotate(by: .degrees((20.8 + 16 * tracking) * swing))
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
            arm.stroke(tube, with: .color(.black.opacity(0.82)),
                       style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round))
            arm.stroke(tube, with: .linearGradient(
                Gradient(stops: [
                    .init(color: skin.armColors[0], location: 0),
                    .init(color: .white.opacity(0.93), location: 0.27),
                    .init(color: skin.armColors[1], location: 0.51),
                    .init(color: skin.armColors.last ?? .gray, location: 0.76),
                    .init(color: Color(rgb: 0x303736), location: 1)
                ]), startPoint: CGPoint(x: -4, y: 52), endPoint: CGPoint(x: 7, y: 58)
            ), style: StrokeStyle(lineWidth: 6.2, lineCap: .round, lineJoin: .round))
            arm.stroke(tube.offsetBy(dx: -1.8, dy: -0.25), with: .color(.white.opacity(0.56)),
                       style: StrokeStyle(lineWidth: 0.72, lineCap: .round))
            let weight = CGRect(x: -10, y: -30, width: 20, height: 28)
            let shell = Path(roundedRect: weight, cornerRadius: 5)
            arm.fill(shell.offsetBy(dx: 1, dy: 2), with: .color(.black.opacity(0.56)))
            arm.fill(shell, with: .linearGradient(Gradient(colors: [
                Color(rgb: 0x393d39), Color(rgb: 0x9ba09a), Color(rgb: 0x484c47), Color(rgb: 0x171a18)
            ]), startPoint: CGPoint(x: -10, y: -14), endPoint: CGPoint(x: 10, y: -14)))
            SurfaceMaterial.brushed.draw(in: arm, bounds: weight, clip: shell, opacity: 0.43, blend: .overlay)
            for y in [-25.0, -21, -17, -13, -9] {
                arm.fill(Path(CGRect(x: -8.5, y: y, width: 17, height: 0.55)), with: .color(.black.opacity(0.62)))
            }
            arm.stroke(shell, with: .color(.white.opacity(0.29)), lineWidth: 0.65)
            arm.fill(circle(center: .zero, radius: 7.0), with: .color(Color(rgb: 0x262c29)))
            arm.fill(circle(center: CGPoint(x: -0.3, y: -0.4), radius: 5.4), with: .linearGradient(
                Gradient(colors: [Color(rgb: 0xe1e5db), Color(rgb: 0x525953)]),
                startPoint: CGPoint(x: -4, y: -4), endPoint: CGPoint(x: 5, y: 6)))
            arm.stroke(circle(center: .zero, radius: 5), with: .color(.white.opacity(0.36)), lineWidth: 0.45)

            arm.translateBy(x: bend, y: 161 + lift)
            arm.rotate(by: .degrees(skin == .porcelain ? -5 : -16))
            let cartridge = CGRect(x: -10, y: 0, width: 20, height: 23)
            let pickup = Path(roundedRect: cartridge, cornerRadius: 3)
            arm.fill(pickup.offsetBy(dx: 1.3, dy: 4.4 - lowering * 3), with: .color(.black.opacity(0.65)))
            arm.fill(pickup, with: .linearGradient(Gradient(colors: [
                Color(rgb: 0x474d4d), Color(rgb: 0x161b1e), Color(rgb: 0x2d3635)
            ]), startPoint: CGPoint(x: -10, y: 0), endPoint: CGPoint(x: 8, y: 23)))
            SurfaceMaterial.powder.draw(in: arm, bounds: cartridge, clip: pickup, opacity: 0.29, blend: .overlay)
            arm.stroke(pickup, with: .color(.white.opacity(0.33)), lineWidth: 0.65)
            machinedScrew(in: arm, at: CGPoint(x: -3.5, y: 6), radius: 1.35)
            machinedScrew(in: arm, at: CGPoint(x: 3.5, y: 6), radius: 1.35, angle: .degrees(19))
            let stylusCase = Path(roundedRect: CGRect(x: -7.6, y: 15, width: 15.2, height: 7), cornerRadius: 1.6)
            arm.fill(stylusCase, with: .linearGradient(Gradient(colors: skin.labelColors),
                startPoint: CGPoint(x: -7.5, y: 15), endPoint: CGPoint(x: 6, y: 23)))
            arm.stroke(stylusCase, with: .color(.white.opacity(0.32)), lineWidth: 0.45)
            let needle = Path { path in
                path.move(to: CGPoint(x: -0.6, y: 20))
                path.addLine(to: CGPoint(x: 1.2, y: 22.7 + lowering * 2))
            }
            arm.stroke(needle, with: .color(Color(rgb: 0xe1dfc9)),
                       style: StrokeStyle(lineWidth: 0.85, lineCap: .round))
        }
    }
}


private struct LinearTonearm: View {
    let swing: Double
    let lowering: Double
    let tracking: Double

    var body: some View {
        Canvas { context, _ in
            let x = 282.0
            let y = 168.0 - (5 + 20 * tracking) * swing
            let reach = 18.0 + (19 + 29 * tracking) * swing
            let tip = CGPoint(x: x - reach, y: y + 2 * lowering)
            let rail = Path(roundedRect: CGRect(x: x - 7, y: 34, width: 14, height: 204), cornerRadius: 3)
            context.fill(rail, with: .color(Color(rgb: 0x24343e)))
            context.stroke(rail, with: .color(.white.opacity(0.62)), lineWidth: 0.7)

            let rails = CGRect(x: x - 5, y: 39, width: 10, height: 194)
            let inner = Path(roundedRect: rails, cornerRadius: 2)
            context.fill(inner, with: .linearGradient(Gradient(colors: [
                Color(rgb: 0x131a1f), Color(rgb: 0xb4c0c4), Color(rgb: 0x384550), Color(rgb: 0xe5eaee)
            ]), startPoint: CGPoint(x: rails.minX, y: 44), endPoint: CGPoint(x: rails.maxX, y: 44)))
            context.fill(Path(CGRect(x: x - 1.2, y: 39, width: 2.4, height: 194)),
                         with: .color(Color(rgb: 0x101517)))
            for pinY in [37.5, 234.0] {
                machinedScrew(in: context, at: CGPoint(x: x, y: pinY), radius: 1.9)
            }
            let carriageBounds = CGRect(x: x - 14, y: y - 8, width: 25, height: 17)
            let carriage = Path(roundedRect: carriageBounds, cornerRadius: 3)
            let silver = Gradient(colors: StudioSkin.chrome.armColors)
            let start = CGPoint(x: x - 14, y: y - 8)
            let end = CGPoint(x: x + 4, y: y + 8)
            context.fill(carriage.offsetBy(dx: 1.0, dy: 2.3), with: .color(.black.opacity(0.56)))
            context.fill(carriage, with: .linearGradient(silver, startPoint: start, endPoint: end))
            SurfaceMaterial.brushed.draw(in: context, bounds: carriageBounds, clip: carriage, opacity: 0.65, blend: .overlay)
            context.stroke(carriage, with: .linearGradient(Gradient(colors: [.white.opacity(0.70), .black.opacity(0.75)]),
                startPoint: start, endPoint: end), lineWidth: 0.9)
            machinedScrew(in: context, at: CGPoint(x: x + 5, y: y), radius: 1.6)

            var arm = Path()
            arm.move(to: CGPoint(x: x - 6, y: y))
            arm.addLine(to: CGPoint(x: tip.x + 4, y: tip.y))
            context.stroke(arm.offsetBy(dx: 1, dy: 2.6 - 1.9 * lowering),
                           with: .color(.black.opacity(0.34)), lineWidth: 7)
            context.stroke(arm, with: .linearGradient(silver, startPoint: start, endPoint: end),
                           style: StrokeStyle(lineWidth: 6, lineCap: .round))
            let pickup = Path(roundedRect: CGRect(x: tip.x - 6, y: tip.y - 4, width: 14, height: 8), cornerRadius: 1.5)
            context.fill(pickup, with: .linearGradient(Gradient(colors: [Color(rgb: 0x57727a), Color(rgb: 0x161d22)]),
                startPoint: CGPoint(x: tip.x - 5, y: tip.y - 4), endPoint: CGPoint(x: tip.x + 7, y: tip.y + 4)))
            context.stroke(pickup, with: .color(.white.opacity(0.43)), lineWidth: 0.65)
            context.fill(Path(roundedRect: CGRect(x: tip.x - 5.3, y: tip.y - 1.6, width: 5.2, height: 3.2), cornerRadius: 0.8),
                         with: .color(Color(rgb: 0x9fd1d4)))
            let needle = Path { path in
                path.move(to: CGPoint(x: tip.x - 3.1, y: tip.y + 2))
                path.addLine(to: CGPoint(x: tip.x - 4.4, y: tip.y + 4.1 + lowering * 1.0))
            }
            context.stroke(needle, with: .color(Color(rgb: 0xe1e2dd)), lineWidth: 0.6)
        }
    }
}
