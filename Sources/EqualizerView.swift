import SwiftUI

#if os(macOS)

@MainActor
final class EqualizerPresentation: ObservableObject {
    @Published var presented = false
    @Published var selectedBand = 2
}

struct EqualizerPresetMenu: View {
    @ObservedObject var player: Player
    let strings: AppStrings

    var body: some View {
        Menu {
            ForEach(EQPreset.allCases) { preset in
                Button {
                    player.useEqualizerPreset(preset)
                } label: {
                    if player.eqPreset == preset {
                        Label(strings[preset.title], systemImage: "checkmark")
                    } else {
                        Text(strings[preset.title])
                    }
                }
            }
        } label: {
            Label(strings[player.eqPreset?.title ?? .eqCustom], systemImage: "slider.vertical.3")
        }
        .controlSize(.small)
        .accessibilityLabel(strings[.eqPreset])
        .accessibilityValue(strings[player.eqPreset?.title ?? .eqCustom])
        .fixedSize()
    }
}

struct EqualizerEditor: View {
    @ObservedObject var player: Player
    @ObservedObject var presentation: EqualizerPresentation
    let skin: StudioSkin
    let strings: AppStrings
    var embedded = false
    var tightSpacing = false

    private var palette: StudioPalette { skin.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: tightSpacing ? 7 : (embedded ? 10 : 16)) {
            HStack(spacing: 10) {
                Text("EQ")
                    .accessibilityLabel(strings[.eqParametric])
                    .font(.system(size: embedded ? 17 : 23, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                EqualizerPresetMenu(player: player, strings: strings)
                PowerSwitch(skin: skin, strings: strings, subject: .equalizer, enabled: player.equalizerOn) {
                    player.equalizerOn = $0
                }
                Button(strings[.reset]) { player.resetEqualizer() }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
                    .help(strings[.resetEQ])
            }

            EqualizerPlot(bands: player.settings.bands, sampleRate: player.sampleRate, skin: skin, strings: strings,
                          selectedBand: presentation.selectedBand)
                .equatable()
                .opacity(player.equalizerOn ? 1 : 0.4)
                .frame(minHeight: embedded ? 62 : 218, maxHeight: embedded ? .infinity : 218)
                .padding(10)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.border))

            HStack(spacing: 6) {
                ForEach(player.settings.bands.indices, id: \.self) { index in
                    let band = player.settings.bands[index]
                    Button {
                        presentation.selectedBand = index
                    } label: {
                        VStack(spacing: 3) {
                            Text(strings.format(.eqBand, Int32(index + 1)))
                                .font(.system(size: 10, weight: .semibold))
                            Text(frequency(band.frequency))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, minHeight: 39)
                    }
                    .buttonStyle(DeckKeyStyle(skin: skin, active: index == presentation.selectedBand))
                    .opacity(band.enabled ? 1 : 0.58)
                    .accessibilityAddTraits(index == presentation.selectedBand ? .isSelected : [])
                }
            }

            bandSettings(presentation.selectedBand)
            HStack {
                Text(strings[.eqWidthHint])
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !embedded {
                    Spacer()
                    Button(strings[.eqDone]) { presentation.presented = false }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(.horizontal, embedded ? 15 : 24)
        .padding(.vertical, tightSpacing ? 11 : (embedded ? 15 : 24))
        .frame(width: embedded ? nil : 660)
        .frame(maxWidth: embedded ? .infinity : nil, alignment: .leading)
        .background(embedded ? Color.clear : palette.background)
        .foregroundStyle(palette.text)
        .tint(palette.accent)
    }

    private func bandSettings(_ index: Int) -> some View {
        let band = $player.settings.bands[index]
        let current = band.wrappedValue
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(strings[.eqShape], selection: band.shape) {
                    ForEach(EQShape.allCases) { shape in
                        Label(strings[shape.title], systemImage: shape.symbol).tag(shape)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                Spacer(minLength: 14)
                Toggle(strings[.eqBandEnabled], isOn: band.enabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            HStack(alignment: .top, spacing: 16) {
                parameter(strings[.eqFrequency], display: frequency(current.frequency), keyPath: \.frequency,
                          binding: band, range: EQBand.frequencyRange, digits: 0, logarithmic: true)
                parameter(strings[.eqGain], display: gain(current.gain), keyPath: \.gain,
                          binding: band, range: EQBand.gainRange, digits: 1, logarithmic: false)
                parameter(strings[.eqQ], display: strings.number(current.q, digits: 2), keyPath: \.q,
                          binding: band, range: EQBand.qRange, digits: 2, logarithmic: true)
            }
        }
    }

    private func parameter(_ title: String, display: String,
                           keyPath: WritableKeyPath<EQBand, Double>, binding: Binding<EQBand>,
                           range: ClosedRange<Double>, digits: Int, logarithmic: Bool) -> some View {
        let value = Binding<Double>(
            get: { binding.wrappedValue[keyPath: keyPath] },
            set: { proposed in
                var next = binding.wrappedValue
                next[keyPath: keyPath] = proposed
                binding.wrappedValue = next.normalized
            })
        let position = Binding<Double>(
            get: {
                logarithmic ? EQBand.logarithmicPosition(value.wrappedValue, in: range)
                    : (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound)
            },
            set: { slider in
                value.wrappedValue = logarithmic ? EQBand.logarithmicValue(at: slider, in: range)
                    : range.lowerBound + slider * (range.upperBound - range.lowerBound)
            })
        return VStack(alignment: .trailing, spacing: 5) {
            DeckAdjustment(skin: skin, title: title, renderedValue: display,
                           position: position, accessibilityStep: 0.025, compact: true)
            TextField(title, value: value, format: .number.locale(strings.locale).precision(.fractionLength(0...digits)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 72)
                .accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity)
    }

    private func frequency(_ value: Double) -> String {
        if value < 1000 { return strings.format(.hertz, strings.number(value)) }
        return strings.format(.kilohertz, strings.number(value / 1000, digits: 2))
    }

    private func gain(_ value: Double) -> String {
        strings.format(.decibel, (value > 0 ? "+" : "") + strings.number(value, digits: 1))
    }
}

#endif

struct EqualizerPlot: View, Equatable {
    let bands: [EQBand]
    let sampleRate: Double
    let skin: StudioSkin
    let strings: AppStrings
    var selectedBand: Int? = nil

    private static let frequencies = (0...150).map { EQBand.frequency(at: Double($0) / 150) }
    private static let gridFrequencies = [20.0, 100, 1000, 10_000, 20_000]

    static func == (left: Self, right: Self) -> Bool {
        left.bands == right.bands && left.sampleRate == right.sampleRate && left.skin == right.skin
            && left.strings.locale == right.strings.locale && left.selectedBand == right.selectedBand
    }

    var body: some View {
        let palette = skin.palette
        let response = decibels()
        let peak = response.map { abs(Double($0)) }.max() ?? 0
        let axis = max(12, ceil(peak / 6) * 6)
        Canvas { context, size in
            let rect = CGRect(x: selectedBand == nil ? 24 : 33, y: 7, width: size.width - (selectedBand == nil ? 32 : 48),
                              height: size.height - 25)
            func point(frequency: Double, gain: Double) -> CGPoint {
                CGPoint(x: rect.minX + rect.width * EQBand.position(frequency),
                        y: rect.midY - rect.height * gain / (axis * 2))
            }
            for frequency in Self.gridFrequencies {
                let x = point(frequency: frequency, gain: 0).x
                var line = Path()
                line.move(to: CGPoint(x: x, y: rect.minY))
                line.addLine(to: CGPoint(x: x, y: rect.maxY))
                context.stroke(line, with: .color(palette.border), lineWidth: 0.7)
                let display = frequency < 1000 ? strings.number(frequency) : strings.number(frequency / 1000) + "k"
                context.draw(Text(display).font(.system(size: 9, design: .monospaced)).foregroundStyle(palette.secondary),
                             at: CGPoint(x: x, y: rect.maxY + 10),
                             anchor: frequency == 20_000 ? .trailing : frequency == 20 ? .leading : .center)
            }
            let markers = selectedBand == nil ? [-axis, 0, axis] : [-axis, -axis / 2, 0, axis / 2, axis]
            for gain in markers {
                let y = point(frequency: 20, gain: gain).y
                var line = Path()
                line.move(to: CGPoint(x: rect.minX, y: y))
                line.addLine(to: CGPoint(x: rect.maxX, y: y))
                context.stroke(line, with: .color(gain == 0 ? palette.secondary.opacity(0.44) : palette.border),
                               style: StrokeStyle(lineWidth: 0.7, dash: gain == 0 ? [] : [3, 3]))
                let display = (gain > 0 ? "+" : "") + strings.number(gain)
                context.draw(Text(display).font(.system(size: 9, design: .monospaced)).foregroundStyle(palette.secondary),
                             at: CGPoint(x: rect.minX - 4, y: y), anchor: .trailing)
            }
            var curve = Path()
            for (index, gain) in response.enumerated() {
                let next = point(frequency: Self.frequencies[index], gain: Double(gain))
                if index == 0 { curve.move(to: next) } else { curve.addLine(to: next) }
            }
            var area = curve
            area.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            area.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            area.closeSubpath()
            context.fill(area, with: .color(palette.accent.opacity(0.16)))
            context.stroke(curve, with: .color(palette.accent), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            if let selectedBand {
                for (index, band) in bands.enumerated() where band.enabled {
                    let position = point(frequency: band.frequency, gain: band.gain)
                    let marker = Path(ellipseIn: CGRect(x: position.x - 4.5, y: position.y - 4.5, width: 9, height: 9))
                    context.fill(marker, with: .color(index == selectedBand ? palette.accent : palette.panel))
                    context.stroke(marker, with: .color(palette.accent), lineWidth: 1.2)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func decibels() -> [Float] {
        let filters = bands.map(\.parameters)
        var result = [Float](repeating: 0, count: Self.frequencies.count)
        filters.withUnsafeBufferPointer { coefficients in
            Self.frequencies.withUnsafeBufferPointer { frequencies in
                result.withUnsafeMutableBufferPointer { output in
                    vinyl_eq_response(coefficients.baseAddress, coefficients.count, sampleRate,
                                      frequencies.baseAddress, output.baseAddress, output.count)
                }
            }
        }
        return result
    }
}
