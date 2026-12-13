import Foundation

struct TubePower: Equatable {
    let model: TubeModel
    let enabled: Bool
}

struct TubeThermals {
    static let cooldown = 2.3

    private(set) var power = TubePower(model: .singleEnded, enabled: false)
    private var changeTime: TimeInterval = 0
    private var initial = [0.0, 0.0, 0.0, 0.0]

    mutating func update(_ next: TubePower, at time: TimeInterval) {
        guard next != power else { return }
        initial = next.model == power.model
            ? initial.indices.map { temperature(of: $0, at: time) }
            : [0, 0, 0, 0]
        power = next
        changeTime = time
    }

    func isAnimating(at time: TimeInterval) -> Bool {
        power.enabled || (time - changeTime < Self.cooldown && initial.contains { $0 > 0 })
    }

    func glow(of index: Int, at time: TimeInterval, reducedMotion: Bool) -> Double {
        if reducedMotion { return power.enabled ? 1 : 0 }
        let heat = temperature(of: index, at: time)
        guard heat > 0 else { return 0 }
        let phase = time
        let offset = Double(index) * 1.78
        let flicker = 0.026 * sin(phase * 6.4 + offset)
            + 0.018 * sin(phase * 3.1 + offset * 1.6)
            + 0.010 * sin(phase * 8.7 + offset * 0.6)
        return min(1, heat * (0.94 + flicker))
    }

    private func temperature(of index: Int, at time: TimeInterval) -> Double {
        let elapsed = max(0, time - changeTime)
        let value = initial[index]
        if power.enabled {
            let delay = Double(index) * 0.16 * (1 - value)
            let warmup: Double
            switch power.model {
            case .singleEnded: warmup = 3.6
            case .pushPull: warmup = 3.15
            case .chime: warmup = 2.75
            case .headroom: warmup = 3.3
            case .velvet: warmup = 2.95
            }
            let step = smooth((elapsed - delay) / (warmup * (1 - value * 0.60)))
            return value + (1 - value) * step
        }
        let remaining = 1 - min(1, elapsed / Self.cooldown)
        return value * remaining * remaining
    }

    private func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
}
