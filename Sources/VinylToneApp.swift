import SwiftUI

@main
struct VinylToneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var player = Player()
    @StateObject private var media = NowPlaying()
    @AppStorage("studioSkin") private var skin = StudioSkin.studio
    @AppStorage("interfaceLanguage") private var language = AppLanguage.system

    var body: some Scene {
        let strings = AppStrings(language)
        Group {
            Window("Vinyl Tone", id: "main") {
                StudioView(player: player, media: media, language: $language, skin: $skin, strings: strings)
                    .environment(\.locale, strings.locale)
                    .preferredColorScheme(skin.palette.scheme)
                    .onChange(of: language) { _, choice in
                        DispatchQueue.main.async { refreshLocalizedCommands(using: AppStrings(choice)) }
                    }
            }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)

            Window(strings[.helpTitle], id: "help") {
                HelpView(strings: strings, palette: skin.palette, openAudioPrivacy: player.openAudioPrivacy)
                    .navigationTitle(strings[.helpTitle])
                    .environment(\.locale, strings.locale)
                    .preferredColorScheme(skin.palette.scheme)
            }
            .windowResizability(.contentSize)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(strings[.sound]) {
                Button(strings[player.enabled ? .disableProcessing : .enableProcessing]) { player.toggle() }
                    .keyboardShortcut("p", modifiers: [.command])
                    .id(language)
                Button(strings[.resetEQ]) { player.resetEqualizer() }
                    .id(language)
            }
            HelpCommands(language: language, strings: strings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

private struct StudioView: View {
    @ObservedObject var player: Player
    @ObservedObject var media: NowPlaying
    @Binding var language: AppLanguage
    @Binding var skin: StudioSkin
    let strings: AppStrings
    @Environment(\.openWindow) private var openWindow
    private var palette: StudioPalette { skin.palette }

    var body: some View {
        VStack(spacing: 20) {
            header
            mediaPanel
            HStack(alignment: .top, spacing: 16) {
                turntable
                    .frame(width: 342)
                VStack(spacing: 12) {
                    sourcePanel
                    effectPanel
                    eqPanel
                }
                .frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            footer
        }
        .task { await media.observe() }
        .padding(.horizontal, 30)
        .padding(.top, 34)
        .padding(.bottom, 18)
        .frame(width: 888)
        .background {
            ZStack(alignment: .topLeading) {
                palette.background
                RadialGradient(colors: [palette.glow, palette.background.opacity(0)],
                               center: .topLeading, startRadius: 8, endRadius: 510)
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(palette.text)
        .tint(palette.accent)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "record.circle")
                .font(.system(size: 23, weight: .light))
                .foregroundStyle(palette.accent)
                .frame(width: 38, height: 38)
                .background(palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.accent.opacity(0.20)))
                .accessibilityHidden(true)
            Text("Vinyl Tone")
                .font(.system(size: 32, weight: .regular, design: .serif))
                .tracking(-0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            SkinPicker(selected: $skin, strings: strings)
            languageMenu
            Button { openWindow(id: "help") } label: {
                headerIcon("questionmark.circle")
            }
            .buttonStyle(.plain)
            .help(strings[.helpTitle])
            .accessibilityLabel(strings[.help])
            Button { player.toggle() } label: {
                Label(player.enabled ? strings[.disable] : strings[.enable], systemImage: "power")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 130, height: 36)
                    .foregroundStyle(player.enabled ? palette.accent : palette.onButton)
                    .background(player.enabled ? palette.accent.opacity(0.10) : palette.button, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.accent.opacity(0.35)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("p", modifiers: .command)
            .help(player.enabled ? strings[.disableProcessing] : strings[.enableProcessing])
        }
    }

    private var languageMenu: some View {
        Menu {
            ForEach(AppLanguage.allCases) { choice in
                Button { language = choice } label: {
                    if language == choice {
                        Label(choice.title(in: strings), systemImage: "checkmark")
                    } else {
                        Text(choice.title(in: strings))
                    }
                }
            }
        } label: {
            headerIcon("globe")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(strings[.languageMenu])
        .accessibilityLabel(strings[.languageMenu])
        .accessibilityValue(language.title(in: strings))
    }

    private func headerIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(palette.accent)
            .frame(width: 34, height: 36)
            .background(palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.border))
            .contentShape(Rectangle())
    }

    private func sourceName(_ source: AudioSource) -> String {
        if source == .system { return strings[.systemAudio] }
        return source.name.isEmpty ? strings[.application] : source.name
    }

    private var turntable: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Circle().fill(player.state == .active ? palette.accent : palette.secondary.opacity(0.50))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(statusTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(player.state == .active ? palette.accent : palette.secondary)
                Spacer()
            }

            ZStack {
                Circle()
                    .fill(palette.accent.opacity(player.state == .active ? 0.16 : 0.09))
                    .frame(width: 223, height: 223)
                    .blur(radius: 34)
                TurntableView(engaged: player.enabled, skin: skin, record: RecordView(skin: skin))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)

            Rectangle().fill(palette.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(strings[.inputLevel])
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                    Spacer()
                    Text(strings.format(.decibel, player.level > 0.001 ? strings.number(Double(Int(20 * log10(player.level)))) : "—"))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(player.level > 0.001 ? palette.accent : palette.secondary)
                }
                Meter(level: player.level, palette: palette)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(18)
        .frame(height: 455)
        .background {
            RoundedRectangle(cornerRadius: 19)
                .fill(LinearGradient(colors: [palette.panel, palette.panel, palette.inset],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(palette.border))
    }

    private var sourcePanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            section(strings[.source], symbol: "waveform")
            Menu {
                ForEach(player.sources) { source in
                    Button { player.select(source) } label: {
                        if source.id == player.selection.id { Label(sourceName(source), systemImage: "checkmark") }
                        else { Text(sourceName(source)) }
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: player.selection == .system ? "speaker.wave.2" : "macwindow")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.accent)
                    Text(sourceName(player.selection))
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                }
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.border))
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel(strings[.audioSource])
            .accessibilityValue(sourceName(player.selection))
        }
        .padding(14)
        .modifier(Panel(palette: palette))
    }

    private var effectPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            section(strings[.vinyl], symbol: "record.circle")
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    ForEach(VinylProfile.allCases) { profile in
                        let selected = profile == player.profile
                        Button { player.settings.profile = profile.rawValue } label: {
                            Text(strings[profile.title])
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? palette.accent : palette.secondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 27)
                                .background(selected ? palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? palette.accent.opacity(0.19) : .clear))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.border))
                Text(strings[player.profile.detail])
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
            }
            HStack(spacing: 19) {
                adjustment(strings[.coloration], value: $player.settings.amount, range: 0...1, step: 0.01)
                adjustment(strings[.recordNoise], value: $player.settings.noise, range: 0...1, step: 0.01)
            }
        }
        .padding(14)
        .modifier(Panel(palette: palette))
    }

    private var eqPanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                section(strings[.equalizer], symbol: "slider.horizontal.3")
                Spacer()
                Button(strings[.reset]) { player.resetEqualizer() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.accent)
            }
            HStack(spacing: 16) {
                adjustment(strings[.lows], value: $player.settings.low, range: -12...12, step: 0.5, hz: strings.format(.hertz, strings.number(170)))
                adjustment(strings[.mids], value: $player.settings.mid, range: -12...12, step: 0.5, hz: strings.format(.kilohertz, strings.number(1.1, digits: 1)))
                adjustment(strings[.highs], value: $player.settings.high, range: -12...12, step: 0.5, hz: strings.format(.kilohertz, strings.number(4.2, digits: 1)))
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .modifier(Panel(palette: palette))
    }

    private func section(_ title: String, symbol: String) -> some View {
        Label {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.accent)
                .frame(width: 18)
        }
    }

    private func adjustment(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                            step: Double, hz: String? = nil) -> some View {
        let shown = hz == nil ? strings.percent(value.wrappedValue) :
            gainText(value.wrappedValue)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(palette.text)
                Spacer(minLength: 2)
                Text(shown)
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
            }
            .font(.system(size: 11, weight: .medium))
            .accessibilityHidden(true)
            Slider(value: value, in: range, step: step) { Text(title) }
                .labelsHidden()
                .controlSize(.small)
                .accessibilityValue(shown)
            if let hz {
                Text(hz)
                    .font(.system(size: 10))
                    .foregroundStyle(palette.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func gainText(_ value: Double) -> String {
        let display = strings.number(value, digits: 1)
        return strings.format(.decibel, (value > 0 ? "+" : "") + display)
    }

    private var statusTitle: String {
        switch player.state {
        case .off: strings[.processingOff]
        case .connecting: strings[.connecting]
        case .waiting: strings[.waitingForSource]
        case .active: strings[.processingOn]
        case .failed: strings[.connectionFailed]
        }
    }

    private var mediaPanel: some View {
        let session = media.session
        let title = session?.title ?? ""
        return HStack(spacing: 13) {
            Image(systemName: "music.note")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(palette.accent)
                .frame(width: 38, height: 38)
                .background(palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.isEmpty ? strings[.nowPlaying] : title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                let detail = mediaDetail
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 10)
            if let source = media.sourceName {
                Text(source)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 140)
            }
            HStack(spacing: 5) {
                transport(.previous, symbol: "backward.end.fill", label: strings[.previousTrack])
                transport(.toggle, symbol: session?.playing == true ? "pause.fill" : "play.fill",
                          label: session?.playing == true ? strings[.pause] : strings[.playPause])
                transport(.next, symbol: "forward.end.fill", label: strings[.nextTrack])
            }
            .disabled(media.sending)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .modifier(Panel(palette: palette))
    }

    private var mediaDetail: String {
        if media.commandFailed { return strings[.mediaCommandFailed] }
        switch media.status {
        case .connecting: return strings[.mediaConnecting]
        case .waiting: return strings[.mediaWaiting]
        case .unavailable: return strings[.mediaUnavailable]
        case .active(let session):
            let detail = [session.artist, session.album].compactMap { $0 }.filter { !$0.isEmpty }
                .joined(separator: " · ")
            if !detail.isEmpty { return detail }
            return session.playing == false ? strings[.mediaPaused] : strings[.mediaSession]
        }
    }

    private func transport(_ command: MediaCommand, symbol: String, label: String) -> some View {
        Button {
            Task { await media.control(command) }
        } label: {
            TransportIcon(symbol: symbol, primary: command == .toggle, palette: palette)
        }
        .buttonStyle(.plain)
        .disabled(media.session?.commandID(for: command) == nil)
        .help(label)
        .accessibilityLabel(label)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: footerIcon)
                .font(.system(size: 12))
                .foregroundStyle(palette.accent.opacity(0.80))
                .accessibilityHidden(true)
            Text(footerText)
                .font(.system(size: 11))
                .foregroundStyle(palette.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 10)
            Button(strings[.audioAccess]) { player.openAudioPrivacy() }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(palette.accent)
                .help(strings[.audioAccessHelp])
        }
        .frame(minHeight: 22)
    }

    private var footerIcon: String {
        if case .failed = player.state { return "exclamationmark.circle" }
        if case .off = player.state { return "lock.shield" }
        return "speaker.wave.2"
    }

    private var footerText: String {
        switch player.state {
        case .off: strings[.firstAccess]
        case .connecting: strings[.connectingOutput]
        case .waiting: strings[.openAndPlay]
        case .active:
            player.level > 0.001 ? strings[.playingThroughOutput] : strings[.playSelectedSource]
        case .failed(let error): error.message(in: strings)
        }
    }
}

