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
                    .onAppear {delegate.player=player}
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
            CommandGroup(replacing: .newItem) {
                Button(strings[.filesChoice]) { player.choose(.tracks,strings:strings) }.keyboardShortcut("o")
                Button(strings[.folderChoice]) { player.choose(.folder,strings:strings) }.keyboardShortcut("o",modifiers:[.command,.shift])
                Button(strings[.playlistChoice]) { player.choose(.playlist,strings:strings) }
            }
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
    weak var player:Player?
    func applicationWillTerminate(_ notification:Notification) {player?.flushListening()}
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
    private var rotating: Bool { player.local ? player.playing : player.enabled }
    private var tubePower: TubePower {
        TubePower(model: player.settings.tube.model, enabled: player.enabled && player.settings.tube.enabled)
    }

    var body: some View {
        GeometryReader { geometry in
            if room.presented {
                ListeningRoom(skin: skin, model: player.settings.tube.model, pressing: pressing,
                              artwork: artwork, spinning: rotating, glowing: tubePower.enabled, sizeRatio: player.emptyDeck ? 0 : sizeRatio, turns: player.disc.turns,
                              playback: stylusPosition, meter: player.meter, thermals: amplifier.thermals, exit: { room.presented = false })
                    .ignoresSafeArea()
                    .onExitCommand { room.presented = false }
                    .accessibilityLabel(strings[.roomHelp])
            } else {
                workspace(geometry.size)
            }
        }
        .frame(minWidth: 800, minHeight: 635)
        .onChange(of: player.disc.speed, initial: true) { _, _ in
            turntableAnimation.setSpeed(player.disc.turns)
        }
        .task(id: rotating) { await turntableAnimation.update(engaged: rotating) }
        .task { await media.observe() }
        .sheet(isPresented:$showShelf) {
            ShelfView(p:player,shelf:player.shelf,pressing:$pressing,t:copy).frame(width:660,height:560)
        }
        .sheet(isPresented:$showDisc) {
            DiscOptions(p:player,t:copy,pressing:pressing,skin:skin,artwork:artwork)
        }
        .sheet(isPresented:$showQueue) { queueView }
        .alert("Vinyl Tone",isPresented:Binding(get:{player.notice != nil},set:{ if !$0 {player.notice = nil} })) {
            Button("OK") { player.notice = nil }
        } message: { Text(player.notice ?? "") }
        .onChange(of: tubePower, initial: true) { _, power in amplifier.follow(power) }
        .background(palette.background.ignoresSafeArea())
    }

    @State private var listeningOverride: Bool?
    private var listenTitle:String { copy("Listen","Плеер","Escuchar","播放") }
    private var mixTitle:String { copy("Studio","Студия","Estudio","工作室") }

    private func modeSwitch(_ listening:Bool) -> some View {
        HStack(spacing:16) {
            ForEach([true,false],id:\.self) { mode in
                Button {
                    listeningOverride=mode
                } label: {
                    Text(mode ? listenTitle : mixTitle)
                        .font(.system(size:13,weight:.medium))
                        .foregroundStyle(mode==listening ? palette.text : palette.secondary)
                        .padding(.vertical,9)
                        .overlay(alignment:.bottom) {
                            if mode==listening { Capsule().fill(palette.accent).frame(height:2) }
                        }
                }.buttonStyle(.plain).accessibilityAddTraits(mode==listening ? .isSelected : [])
            }
        }.fixedSize()
    }

    private var listeningTitle:String {
        if player.local { return player.song }
        if let title=media.session?.title,!title.isEmpty {return title}
        return sourceName(player.selection)
    }
    private var listeningDetail:String {
        if let record=player.edition {
            return [record.artist,record.album].filter{!$0.isEmpty}.joined(separator:"  ·  ")
        }
        return mediaDetail
    }

    private func listenButton(_ command:MediaCommand,_ symbol:String,_ title:String) -> some View {
        let primary=command == .toggle
        let unavailable=player.local
            ? (command == .previous && player.index==0 || command == .next && player.index+1>=player.tracks.count)
            : media.session?.commandID(for:command)==nil || media.sending
        return Button {
            if player.local {player.command(command)}
            else {Task { await media.control(command) }}
        } label:{
            Image(systemName:symbol).font(.system(size:primary ? 20:16,weight:.semibold))
                .foregroundStyle(primary ? palette.background:palette.text)
                .frame(width:primary ? 52:36,height:primary ? 52:36)
                .background(primary ? palette.accent:.clear,in:Circle()).contentShape(Circle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
            .disabled(unavailable).opacity(unavailable ? 0.42:1)
    }

    private var listeningInfo:some View {
        let playing=player.local ? player.playing : media.session?.playing == true
        return VStack(alignment:.leading,spacing:18) {
            if let image=artwork {
                Image(decorative:image,scale:1).resizable().scaledToFill().frame(width:86,height:86)
                    .clipShape(RoundedRectangle(cornerRadius:5)).shadow(color:.black.opacity(0.28),radius:10,y:5)
            }
            VStack(alignment:.leading,spacing:8) {
                if let record=player.edition {
                    Text("\(record.layout.discs) × \(record.layout.kind.rawValue)   /   \(record.layout.inches)″   /   "+Cut.letter(player.sideIndex))
                        .font(.system(size:11,weight:.semibold,design:.monospaced)).foregroundStyle(palette.accent)
                } else {
                    Text(strings[.nowPlaying].uppercased()).tracking(1.7).font(.caption.bold()).foregroundStyle(palette.accent)
                }
                Text(listeningTitle).font(.system(size:31,weight:.medium,design:.serif))
                    .lineLimit(2).minimumScaleFactor(0.72).help(listeningTitle)
                Text(listeningDetail).font(.system(size:14)).foregroundStyle(palette.secondary).lineLimit(2)
            }
            HStack(spacing:16) {
                listenButton(.previous,"backward.end.fill",strings[.previousTrack])
                listenButton(.toggle,playing ? "pause.fill":"play.fill",playing ? strings[.pause]:strings[.playPause])
                listenButton(.next,"forward.end.fill",strings[.nextTrack])
                if player.local {
                    Button {showQueue=true} label:{Image(systemName:"list.bullet").font(.title3)}
                        .buttonStyle(.plain).help(strings[.playQueue])
                }
            }
            if let record=player.edition,record.sides.count>1 {
                Button {player.flip()} label: {
                    Label(copy("Next side","Сменить сторону","Cambiar cara","换面")+"   "+player.flipText, systemImage:"arrow.triangle.2.circlepath")
                }.buttonStyle(.plain).foregroundStyle(palette.accent)
            }
            Divider()
            HStack {
                Menu {musicChoices} label:{Label(strings[.openMusic],systemImage:"folder")}
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Spacer()
                Menu {
                    ForEach(player.sources){ source in
                        Button(sourceName(source)){player.select(source)}
                    }
                } label:{Label(strings[.source],systemImage:"waveform")}
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.font(.callout).foregroundStyle(palette.secondary)
            deckControls
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func listeningView(_ size:CGSize) -> some View {
        HStack(spacing:26) {
            platter(expanded:false,focus:true)
            listeningInfo.frame(width:min(368,max(290,size.width*0.35)))
        }.padding(.horizontal,10)
    }

    private func workspace(_ size: CGSize) -> some View {
        let expanded = size.width >= 1120 && size.height >= 795
        let listening = listeningOverride ?? !expanded
        return VStack(spacing: 12) {
            header(listening)
                .fixedSize(horizontal: false, vertical: true)
            if listening {
                listeningView(size).frame(maxHeight:.infinity)
            } else if expanded {
                GeometryReader { area in
                    expandedStudio(size: area.size)
                }
            } else {
                mediaPanel()
                    .fixedSize(horizontal: false, vertical: true)
                GeometryReader { area in
                    compactStudio(height: area.size.height)
                }
            }
            if !listening || player.local || player.enabled || footerIcon == "exclamationmark.circle" {
                footer.fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, expanded ? 32 : 26)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: listening ? 1240 : expanded ? 1740 : 940)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $equalizer.presented) {
            EqualizerEditor(player: player, presentation: equalizer, skin: skin, strings: strings)
                .environment(\.locale, strings.locale)
        }
        .sheet(isPresented: $amplifier.presented) {
            AmplifierEditor(settings: $player.settings.tube, presentation: amplifier, meter: player.meter, skin: skin, strings: strings) {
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
                sourcePanel()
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
            VStack(spacing: tightSpacing ? 6 : 9) {
                sourcePanel(showStatus: true).fixedSize(horizontal: false, vertical: true)
                platter(expanded: true)
                    .padding(.horizontal, 6)
                    .layoutPriority(-1)
                deckControls
                effectPanel.fixedSize(horizontal: false, vertical: true)
                mediaPanel(narrow: true).fixedSize(horizontal: false, vertical: true)
                StereoMeter(display: player.meter, palette: palette, strings: strings)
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
                AmplifierEditor(settings: $player.settings.tube, presentation: amplifier, meter: player.meter, skin: skin, strings: strings,
                                embeddedChassisLimit: (rackWidth - 30) / TubeChassis.aspectRatio,
                                tightSpacing: tightSpacing)
                    .modifier(Panel(palette: palette))
            }
            .frame(width: rackWidth, height: size.height, alignment: .top)
        }
        .frame(height: size.height, alignment: .top)
    }

    private func header(_ listening:Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "opticaldisc.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(palette.accent)
                .frame(width: 26, height: 32)
                .accessibilityHidden(true)
            Text("Vinyl Tone").lineLimit(1).minimumScaleFactor(0.75)
                .font(.system(size: 22, weight: .medium, design: .serif))
                .tracking(-0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            modeSwitch(listening)
            Spacer()
            shelfButton
            HStack(spacing: 4) {
                Button { room.presented = true } label: { headerIcon("cube") }
                    .buttonStyle(.plain)
                    .keyboardShortcut("3", modifiers: .command)
                    .help(strings[.roomTitle] + "  ⌘3")
                    .accessibilityLabel(strings[.roomTitle])
                SkinPicker(selected: $skin, strings: strings)
                Menu {
                    Menu(strings[.languageMenu]) {
                        ForEach(AppLanguage.allCases) { choice in
                            Button {language=choice} label: {
                                if language==choice {Label(choice.title(in:strings),systemImage:"checkmark")}
                                else {Text(choice.title(in:strings))}
                            }
                        }
                    }
                    Button(strings[.toggleFullScreen]) {(NSApp.keyWindow ?? NSApp.mainWindow)?.toggleFullScreen(nil)}
                    Button(strings[.audioAccess]) {player.openAudioPrivacy()}
                    Button(strings[.helpTitle]) {openWindow(id:"help")}
                } label:{headerIcon("ellipsis.circle")}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(copy("More","Ещё","Más","更多"))
            }
            .foregroundStyle(palette.secondary)
            powerButton
        }
    }

    private var shelfButton: some View {
        Button { showShelf = true } label: {
            Label(copy.shelf, systemImage: "books.vertical.fill").fixedSize()
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 6)
                .frame(height: 36)

                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("l", modifiers: .command)
        .help(copy.shelf + "  ⌘L")
    }

    private var deckControls: some View {
        HStack(spacing: 3) {
            Text("RPM")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(palette.secondary)
                .padding(.horizontal, 5)
            ForEach(DiscSetup.speeds.indices, id: \.self) { i in
                let active = player.disc.speed == i
                Button { player.disc.speed = i } label: {
                    Text(DiscSetup.speeds[i])
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(active ? palette.background : palette.secondary)
                        .frame(width: 32, height: 25)
                        .background(active ? palette.accent : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(DiscSetup.speeds[i] + " RPM")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer(minLength: 1)
            Divider().frame(height: 16)
            Button { showDisc = true } label: {
                HStack(spacing: 4) {
                    Text(player.disc.pickup == 1 ? "MM" : player.disc.pickup == 2 ? "MC" : "—")
                    Text(copy("Wear","Износ","Desgaste","磨损"))
                        .foregroundStyle(palette.secondary).font(.system(size: 10))
                    Text(player.disc.wear,format:.percent.precision(.fractionLength(0)))
                        .monospacedDigit().foregroundStyle(palette.secondary)
                    Image(systemName: "slider.horizontal.3").foregroundStyle(palette.accent)
                }
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(minWidth: 110, minHeight: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(copy("Cartridge and wear","Звукосниматель и износ","Cápsula y desgaste","唱头和磨损") + "  ⌘D")
            .keyboardShortcut("d", modifiers: .command)
        }
        .padding(4)
        .background(palette.inset, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.border))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var powerButton: some View {
        PowerSwitch(skin: skin, strings: strings, enabled: player.enabled) { _ in player.toggle() }
        .help(player.enabled ? strings[.disableProcessing] : strings[.enableProcessing])
    }

    private func headerIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(palette.secondary)
            .frame(width: 30, height: 36)
            .contentShape(Rectangle())
    }

    private func sourceName(_ source: AudioSource) -> String {
        if source == .system { return strings[.systemAudio] }
        return source.name.isEmpty ? strings[.application] : source.name
    }

    private var compactTurntable: some View {
        VStack(alignment: .leading, spacing: 6) {
            processingStatus
            platter(expanded: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            deckControls
            AmplifierStrip(settings: $player.settings.tube, presentation: amplifier, skin: skin, strings: strings) {
                amplifier.presented = true
            }

            Rectangle().fill(palette.border).frame(height: 1)
            StereoMeter(display: player.meter, palette: palette, strings: strings)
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

    private var sizeRatio:Double { Double(player.edition?.layout.inches ?? 12)/12 }
    private func stylusPosition() -> Double {
        if player.local { return player.stylus() }
        return media.stylus() ?? turntableAnimation.frame().tracking
    }

    private func platter(expanded: Bool,focus:Bool=false) -> some View {
        let cue: ((Double)->Void)? = player.local ? { player.cueSide($0) } : nil
        return GeometryReader { geometry in
            let scale = min(geometry.size.width / 305, geometry.size.height / 286, focus ? 2.5 : expanded ? 1.8 : 1)
            ZStack {
                Circle()
                    .fill(palette.accent.opacity(player.state == .active ? 0.16 : 0.09))
                    .frame(width: 223, height: 223)
                    .blur(radius: 34)
                TurntableView(engaged: rotating, skin: skin, record: RecordView(skin: skin, artwork: artwork, pressing: pressing),
                              strings: strings, animation: turntableAnimation, showsDeck: expanded || skin != .studio,
                              changePressing: { pressing = $0 },
                              setPower: { engage in
                                  if player.local {
                                      if engage != player.playing { player.command(.toggle) }
                                  } else if engage != player.enabled { player.toggle() }
                              }, playback:stylusPosition,
                              placeNeedle:cue, sizeRatio:sizeRatio, mountedID:player.edition?.id, side:player.sideIndex, empty:player.emptyDeck, eject:player.ejectRecord)
            }
            .scaleEffect(scale)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    private func sourcePanel(showStatus: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                section(strings[.source], symbol: "waveform")
                if showStatus {
                    Spacer()
                    processingStatus.fixedSize()
                }
            }
            Menu {
                Menu(strings[.openMusic]) { musicChoices }
                Divider()
                ForEach(player.sources) { source in
                    Button { player.select(source) } label: {
                        if !player.local && source.id == player.selection.id { Label(sourceName(source), systemImage: "checkmark") }
                        else { Text(sourceName(source)) }
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: player.local ? "music.note" : player.selection == .system ? "speaker.wave.2" : "macwindow")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.accent)
                    Text(player.local ? player.song : sourceName(player.selection))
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
            .accessibilityValue(player.local ? player.song : sourceName(player.selection))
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
                    .opacity(player.equalizerOn ? 1 : 0.4)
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

    @State private var showShelf = false
    @State private var showDisc = false
    private var copy:Copy { Copy(language:language) }
    @State private var showQueue = false
    private var artwork:CGImage? { player.local ? player.cover : media.artwork }
    @ViewBuilder private var musicChoices:some View {
        Button(copy.shelf) { showShelf = true }
        if player.local {
            Button(DiscSetup.speeds[player.disc.speed]+" RPM · MM / MC") {showDisc=true}
            if let record=player.edition, record.sides.count > 1 {
                Button(player.sideIndex/2 == player.nextSide/2 ? copy("Flip record","Перевернуть пластинку","Girar disco","翻面") : copy("Change disc","Сменить диск","Cambiar disco","换碟")) {player.flip()}
            }
        }
        Divider()
        Button(strings[.filesChoice]) { player.choose(.tracks,strings:strings) }
        Button(strings[.folderChoice]) { player.choose(.folder,strings:strings) }
        Button(strings[.playlistChoice]) { player.choose(.playlist,strings:strings) }
        if player.local {
            Divider()
            Button(strings[.playQueue]) { showQueue = true }
            Button(strings[.stopQueue]) { player.stopFiles() }
        }
    }
    private var queueView:some View {
        VStack(alignment:.leading) {
            Text(strings[.playQueue]).font(.headline)
            List(player.tracks.indices,id:\.self) { i in
                Button {
                    player.chooseTrack(i)
                    showQueue = false
                } label: {
                    HStack {
                        Text(String(i+1)).monospacedDigit()
                        Text(player.tracks[i].lastPathComponent).lineLimit(1)
                        Spacer()
                        if i == player.index { Image(systemName:"waveform") }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack {
                Button(strings[.stopQueue]) { showQueue = false; player.stopFiles() }
                Spacer()
                Button(strings[.eqDone]) { showQueue = false }.keyboardShortcut(.cancelAction)
            }
        }.padding(18).frame(width:460,height:390)
    }

    private func mediaPanel(narrow: Bool = false) -> some View {
        let session = media.session
        let title = player.local ? player.song : (session?.title ?? "")
        let playing = player.local ? player.playing : session?.playing == true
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
            Menu { musicChoices } label: {
                if player.local || narrow { Image(systemName:"folder.badge.plus") }
                else { Label(strings[.openMusic], systemImage:"folder.badge.plus").font(.caption) }
            }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help(strings[.openMusic]).accessibilityLabel(strings[.openMusic])
            if player.local {
                if let record = player.edition, record.sides.count > 1 {
                    Button { player.flip() } label: {
                        Label(player.flipText, systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 7).frame(height: 26)
                            .background(palette.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(player.sideIndex/2 == player.nextSide/2 ? copy("Flip record","Перевернуть пластинку","Girar disco","翻面") : copy("Change disc","Сменить диск","Cambiar disco","换碟"))
                }
                Button { showQueue = true } label: { Image(systemName:"list.bullet") }
                    .buttonStyle(.plain).help(strings[.playQueue]).accessibilityLabel(strings[.playQueue])
            } else if !narrow, let source = media.sourceName {
                Text(source)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 140)
            }
            HStack(spacing: 5) {
                transport(.previous, symbol: "backward.end.fill", label: strings[.previousTrack])
                transport(.toggle, symbol: playing ? "pause.fill" : "play.fill",
                          label: playing ? strings[.pause] : strings[.playPause])
                transport(.next, symbol: "forward.end.fill", label: strings[.nextTrack])
            }
            .disabled(!player.local && media.sending)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .modifier(Panel(palette: palette))
    }

    private var mediaThumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return ZStack {
            shape.fill(palette.accent.opacity(0.09))
            if let artwork = artwork {
                Image(decorative: artwork, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(palette.accent)
            }
        }
        .frame(width: 26, height: 32)
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    private var mediaDetail: String {
        if player.scanning { return strings[.readingMusic] }
        if player.local { return strings[.playQueue]+" · "+String(player.index+1)+" / "+String(player.tracks.count) }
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
        let unavailable = player.local
            ? ((command == .previous && player.index == 0) || (command == .next && player.index+1 >= player.tracks.count))
            : media.session?.commandID(for: command) == nil
        return Button {
            if player.local { player.command(command) }
            else { Task { await media.control(command) } }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: skin == .chrome ? 38 : 34, height: 29)
        }
        .buttonStyle(DeckKeyStyle(skin: skin, active: command == .toggle, prominent: command == .toggle))
        .disabled(unavailable)
        .opacity(unavailable ? 0.45 : 1)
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
            Button(strings[player.local ? .stopQueue : .audioAccess]) { if player.local { player.stopFiles() } else { player.openAudioPrivacy() } }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(palette.accent)
                .help(strings[player.local ? .stopQueue : .audioAccessHelp])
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
        if player.local { return strings[player.enabled ? .processingOn : .processingOff] }
        return switch player.state {
        case .off: strings[.firstAccess]
        case .connecting: strings[.connectingOutput]
        case .waiting: strings[.openAndPlay]
        case .active:
            player.hasSignal ? strings[.playingThroughOutput] : strings[.playSelectedSource]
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
