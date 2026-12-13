import AppKit
import SwiftUI

@main
struct VinylToneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var player = Player()
    @StateObject private var media = NowPlaying()
    @StateObject private var updates = AppUpdates()
    @Environment(\.openWindow) private var openWindow
    @AppStorage("studioSkin") private var skin = StudioSkin.studio
    @AppStorage("interfaceLanguage") private var language = AppLanguage.system

    var body: some Scene {
        let strings = AppStrings(language)
        Group {
            Window("Vinyl Tone", id: "main") {
                StudioView(player: player, media: media, language: $language, skin: $skin, strings: strings)
                    .modifier(UpdateNotices(updates: updates, strings: strings))
                    .environment(\.locale, strings.locale)
                    .preferredColorScheme(skin.palette.scheme)
                    .onChange(of: language) { _, choice in
                        DispatchQueue.main.async { refreshLocalizedCommands(using: AppStrings(choice)) }
                    }
            }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentMinSize)
            .defaultSize(width: 888, height: 690)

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
            CommandGroup(after: .appInfo) {
                Button(strings[updates.checkingManually ? .updateChecking : .checkForUpdates]) {
                    openWindow(id: "main")
                    updates.checkManually()
                }
                .disabled(updates.checkingManually)
                .id(language)
            }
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

private struct UpdateNotices: ViewModifier {
    @ObservedObject var updates: AppUpdates
    let strings: AppStrings
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        let presented = Binding(
            get: { updates.notice != nil },
            set: { if !$0 { updates.dismiss() } }
        )
        content
            .task { updates.checkAtLaunch() }
            .alert(updates.notice.map { strings[$0.title] } ?? "", isPresented: presented, presenting: updates.notice) { notice in
                if case .available(let release) = notice {
                    Button(strings[.updateDownload]) { openURL(release.downloadURL) }
                    Button(strings[.updateLater], role: .cancel) {}
                } else {
                    Button(strings[.updateOK], role: .cancel) {}
                }
            } message: { notice in
                Text(notice.message(in: strings))
            }
    }
}

private struct StudioView: View {
    @ObservedObject var player: Player
    @ObservedObject var media: NowPlaying
    @Binding var language: AppLanguage
    @Binding var skin: StudioSkin
    let strings: AppStrings
    @StateObject private var equalizer = EqualizerPresentation()
    @StateObject private var amplifier = AmplifierPresentation()
    @AppStorage("recordPressing") private var pressing = Pressing.black
    @StateObject private var room = RoomPresentation()
    @StateObject private var turntableAnimation = TurntableAnimation()
    @Environment(\.openWindow) private var openWindow
    private var palette: StudioPalette { skin.palette }
    private var tubePower: TubePower {
        TubePower(model: player.settings.tube.model, enabled: player.enabled && player.settings.tube.enabled)
    }

    var body: some View {
        GeometryReader { geometry in
            if room.presented {
                ListeningRoom(skin: skin, model: player.settings.tube.model, pressing: pressing,
                              artwork: media.artwork, spinning: player.enabled, glowing: tubePower.enabled, exit: { room.presented = false })
                    .ignoresSafeArea()
                    .onExitCommand { room.presented = false }
                    .accessibilityLabel(strings[.roomHelp])
            } else {
                workspace(geometry.size)
            }
        }
        .frame(minWidth: 800, minHeight: 635)
        .task(id: player.enabled) { await turntableAnimation.update(engaged: player.enabled) }
        .task { await media.observe() }
        .onChange(of: tubePower, initial: true) { _, power in amplifier.follow(power) }
        .background(palette.background.ignoresSafeArea())
    }