private struct TransportIcon: View {
    let symbol: String
    let primary: Bool
    let palette: StudioPalette
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: 34, height: 31)
            .foregroundStyle(!enabled ? palette.secondary.opacity(0.45) : primary ? palette.onButton : palette.accent)
            .background(enabled && primary ? palette.button : palette.accent.opacity(enabled ? 0.08 : 0.035),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}

private struct Panel: ViewModifier {
    let palette: StudioPalette

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(palette.border))
    }
}

private struct Meter: View {
    let level: Double
    let palette: StudioPalette

    var body: some View {
        Canvas { context, size in
            let count = 33
            let width = (size.width - Double(count - 1) * 3) / Double(count)
            let db = 20 * log10(max(0.001, level))
            let active = max(0, Int(((db + 55) / 55 * Double(count)).rounded(.up)))
            for index in 0..<count {
                let bar = CGRect(x: Double(index) * (width + 3), y: 0, width: width, height: size.height)
                let color = index < active ? palette.accent.opacity(0.59 + Double(index) / Double(count) * 0.41) : palette.border
                context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(color))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct RecordView: View {
    let skin: StudioSkin

    var body: some View {
        Canvas { context, size in
            let d = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func ring(_ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                       width: radius * 2, height: radius * 2))
            }
            let edge = d / 2 - 1
            let radius = skin == .studio ? edge : edge - 4
            if skin != .studio {
                context.fill(ring(edge), with: .linearGradient(
                    Gradient(colors: skin.armColors), startPoint: .zero, endPoint: CGPoint(x: d, y: d)
                ))
            }
            context.fill(ring(radius), with: .radialGradient(Gradient(colors: [
                Color(red: 0.14, green: 0.135, blue: 0.13),
                Color(red: 0.042, green: 0.044, blue: 0.051),
                Color(red: 0.10, green: 0.10, blue: 0.11)
            ]), center: center, startRadius: 0, endRadius: radius))
            context.fill(ring(radius), with: .conicGradient(Gradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.12),
                .init(color: skin.palette.accent.opacity(0.19), location: 0.20),
                .init(color: .white.opacity(0.11), location: 0.24),
                .init(color: .clear, location: 0.35),
                .init(color: .clear, location: 0.57),
                .init(color: .white.opacity(0.12), location: 0.68),
                .init(color: skin.palette.accent.opacity(0.12), location: 0.73),
                .init(color: .clear, location: 0.84),
                .init(color: .clear, location: 1)
            ]), center: center, angle: .degrees(27)))
            for i in 0..<49 {
                let groove = radius - 4 - Double(i) * 1.79
                let opacity = i.isMultiple(of: 7) ? 0.19 : (i.isMultiple(of: 3) ? 0.095 : 0.047)
                context.stroke(ring(groove), with: .color(.white.opacity(opacity)), lineWidth: 0.48)
            }
            context.stroke(ring(radius), with: .color(.white.opacity(0.16)), lineWidth: 0.9)
            if skin == .graphite {
                for index in 0..<120 {
                    let angle = Double(index) * .pi / 60
                    let dotRadius = edge - 2
                    let point = CGPoint(x: center.x + cos(angle) * dotRadius,
                                        y: center.y + sin(angle) * dotRadius)
                    let dot = CGRect(x: point.x - 0.7, y: point.y - 0.7, width: 1.4, height: 1.4)
                    context.fill(Path(ellipseIn: dot), with: .color(Color(rgb: 0xedfef7).opacity(0.88)))
                }
            }
            let label = radius * 0.31
            context.fill(ring(label), with: .linearGradient(Gradient(colors: skin.labelColors), startPoint: CGPoint(x: center.x - label, y: center.y - label),
            endPoint: CGPoint(x: center.x + label, y: center.y + label)))
            context.stroke(ring(label - 4), with: .color(.black.opacity(0.26)), lineWidth: 0.6)
            let labelInk = Color(rgb: skin == .studio ? 0x451f0e : 0x20211e)
            context.draw(Text("VT").font(.system(size: 18, weight: .semibold, design: .serif))
                .tracking(0.6).foregroundStyle(labelInk), at: CGPoint(x: center.x, y: center.y - 15))
            context.fill(ring(5), with: .color(.black.opacity(0.30)))
            context.fill(ring(2.7), with: .color(Color(rgb: 0x0d1013)))
            for y in [13.0, 16.0, 19.0] {
                let width = y == 19 ? 10.0 : 23.0
                let mark = CGRect(x: center.x - width / 2, y: center.y + y, width: width, height: 0.55)
                context.fill(Path(mark), with: .color(labelInk.opacity(0.60)))
            }
        }
    }
}
