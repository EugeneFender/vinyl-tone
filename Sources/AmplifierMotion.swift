import SwiftUI

// A damped movement shared by the physical pointer and the flat chassis.
struct AmplifierMotion {
    private(set) var position = 0.0
    private var velocity = 0.0
    private var energy = [0.0, 0.0]
    private var average = [0.0, 0.0]

    mutating func advance(left: VinylLevel, right: VinylLevel, elapsed: Double) {
        let dt = min(0.1, max(0, elapsed))
        let rms = hypot(Double(left.rms), Double(right.rms)) / sqrt(2)
        // A compressed scale leaves room for short transients above nominal level.
        let target = min(1, sqrt(rms / 0.75))
        let steps = max(1, Int(ceil(dt * 120)))
        let step = dt / Double(steps)
        for _ in 0..<steps {
            let spring = target > position ? 340.0 : 150.0
            velocity += ((target - position) * spring - 25 * velocity) * step
            position = min(1, max(0, position + velocity * step))
        }
        for i in 0..<2 {
            let peak = min(1, Double(i == 0 ? left.peak : right.peak))
            average[i] += (peak - average[i]) * (1 - exp(-dt / 0.55))
            let hit = min(1, peak * 0.48 + max(0, peak - average[i]) * 1.6)
            let tau = hit > energy[i] ? 0.045 : 0.24
            energy[i] += (hit - energy[i]) * (1 - exp(-dt / tau))
        }
    }

    func pulse(_ index: Int) -> Double { energy[index % 2] }
    static func angle(_ position: Double) -> Double { (position - 0.5) * 1.86 }
}

@MainActor
enum AnalogScale {
    // Draw a clean backplate without the photographed needle.
    static let face: CGImage? = {
        let view = Canvas { c, _ in
            c.fill(Path(CGRect(x: 0, y: 0, width: 160, height: 68)),
                   with: .radialGradient(Gradient(colors: [Color(rgb: 0xffe6ac), Color(rgb: 0xf3b965), Color(rgb: 0x663212)]),
                                         center: CGPoint(x: 80, y: 57), startRadius: 2, endRadius: 94))
            c.translateBy(x: 80, y: 67)
            for i in 0...40 {
                var mark = c
                mark.rotate(by: .radians(AmplifierMotion.angle(Double(i) / 40)))
                let major = i.isMultiple(of: 5)
                let ink = Color(rgb: i >= 35 ? 0xb12b14 : 0x352119)
                mark.fill(Path(CGRect(x: -0.55, y: -52, width: major ? 1.25 : 0.6, height: major ? 9 : 5)), with: .color(ink))
                mark.fill(Path(CGRect(x: -1.1, y: -44, width: 2.3, height: 1)), with: .color(ink))
            }
            c.draw(Text("LEVEL").font(.system(size: 6, weight: .bold)).tracking(1).foregroundStyle(Color(rgb: 0x683615)),
                   at: CGPoint(x: 0, y: -22))
            for y in 0..<12 {
                c.fill(Path(CGRect(x: -80, y: CGFloat(y)-67, width: 160, height: 1)),
                       with: .color(.black.opacity(0.64 * exp(-Double(y)/4))))
            }
        }.frame(width: 160, height: 68)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 5
        return renderer.cgImage
    }()
}
