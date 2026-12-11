import SwiftUI

enum StudioSkin: String, CaseIterable, Identifiable {
    case studio, graphite, porcelain, chrome, walnut

    var id: String { rawValue }

    var title: TextKey {
        switch self {
        case .studio: .skinStudio
        case .graphite: .skinGraphite
        case .porcelain: .skinPorcelain
        case .chrome: .skinChrome
        case .walnut: .skinWalnut
        }
    }

    var material: TextKey {
        switch self {
        case .studio: .materialStudio
        case .graphite: .materialGraphite
        case .porcelain: .materialPorcelain
        case .chrome: .materialChrome
        case .walnut: .materialWalnut
        }
    }

    var palette: StudioPalette {
        switch self {
        case .studio: .studio
        case .graphite: .graphite
        case .porcelain: .porcelain
        case .chrome: .chrome
        case .walnut: .walnut
        }
    }

    var deskColors: [Color] {
        switch self {
        case .studio: [Color(rgb: 0x201c19), Color(rgb: 0x131519)]
        case .graphite: [Color(rgb: 0x343e46), Color(rgb: 0x1b2229), Color(rgb: 0x11171c)]
        case .porcelain: [Color(rgb: 0xfffdf6), Color(rgb: 0xe6dfd3), Color(rgb: 0xd1c4b4)]
        case .chrome: [Color(rgb: 0xf9fcfe), Color(rgb: 0xb0bdc5), Color(rgb: 0xecf3f6), Color(rgb: 0x8d9da7)]
        case .walnut: [Color(rgb: 0x925431), Color(rgb: 0x68371f), Color(rgb: 0x3b2116)]
        }
    }

    var labelColors: [Color] {
        switch self {
        case .studio: [Color(rgb: 0xf7b56b), Color(rgb: 0xd17b40), Color(rgb: 0xab4f29)]
        case .graphite: [Color(rgb: 0xb9f6e4), Color(rgb: 0x51ab9a), Color(rgb: 0x267161)]
        case .porcelain: [Color(rgb: 0xf5b5a3), Color(rgb: 0xe17e6b), Color(rgb: 0xad4b43)]
        case .chrome: [Color(rgb: 0xe9f2e8), Color(rgb: 0xa5bac5), Color(rgb: 0x738c9b)]
        case .walnut: [Color(rgb: 0xe6d99d), Color(rgb: 0xaea264), Color(rgb: 0x78683a)]
        }
    }

    var armColors: [Color] {
        switch self {
        case .studio, .graphite: [Color(rgb: 0xc1c6c9), Color(rgb: 0x686e74), Color(rgb: 0xa6aeb3)]
        case .porcelain: [Color(rgb: 0x60616a), Color(rgb: 0x26272d), Color(rgb: 0x33353b)]
        case .chrome: [Color(rgb: 0xfafeff), Color(rgb: 0x82929d), Color(rgb: 0xd8e3e9)]
        case .walnut: [Color(rgb: 0xe6c497), Color(rgb: 0x8e6a43), Color(rgb: 0xc89f69)]
        }
    }
}

struct StudioPalette {
    let scheme: ColorScheme
    let background: Color
    let glow: Color
    let panel: Color
    let inset: Color
    let border: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let button: Color
    let onButton: Color

    private init(_ scheme: ColorScheme, background: UInt32, glow: UInt32, panel: UInt32, inset: UInt32,
                 text: UInt32, secondary: UInt32, accent: UInt32, button: UInt32, onButton: UInt32) {
        self.scheme = scheme
        self.background = Color(rgb: background)
        self.glow = Color(rgb: glow)
        self.panel = Color(rgb: panel)
        self.inset = Color(rgb: inset)
        self.border = scheme == .dark ? .white.opacity(0.10) : .black.opacity(0.13)
        self.text = Color(rgb: text)
        self.secondary = Color(rgb: secondary)
        self.accent = Color(rgb: accent)
        self.button = Color(rgb: button)
        self.onButton = Color(rgb: onButton)
    }

    static let studio = StudioPalette(.dark, background: 0x0f1113, glow: 0x2b1f17, panel: 0x191b1e,
                                      inset: 0x131517, text: 0xf5f0e6, secondary: 0xa3a6ab,
                                      accent: 0xffb866, button: 0xffb866, onButton: 0x26170a)
    static let graphite = StudioPalette(.dark, background: 0x080d11, glow: 0x23303b, panel: 0x171f26,
                                        inset: 0x11181e, text: 0xedf3f6, secondary: 0xaab7c2,
                                        accent: 0x80dfcb, button: 0x83e7d3, onButton: 0x10251f)
    static let porcelain = StudioPalette(.light, background: 0xf0eadf, glow: 0xfffdf8, panel: 0xfffcf5,
                                         inset: 0xf2e9df, text: 0x2b2423, secondary: 0x615350,
                                         accent: 0x983d32, button: 0xa13f34, onButton: 0xfffaf5)
    static let chrome = StudioPalette(.light, background: 0xbfcbd2, glow: 0xf8fcfd, panel: 0xe9eff3,
                                      inset: 0xd7e1e7, text: 0x1b2a32, secondary: 0x465760,
                                      accent: 0x225969, button: 0x245669, onButton: 0xf7fcff)
    static let walnut = StudioPalette(.dark, background: 0x21140f, glow: 0x5c301c, panel: 0x33241b,
                                      inset: 0x271b15, text: 0xf7ecda, secondary: 0xc0afa0,
                                      accent: 0xe6c997, button: 0xe8cc98, onButton: 0x302011)
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
}

@MainActor
private final class SkinPickerPresentation: ObservableObject {
    @Published var isVisible = false
}

struct SkinPicker: View {
    @Binding var selected: StudioSkin
    let strings: AppStrings
    @StateObject private var presentation = SkinPickerPresentation()

    var body: some View {
        let palette = selected.palette
        Button { presentation.isVisible.toggle() } label: {
            Image(systemName: "paintpalette")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.accent)
                .frame(width: 34, height: 36)
                .background(palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.border))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(strings[.appearance])
        .accessibilityLabel(strings[.appearance])
        .accessibilityValue(strings[selected.title])
        .popover(isPresented: $presentation.isVisible, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text(strings[.appearance])
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 8)
                ForEach(StudioSkin.allCases) { skin in
                    option(skin)
                }
            }
            .padding(12)
            .frame(width: 275)
            .background(selected.palette.panel)
            .foregroundStyle(selected.palette.text)
        }
    }

    private func option(_ skin: StudioSkin) -> some View {
        let palette = selected.palette
        let active = skin == selected
        return Button {
            selected = skin
        } label: {
            HStack(spacing: 10) {
                SkinSwatch(skin: skin)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(strings[skin.title])
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.text)
                    Text(strings[skin.material])
                        .font(.system(size: 10))
                        .foregroundStyle(palette.secondary)
                }
                Spacer(minLength: 6)
                if active {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(active ? palette.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct SkinSwatch: View {
    let skin: StudioSkin

    var body: some View {
        ZStack(alignment: .center) {
            DeckSurface(skin: skin, miniature: true)
            Circle()
                .fill(.black.gradient)
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .frame(width: 22, height: 22)
                .offset(x: -3)
            Circle()
                .fill(skin.labelColors[1])
                .frame(width: 7, height: 7)
                .offset(x: -3)
            Capsule()
                .fill(skin.armColors[0])
                .frame(width: 1.5, height: 15)
                .rotationEffect(.degrees(10))
                .offset(x: 12, y: 0)
        }
        .frame(width: 47, height: 29)
    }
}
