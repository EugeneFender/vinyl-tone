import Foundation

enum EQShape: Int32, Codable, CaseIterable, Identifiable {
    case bell, lowShelf, highShelf

    var id: Int32 { rawValue }
    var title: TextKey {
        switch self {
        case .bell: .eqBell
        case .lowShelf: .eqLowShelf
        case .highShelf: .eqHighShelf
        }
    }
    var symbol: String {
        switch self {
        case .bell: "waveform.path"
        case .lowShelf: "chart.line.downtrend.xyaxis"
        case .highShelf: "chart.line.uptrend.xyaxis"
        }
    }
}

struct EQBand: Codable, Equatable {
    static let frequencyRange = 20.0...20_000.0
    static let gainRange = -12.0...12.0
    static let qRange = 0.25...8.0

    var frequency: Double
    var gain: Double
    var q: Double
    var shape: EQShape
    var enabled: Bool

    init(_ frequency: Double, _ gain: Double = 0, q: Double = 0.71,
         shape: EQShape = .bell, enabled: Bool = true) {
        self.frequency = frequency
        self.gain = gain
        self.q = q
        self.shape = shape
        self.enabled = enabled
    }

    var normalized: EQBand {
        EQBand(Self.clamp(frequency, to: Self.frequencyRange, fallback: 1000).rounded(),
               (Self.clamp(gain, to: Self.gainRange, fallback: 0) * 10).rounded() / 10,
               q: (Self.clamp(q, to: Self.qRange, fallback: 0.71) * 100).rounded() / 100,
               shape: shape, enabled: enabled)
    }

    var parameters: VinylEQBand {
        let band = normalized
        return VinylEQBand(kind: band.shape.rawValue, frequency: Float(band.frequency),
                           gain: Float(band.gain), q: Float(band.q), enabled: band.enabled)
    }

    static func clamp(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
    }

    static func position(_ frequency: Double) -> Double {
        logarithmicPosition(frequency, in: frequencyRange)
    }

    static func frequency(at position: Double) -> Double {
        logarithmicValue(at: position, in: frequencyRange)
    }

    static func logarithmicPosition(_ value: Double, in range: ClosedRange<Double>) -> Double {
        log(value / range.lowerBound) / log(range.upperBound / range.lowerBound)
    }

    static func logarithmicValue(at position: Double, in range: ClosedRange<Double>) -> Double {
        range.lowerBound * pow(range.upperBound / range.lowerBound, position)
    }
}

enum EQPreset: String, CaseIterable, Identifiable {
    case flat, bass, vocals, warm, air, rock

    var id: String { rawValue }
    var title: TextKey {
        switch self {
        case .flat: .eqFlat
        case .bass: .eqBass
        case .vocals: .eqVocals
        case .warm: .eqWarm
        case .air: .eqAir
        case .rock: .eqRock
        }
    }

    var bands: [EQBand] {
        switch self {
        case .flat:
            [EQBand(170, shape: .lowShelf), EQBand(350, q: 1.1), EQBand(1100, q: 0.8),
             EQBand(3200, q: 1.1), EQBand(4200, shape: .highShelf)]
        case .bass:
            [EQBand(95, 4, shape: .lowShelf), EQBand(260, -1.5, q: 1.15), EQBand(1100, q: 0.8),
             EQBand(3200, q: 1.1), EQBand(9000, 0.5, shape: .highShelf)]
        case .vocals:
            [EQBand(110, -1.5, shape: .lowShelf), EQBand(310, -2, q: 1.2), EQBand(1200, 1, q: 0.9),
             EQBand(2800, 3.5, q: 1.05), EQBand(9700, 1.5, shape: .highShelf)]
        case .warm:
            [EQBand(140, 2.5, shape: .lowShelf), EQBand(420, 1.3, q: 0.9), EQBand(1100, q: 0.8),
             EQBand(3500, -1.5, q: 1.05), EQBand(7200, -2.5, shape: .highShelf)]
        case .air:
            [EQBand(120, -0.5, shape: .lowShelf), EQBand(320, -1.2, q: 1.1), EQBand(1100, q: 0.8),
             EQBand(5500, 1.3, q: 1.05), EQBand(10500, 3.5, shape: .highShelf)]
        case .rock:
            [EQBand(100, 3.2, shape: .lowShelf), EQBand(280, -1, q: 1), EQBand(850, -2.2, q: 0.85),
             EQBand(3500, 1.8, q: 1.1), EQBand(7000, 2.8, shape: .highShelf)]
        }
    }
}

struct VinylSettings: Codable {
    var profile: Int32 = 0
    var amount: Double = 0.65
    var noise: Double = 0.28
    var bands = EQPreset.flat.bands
    private var storedTube: TubeSettings?

    var tube: TubeSettings {
        get { storedTube ?? TubeSettings() }
        set { storedTube = newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case profile, amount, noise, bands
        case storedTube = "tube"
    }

    static func load(from defaults: UserDefaults) -> VinylSettings {
        if let data = defaults.data(forKey: "vinylSettingsV2"),
           let settings = try? JSONDecoder().decode(VinylSettings.self, from: data) {
            var result = settings
            result.tube.drive = EQBand.clamp(settings.tube.drive, to: 0...1, fallback: 0.45)
            result.bands = settings.bands.count == Int(VINYL_EQ_BANDS) ? settings.bands.map(\.normalized) : EQPreset.flat.bands
            return result
        }
        var result = VinylSettings()
        if let prior = defaults.dictionary(forKey: "vinylSettings") as? [String: Double] {
            let profile = prior["profile"] ?? 0
            if (0...2).contains(profile) { result.profile = Int32(profile) }
            result.amount = EQBand.clamp(prior["amount"] ?? result.amount, to: 0...1, fallback: result.amount)
            result.noise = EQBand.clamp(prior["noise"] ?? result.noise, to: 0...1, fallback: result.noise)
            result.bands[0].gain = prior["low"] ?? 0
            result.bands[2].gain = prior["mid"] ?? 0
            result.bands[4].gain = prior["high"] ?? 0
            result.bands = result.bands.map(\.normalized)
        }
        return result
    }
}
