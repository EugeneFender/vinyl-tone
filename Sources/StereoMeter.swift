import SwiftUI

struct MeterReading: Equatable {
    var rms = -Double.infinity
    var peak = -Double.infinity
    var held = -Double.infinity
    var overloaded = false

    static func decibels(_ amplitude: Float) -> Double {
        guard amplitude >= 0.001 else { return -.infinity }
        return 20 * log10(Double(amplitude))
    }
}

private struct MeterChannelState {
    var reading = MeterReading()
    var lastSignal = -Double.infinity
    var holdUntil = -Double.infinity
    var clipUntil = -Double.infinity

    mutating func update(_ sample: VinylLevel, now: Double, elapsed: Double) {
        if sample.peak > 0 { lastSignal = now }
        // Also clear a stale RMS value if the device stops delivering buffers.
        reading.rms = now - lastSignal > 0.32 ? -.infinity : MeterReading.decibels(sample.rms)
        let peak = MeterReading.decibels(sample.peak)
        let falling = reading.peak - elapsed * 32
        reading.peak = max(peak, falling >= -60 ? falling : -.infinity)
        if peak.isFinite && peak >= reading.held {
            reading.held = peak
            holdUntil = now + 1.5
        } else if now >= holdUntil {
            reading.held = reading.peak
        }
        if sample.peak > 1 { clipUntil = now + 1.5 }
        reading.overloaded = now < clipUntil
    }
}

@MainActor
final class MeterDisplay: ObservableObject {
    // Keep meter refreshes local to this view, independent of the turntable and EQ.
    @Published private(set) var readings = Array(repeating: MeterReading(), count: 4)
    private var channels = Array(repeating: MeterChannelState(), count: 4)
    private(set) var motion = AmplifierMotion()
    private var lastUpdate = 0.0

    var hasInput: Bool { readings[0].peak.isFinite || readings[1].peak.isFinite }

    func reset() {
        guard lastUpdate != 0 else { return }
        lastUpdate = 0
        motion = AmplifierMotion()
        channels = Array(repeating: MeterChannelState(), count: 4)
        readings = channels.map(\.reading)
    }

    func update(_ meters: VinylMeters, now: Double = ProcessInfo.processInfo.systemUptime) {
        let samples = [meters.inputLeft, meters.inputRight, meters.outputLeft, meters.outputRight]
        for i in channels.indices {
            channels[i].update(samples[i], now: now, elapsed: now - lastUpdate)
        }
        motion.advance(left: meters.outputLeft, right: meters.outputRight, elapsed: now - lastUpdate)
        lastUpdate = now
        let next = channels.map(\.reading)
        if next != readings { readings = next }
    }
}

struct StereoMeter: View {
    @ObservedObject var display: MeterDisplay
    let palette: StudioPalette
    let strings: AppStrings
    @AppStorage("meterOutput") private var output = false

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Picker(strings[.meterTitle], selection: $output) {
                    Text(strings[.meterInput]).tag(false)
                    Text(strings[.meterOutput]).tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
                Spacer(minLength: 0)
                Text("dBFS")
                Text("RMS").frame(width: 39, alignment: .trailing)
                Text("Peak").frame(width: 39, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(palette.secondary)
            row("L", display.readings[output ? 2 : 0])
            row("R", display.readings[output ? 3 : 1])
            Canvas { context, size in
                let ticks = size.width > 280 ? [-60, -48, -36, -24, -18, -12, -6, -3, 0] : [-60, -48, -36, -24, -12, -6, 0]
                for db in ticks {
                    let x = max(8, min(size.width - 3, position(Double(db), size.width)))
                    let label = Text(String(db)).font(.system(size: 9).monospacedDigit()).foregroundStyle(palette.secondary)
                    context.draw(label, at: CGPoint(x: x, y: 5))
                }
            }
            .frame(height: 10)
            .padding(.leading, 14)
            .padding(.trailing, 86)
        }
        .help(strings[.meterHelp])
    }

    private func position(_ db: Double, _ width: CGFloat) -> CGFloat {
        width * max(0, min(1, (db + 60) / 60))
    }

    private func value(_ db: Double) -> String {
        guard db.isFinite else { return "−∞" }
        let rounded = (db * 10).rounded() / 10
        return (rounded > 0 ? "+" : "") + (rounded == 0 ? 0 : rounded).formatted(.number.locale(strings.locale).precision(.fractionLength(1)))
    }

    private func row(_ channel: String, _ level: MeterReading) -> some View {
        HStack(spacing: 4) {
            Text(channel).frame(width: 10)
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                context.fill(Path(roundedRect: bounds, cornerRadius: 2), with: .color(palette.border))
                for (db, opacity) in [(level.peak, 0.42), (level.rms, 1.0)] {
                    let width = position(db, size.width)
                    context.fill(Path(CGRect(x: 0, y: 0, width: width, height: size.height)),
                                 with: .color(palette.accent.opacity(opacity)))
                }
                for db in stride(from: -54, through: -6, by: 6) {
                    let x = position(Double(db), size.width)
                    context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(palette.panel))
                }
                if level.held.isFinite {
                    let x = max(0, position(level.held, size.width) - 2)
                    context.fill(Path(CGRect(x: x, y: 0, width: 2, height: size.height)),
                                 with: .color(level.overloaded ? .red : palette.text))
                }
            }
            .frame(height: 8)
            Text(value(level.rms)).frame(width: 39, alignment: .trailing)
            Text(value(level.peak))
                .frame(width: 39, alignment: .trailing)
                .foregroundStyle(level.overloaded ? Color.red : palette.text)
                .overlay(alignment: .leading) {
                    if level.overloaded { Circle().fill(.red).frame(width: 4, height: 4) }
                }
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(channel) RMS \(value(level.rms)) Peak \(value(level.peak)) dBFS \(level.overloaded ? "CLIP" : "")"))
    }
}
