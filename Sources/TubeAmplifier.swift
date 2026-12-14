import SwiftUI

enum TubeModel: UInt32, Codable, CaseIterable, Identifiable {
    case singleEnded = 1
    case pushPull = 2
    case chime = 3
    case headroom = 4
    case velvet = 5

    var id: UInt32 { rawValue }

    var name: String {
        switch self {
        case .singleEnded: "300B SET"
        case .pushPull: "KT88 Push-Pull"
        case .chime: "EL84 Chime"
        case .headroom: "6L6 Reserve"
        case .velvet: "6V6 Velvet"
        }
    }

    var detail: TextKey {
        switch self {
        case .singleEnded: .amp300BDetail
        case .pushPull: .ampKT88Detail
        case .chime: .ampEL84Detail
        case .headroom: .amp6L6Detail
        case .velvet: .amp6V6Detail
        }
    }
}

struct TubeSettings: Codable {
    var enabled = false
    var model = TubeModel.singleEnded
    var drive = 0.45

    var signalPath: UInt32 { enabled ? model.rawValue : 0 }
}

#if os(macOS)
@MainActor
final class AmplifierPresentation: ObservableObject {
    @Published var presented = false
    @Published private(set) var thermals = TubeThermals()
    @Published private(set) var animatingTubes = false
    private var cooldownTask: Task<Void, Never>?

    func follow(_ power: TubePower) {
        guard power != thermals.power else { return }
        cooldownTask?.cancel()
        let time = ProcessInfo.processInfo.systemUptime
        thermals.update(power, at: time)
        animatingTubes = thermals.isAnimating(at: time)
        if !power.enabled, animatingTubes {
            cooldownTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(TubeThermals.cooldown))
                guard !Task.isCancelled else { return }
                self?.animatingTubes = false
            }
        }
    }
}

struct AmplifierStrip: View {
    @Binding var settings: TubeSettings
    let presentation: AmplifierPresentation
    let skin: StudioSkin
    let strings: AppStrings
    let open: () -> Void

    private var palette: StudioPalette { skin.palette }

