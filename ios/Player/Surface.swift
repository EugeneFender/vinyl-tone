import Foundation

/// Stereo surface at 48 kHz. Runs on the render queue before the local effects.
struct Surface {
    private var seed: UInt32
    private var frame = 0
    private var groove: Float = 0
    private var rumble: Float = 0
    private var click: Float = 0
    private var pan: Float = 0
    private var warmth: Float = 0
    private var gain: Float = 0

    init(seed: UInt32 = .random(in: 1...UInt32.max)) { self.seed = seed }

    private mutating func random() -> Float {
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return Float(Int32(bitPattern: seed)) / 2147483648
    }

    mutating func render(_ stereo: inout [Float], noise: Float, amount: Float,
                         profile: Int32, tube: UInt32, drive: Float) {
        let age: Float = profile == 2 ? 1.5 : profile == 1 ? 1 : 0.65
        let density = age * (0.25 + amount)
        let target = min(1, max(0, noise)) * 0.024
        let hum: (hz: Float, fundamental: Float, harmonic: Float)
        switch tube {
        case 1: hum = (50, 1, 0.32)
        case 2: hum = (50, 0.15, 0.75)
        case 3: hum = (50, 0.55, 0.85)
        case 4: hum = (60, 0.18, 0.4)
        case 5: hum = (60, 0.9, 0.2)
        default: hum = (50, 0, 0)
        }
        let heat: Float = tube == 0 ? 0 : 0.0006 + 0.003 * drive
        for i in stride(from: 0, to: stereo.count, by: 2) {
            let white = random()
            let side = random() * 0.065
            groove += (white - groove) * (0.32 - 0.085 * age)
            rumble += (groove - rumble) * 0.008
            // Needle landing, then a small recurring defect once per revolution.
            if frame == 480 { click = 4 }
            else if frame % 86400 == 36000 { click = density * 0.55 }
            else if random() < -1 + density * 0.00065 {
                click = random() * 1.9
                pan = random() * 0.55
            }
            gain += (target - gain) * 0.005
            warmth += (heat - warmth) * (heat > warmth ? 0.00003 : 0.005)
            let phase = Float(frame % 48000) * (2 * Float.pi * hum.hz / 48000)
            let lamp = warmth * (hum.fundamental * sin(phase) + hum.harmonic * sin(2 * phase))
            let bed = gain * (0.58 * groove + density * rumble + click * white) + lamp
            let spread = gain * (side + pan * click * white)
            stereo[i] = bed + spread
            stereo[i+1] = bed - spread
            click *= frame >= 480 && frame < 960 ? 0.984 : 0.89
            frame += 1
        }
    }
}