    private func workspace(_ size: CGSize) -> some View {
        let expanded = size.width >= 1120 && size.height >= 795
        return VStack(spacing: 12) {
            header(expanded: expanded)
                .fixedSize(horizontal: false, vertical: true)
            if expanded {
                GeometryReader { area in
                    expandedStudio(size: area.size)
                }
            } else {
                mediaPanel
                    .fixedSize(horizontal: false, vertical: true)
                GeometryReader { area in
                    compactStudio(height: area.size.height)
                }
            }
            footer.fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, expanded ? 32 : 26)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: expanded ? 1740 : 940)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $equalizer.presented) {
            EqualizerEditor(player: player, presentation: equalizer, skin: skin, strings: strings)
                .environment(\.locale, strings.locale)
        }
        .sheet(isPresented: $amplifier.presented) {
            AmplifierEditor(settings: $player.settings.tube, presentation: amplifier, skin: skin, strings: strings) {
                amplifier.presented = false
            }
            .environment(\.locale, strings.locale)
        }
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

    private func compactStudio(height: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 16) {
            compactTurntable.frame(width: 342)
            VStack(spacing: 10) {
                sourcePanel
                effectPanel
                eqPanel(plotHeight: min(108, max(62, height - 372)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(height: min(height, 480))
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func expandedStudio(size: CGSize) -> some View {
        let columnWidth = size.width - 18
        let deckWidth = columnWidth * 0.46
        let rackWidth = columnWidth - deckWidth
        let tightSpacing = size.height < 715

        return HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 9) {
                HStack(spacing: 12) {
                    processingStatus
                    powerButton
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.panel, in: RoundedRectangle(cornerRadius: 10))
                .fixedSize(horizontal: false, vertical: true)

                sourcePanel.fixedSize(horizontal: false, vertical: true)
                platter(expanded: true)
                    .padding(.horizontal, 6)
                    .layoutPriority(-1)
                effectPanel.fixedSize(horizontal: false, vertical: true)
                mediaPanel.fixedSize(horizontal: false, vertical: true)
                inputMeter
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .modifier(Panel(palette: palette))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxHeight: .infinity)
            .background {
                DeckSurface(skin: skin, showsHardware: false)
                    .equatable()
                    .shadow(color: .black.opacity(0.22), radius: 9, y: 5)
            }
            .frame(width: deckWidth)

            VStack(spacing: 12) {
                EqualizerEditor(player: player, presentation: equalizer, skin: skin, strings: strings,
                                embedded: true, tightSpacing: tightSpacing)
                    .modifier(Panel(palette: palette))
                AmplifierEditor(settings: $player.settings.tube, presentation: amplifier, skin: skin, strings: strings,
                                embeddedChassisLimit: (rackWidth - 30) / TubeChassis.aspectRatio,
                                tightSpacing: tightSpacing)
                    .modifier(Panel(palette: palette))
            }
            .frame(width: rackWidth, height: size.height, alignment: .top)
        }
        .frame(height: size.height, alignment: .top)
    }

    private func header(expanded: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "opticaldisc.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(palette.accent)
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)
            Text("Vinyl Tone")
                .font(.system(size: 29, weight: .medium, design: .serif))
                .tracking(-0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 4) {
                Button { room.presented = true } label: { headerIcon("cube") }
                    .buttonStyle(.plain)
                    .keyboardShortcut("3", modifiers: .command)
                    .help(strings[.roomTitle] + "  ⌘3")
                    .accessibilityLabel(strings[.roomTitle])
                SkinPicker(selected: $skin, strings: strings)
                Divider().frame(height: 20)
                languageMenu
                Button { openWindow(id: "help") } label: {
                    headerIcon("questionmark.circle")
                }
                .buttonStyle(.plain)
                .help(strings[.helpTitle])
                .accessibilityLabel(strings[.help])
                Button { (NSApp.keyWindow ?? NSApp.mainWindow)?.toggleFullScreen(nil) } label: {
                    headerIcon("arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.plain)
                .help(strings[.toggleFullScreen])
                .accessibilityLabel(strings[.toggleFullScreen])
            }
            .padding(.horizontal, 5)
            .background(palette.inset.opacity(0.75), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.border))
            if !expanded { powerButton }
        }
    }

    private var powerButton: some View {
        Button { player.toggle() } label: {
            DeckPowerLabel(skin: skin, enabled: player.enabled,
                           title: strings[player.enabled ? .disable : .enable])
        }
        .buttonStyle(DeckKeyStyle(skin: skin, active: player.enabled, prominent: !player.enabled))
        .keyboardShortcut("p", modifiers: .command)
        .help(player.enabled ? strings[.disableProcessing] : strings[.enableProcessing])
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
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
    }

    private func sourceName(_ source: AudioSource) -> String {
        if source == .system { return strings[.systemAudio] }
        return source.name.isEmpty ? strings[.application] : source.name
    }

    private var compactTurntable: some View {
        VStack(alignment: .leading, spacing: 11) {
            processingStatus
            platter(expanded: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            AmplifierStrip(settings: $player.settings.tube, presentation: amplifier, skin: skin, strings: strings) {
                amplifier.presented = true
            }

            Rectangle().fill(palette.border).frame(height: 1)
            inputMeter
        }
        .padding(18)
        .frame(maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 19)
                .fill(LinearGradient(colors: [palette.panel, palette.panel, palette.inset],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(palette.border))
    }

    private var processingStatus: some View {
        HStack(spacing: 6) {
            Circle().fill(player.state == .active ? palette.accent : palette.secondary.opacity(0.50))
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(statusTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(player.state == .active ? palette.accent : palette.secondary)
            Spacer()
        }
    }

    private func platter(expanded: Bool) -> some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 305, geometry.size.height / 286, expanded ? 1.8 : 1)
            ZStack {
                Circle()
                    .fill(palette.accent.opacity(player.state == .active ? 0.16 : 0.09))
                    .frame(width: 223, height: 223)
                    .blur(radius: 34)
                TurntableView(engaged: player.enabled, skin: skin, record: RecordView(skin: skin, artwork: media.artwork, pressing: pressing),
                              strings: strings, animation: turntableAnimation, showsDeck: expanded || skin != .studio,
                              changePressing: { pressing = $0 },
                              setPower: { if $0 != player.enabled { player.toggle() } })
            }
            .scaleEffect(scale)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    private var inputMeter: some View {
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
                                .frame(maxWidth: .infinity)
                                .frame(height: 27)
                        }
                        .buttonStyle(DeckKeyStyle(skin: skin, active: selected))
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
                DeckAdjustment(skin: skin, title: strings[.coloration],
                               renderedValue: strings.percent(player.settings.amount),
                               position: $player.settings.amount, accessibilityStep: 0.01)
                DeckAdjustment(skin: skin, title: strings[.recordNoise],
                               renderedValue: strings.percent(player.settings.noise),
                               position: $player.settings.noise, accessibilityStep: 0.01)
            }
        }
        .padding(14)
        .modifier(Panel(palette: palette))
    }

    private func eqPanel(plotHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                section(strings[.equalizer], symbol: "slider.horizontal.3")
                Spacer(minLength: 4)
                EqualizerPresetMenu(player: player, strings: strings)
                Button { equalizer.presented = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 24)
                }
                .buttonStyle(DeckKeyStyle(skin: skin))
                .help(strings[.eqEdit])
                .accessibilityLabel(strings[.eqEdit])
            }

            Button { equalizer.presented = true } label: {
                EqualizerPlot(bands: player.settings.bands, sampleRate: player.sampleRate, skin: skin, strings: strings)
                    .equatable()
                    .frame(height: plotHeight)
                    .padding(6)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.border))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(strings[.eqEdit])
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .center)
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
            mediaThumbnail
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

    private var mediaThumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return ZStack {
            shape.fill(palette.accent.opacity(0.09))
            if let artwork = media.artwork {
                Image(decorative: artwork, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(palette.accent)
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    private var mediaDetail: String {
        if media.commandFailed { return strings[.mediaCommandFailed] }
        switch media.status {
        case .connecting: return strings[.mediaConnecting]
        case .waiting: return strings[.mediaWaiting]
        case .unavailable: return strings[.mediaUnavailable]
        case .active(let session, _):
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
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: skin == .chrome ? 38 : 34, height: 29)
        }
        .buttonStyle(DeckKeyStyle(skin: skin, active: command == .toggle, prominent: command == .toggle))
        .disabled(media.session?.commandID(for: command) == nil)
        .opacity(media.session?.commandID(for: command) == nil ? 0.45 : 1)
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
        .padding(.horizontal, 4)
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

private struct Panel: ViewModifier {
    let palette: StudioPalette

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(palette.panel)
                    .shadow(color: .black.opacity(0.12), radius: 5, y: 3)
                    .overlay(LinearGradient(colors: [.white.opacity(0.035), .clear],
                                            startPoint: .top, endPoint: .bottom)
                        .clipShape(RoundedRectangle(cornerRadius: 15)))
            }
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(palette.border))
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