    var body: some View {
        HStack(spacing: 7) {
            Button(action: open) {
                HStack(spacing: 8) {
                    TubeLighting(presentation: presentation) {
                        TubeSymbol(intensity: $0[0], palette: palette)
                    }
                    .frame(width: 17, height: 23)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(strings[.ampTitle])
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                        Text(settings.model.name)
                            .font(.system(size: 10))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .help(strings[.ampOpen])
            BypassKey(settings: $settings, skin: skin, strings: strings)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(palette.inset, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.border))
    }
}

struct AmplifierEditor: View {
    @Binding var settings: TubeSettings
    let presentation: AmplifierPresentation
    let meter: MeterDisplay
    let skin: StudioSkin
    let strings: AppStrings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var embeddedChassisLimit: CGFloat? = nil
    var tightSpacing = false
    var done: (() -> Void)? = nil

    private var embedded: Bool { embeddedChassisLimit != nil }
    private var palette: StudioPalette { skin.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: tightSpacing ? 6 : (embedded ? 9 : 17)) {
            HStack(spacing: 10) {
                TubeLighting(presentation: presentation) {
                    TubeSymbol(intensity: $0[0], palette: palette)
                }
                .frame(width: 19, height: 27)
                Text(strings[.ampTitle])
                    .font(.system(size: embedded ? 17 : 22, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                BypassKey(settings: $settings, skin: skin, strings: strings)
            }

            TubeLighting(presentation: presentation) { glow in
                let moving = presentation.thermals.power.enabled && !reduceMotion
                let motion = moving ? meter.motion : AmplifierMotion()
                return TubeChassis(model: settings.model, glow: glow.enumerated().map {
                    $0.element * (moving ? 0.68 + 0.56 * motion.pulse($0.offset) : 1)
                }, pointer: motion.position)
            }
            .frame(minHeight: embedded ? 62 : 170, maxHeight: embeddedChassisLimit ?? 170)

            Label(strings[.ampSignalChain], systemImage: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 11))
                .foregroundStyle(palette.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: 8))

            HStack(alignment: .top, spacing: 4) {
                ForEach(TubeModel.allCases) { model in
                    Button {
                        settings.model = model
                    } label: {
                        Text(model.name)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 2)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(DeckKeyStyle(skin: skin, active: settings.model == model))
                    .accessibilityAddTraits(settings.model == model ? .isSelected : [])
                }
            }

            Text(strings[settings.model.detail])
                .font(.system(size: 12))
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)

            DeckAdjustment(skin: skin, title: strings[.ampDrive], renderedValue: strings.percent(settings.drive),
                           position: $settings.drive, accessibilityStep: 0.01, compact: true)

            if let done {
                HStack {
                    Spacer()
                    Button(strings[.eqDone], action: done)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(.horizontal, embedded ? 15 : 23)
        .padding(.vertical, tightSpacing ? 11 : (embedded ? 15 : 23))
        .frame(width: embedded ? nil : 492)
        .frame(maxWidth: embedded ? .infinity : nil, alignment: .leading)
        .background(embedded ? Color.clear : palette.background)
        .foregroundStyle(palette.text)
        .tint(palette.accent)
    }
}

private struct BypassKey: View {
    @Binding var settings: TubeSettings
    let skin: StudioSkin
    let strings: AppStrings

    var body: some View {
        Button {
            settings.enabled.toggle()
        } label: {
            Label(strings[settings.enabled ? .ampInChain : .ampBypassed],
                  systemImage: settings.enabled ? "powerplug.fill" : "powerplug")
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 7)
                .frame(minHeight: 23)
        }
        .buttonStyle(DeckKeyStyle(skin: skin, active: settings.enabled))
        .help(strings[settings.enabled ? .ampBypassAction : .ampInsertAction])
        .accessibilityLabel(strings[settings.enabled ? .ampBypassAction : .ampInsertAction])
        .accessibilityValue(strings[settings.enabled ? .ampInChain : .ampBypassed])
    }
}

private struct TubeSymbol: View {
    let intensity: Double
    let palette: StudioPalette

    var body: some View {
        Canvas { context, size in
            let x = size.width / 2
            let glass = CGRect(x: size.width * 0.15, y: 1, width: size.width * 0.70, height: size.height * 0.79)
            let outline = Path(roundedRect: glass, cornerRadius: size.width * 0.29)
            let warmth = Color(rgb: 0xffa762)
            if intensity > 0 {
                context.fill(outline, with: .radialGradient(Gradient(colors: [warmth.opacity(0.70 * intensity), warmth.opacity(0.04 * intensity)]),
                                                           center: CGPoint(x: x, y: glass.midY + 2),
                                                           startRadius: 1, endRadius: size.width * 0.55))
            }
            context.stroke(outline, with: .color(intensity > 0 ? warmth.opacity(0.35 + 0.65 * intensity) : palette.secondary), lineWidth: 0.9)
            var filament = Path()
            filament.move(to: CGPoint(x: x - 2.3, y: glass.maxY - 2))
            filament.addLine(to: CGPoint(x: x - 2.3, y: glass.midY))
            filament.addLine(to: CGPoint(x: x + 2.3, y: glass.midY))
            filament.addLine(to: CGPoint(x: x + 2.3, y: glass.maxY - 2))
            context.stroke(filament, with: .color(intensity > 0 ? warmth.opacity(0.35 + 0.65 * intensity) : palette.secondary.opacity(0.70)), lineWidth: 1)
            context.fill(Path(roundedRect: CGRect(x: glass.minX - 1, y: glass.maxY - 1,
                                                  width: glass.width + 2, height: 3), cornerRadius: 0.8),
                         with: .color(intensity > 0 ? warmth.opacity(0.35 + 0.65 * intensity) : palette.secondary))
        }
    }
}

#endif
