import AVFoundation
import MediaPlayer
import SwiftUI
import UniformTypeIdentifiers

@main
struct VinylTone: App {
    @StateObject private var player = Player()
    var body: some Scene {
        WindowGroup {
            Studio(p:player)
        }
    }
}

struct Studio: View {
    @ObservedObject var p: Player
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("language") private var language = AppLanguage.system
    @AppStorage("skin") private var skin = StudioSkin.walnut
    @AppStorage("pressing") private var pressing = Pressing.black
    @StateObject private var heat = AmplifierPresentation()
    @State private var studio=false
    @State private var room = false
    @State private var collection = false
    @State private var options = false
    @State private var apple = false
    private var t:Copy { Copy(language:language) }
    @State private var list = false
    @State private var append = false
    @State private var help = false
    private var power: TubePower {
        TubePower(model:p.settings.tube.model,enabled:p.state.playing && !p.bypass && p.settings.tube.enabled)
    }
    @State private var page = 0
    @State private var band = 0
    @State private var importing = false
    @State private var drag: Double?
    private var s: AppStrings { AppStrings(language) }
    private var accent: Color { skin.palette.accent }
    @State private var choosing = false
    @State private var folderPrompt = false
    @State private var playlist: URL?
    private enum Source { case files, folder, list }
    @State private var source = Source.files
    private var openLabel: String { s[p.scanning ? .readingMusic : .openMusic] }
    private var types: [UTType] {
        switch source {
        case .folder: return [.folder]
        case .files: return [.audio]
        case .list: return [.item]
        }
    }
    private func pick(_ kind: Source) {
        source = kind
        importing = true
    }
    private func picked(_ result: Result<[URL],Error>) {
        do {
            let urls = try result.get()
            guard let first = urls.first else { return }
            if source == .list || (source == .files && MusicBatch.playlists.contains(first.pathExtension.lowercased())) {
                guard MusicBatch.playlists.contains(first.pathExtension.lowercased()) else {
                    p.error = s[.playlistChoice]; return
                }
                playlist = first
                folderPrompt = true
            } else if source == .folder {
                let listURL = playlist
                playlist = nil
                Task { await p.importFolder(first,playlist:listURL,append:append,strings:s) }
            } else { p.enqueue(urls,append:append) }
        } catch { p.error = error.localizedDescription }
    }


    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 700
            ScrollView {
                VStack(spacing:10) {
                    HStack {
                        Text("Vinyl Tone").font(.system(size:30,weight:.medium,design:.serif)).lineLimit(1).minimumScaleFactor(0.55)
                        Spacer()
                        Button { collection = true } label: { Image(systemName:"books.vertical").frame(width:40,height:44) }
                            .accessibilityLabel(t.shelf)
                        Button { room = true } label: { Image(systemName:"cube").frame(width:42,height:44) }
                            .accessibilityLabel(s[.roomTitle])
                        Button { append = false; list = true } label: { Image(systemName:"list.bullet").frame(width:42,height:44) }
                            .accessibilityLabel(queueTitle)
                        Menu {
                            Button(openLabel,systemImage:"folder") { append = false; choosing = true }
                            Button("Apple Music",systemImage:"music.note") { apple = true }
                            Button(s[.demo],systemImage:"waveform") { p.open(nil) }
                            Picker(s[.appearance],selection:$skin) {
                                ForEach(StudioSkin.allCases) { item in Text(s[item.title]).tag(item) }
                            }
                            Picker(s[.vinyl],selection:$pressing) {
                                ForEach(Pressing.allCases,id:\.self) { item in Text(s[item.title]).tag(item) }
                            }
                            Button(s[.help],systemImage:"questionmark.circle") { help = true }
                            Picker(s[.languageMenu],selection:$language) {
                                ForEach(AppLanguage.allCases) { item in
                                    Text(item == .system ? "iOS" : item.title(in:s)).tag(item)
                                }
                            }
                        } label: { Image(systemName:"ellipsis.circle").font(.title2).frame(width:44,height:44) }
                    }
                    Picker("",selection:$studio) {
                        Text(t("Listen","Плеер","Escuchar","播放")).tag(false)
                        Text(t("Studio","Студия","Estudio","工作室")).tag(true)
                    }.pickerStyle(.segmented)
                    let layout = wide && studio ? AnyLayout(HStackLayout(alignment:.top,spacing:28)) : AnyLayout(VStackLayout(spacing:18))
                    layout {
                        transport(height:geo.size.height,wide:wide).frame(maxWidth:.infinity)
                        if studio {panel.frame(maxWidth:.infinity)}
                    }
                }
                .padding(.horizontal,16).padding(.vertical,8).frame(maxWidth:1150).frame(maxWidth:.infinity)
            }
        }
        .background(LinearGradient(colors:[accent.opacity(0.09),.clear],startPoint:.top,endPoint:.center)
            .background(skin.palette.background).ignoresSafeArea())
        .tint(accent)
        .preferredColorScheme(skin.palette.scheme)
        .onChange(of:scenePhase, initial:true) { _, phase in
            if phase != .active {p.flushListening()}
            if phase == .active { p.refreshMusic() }
        }
        .onChange(of:power,initial:true) { _, value in heat.follow(value) }
        .fullScreenCover(isPresented:$room) {
            ListeningRoom(skin:skin,model:p.settings.tube.model,pressing:pressing,artwork:p.labelImage,
                          spinning:p.state.playing,glowing:power.enabled,sizeRatio:p.emptyDeck ? 0 : p.recordRatio,turns:p.disc.turns,meter:p.meter,thermals:heat.thermals,
                          exit:{ room = false }).ignoresSafeArea().statusBarHidden()
                .accessibilityAction(.escape) { room = false }
        }
        .sheet(isPresented:$collection) { ShelfView(p:p,shelf:p.shelf,pressing:$pressing,t:t) }
        .sheet(isPresented:$options) { DiscOptions(p:p,t:t,pressing:pressing,skin:skin,artwork:p.labelImage) }
        .sheet(isPresented:$apple) { MusicBrowser(p:p,t:t) }
        .onOpenURL { url in
            guard url.scheme == "vinyltone" else {return}
            if url.host == "shelf" {collection=true}
            if url.host == "player" {collection=false}
        }
        .sheet(isPresented:$list,onDismiss:{ if append { choosing = true } }) { queueView }
        .alert(s[.helpTitle],isPresented:$help) { Button("OK") {} } message: { Text(instructions) }
        .confirmationDialog(openLabel,isPresented:$choosing,titleVisibility:.visible) {
            if !append && !p.systemAudio { Button(s[.systemAudio]) { p.useSystem() } }
            Button(s[.filesChoice]) { playlist = nil; pick(.files) }
            Button(s[.folderChoice]) { playlist = nil; pick(.folder) }
            Button(s[.playlistChoice]) { pick(.list) }
        }
        .alert(s[.playlistFolder],isPresented:$folderPrompt) {
            Button(s[.folderChoice]) { pick(.folder) }
            Button(role:.cancel) { playlist = nil } label: { Text(local("Cancel","Отмена","Cancelar","取消")) }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:types,allowsMultipleSelection:source == .files,onCompletion:picked)
        .alert("Vinyl Tone",isPresented:Binding(get:{ p.error != nil },set:{ if !$0 { p.error = nil } })) {
            Button("OK") { p.error = nil }
        } message: { Text(p.error ?? "") }
        #if DEBUG
        .task {
            let flags = ProcessInfo.processInfo.arguments
            if flags.contains("-verifyPlayback") { await p.verifyPlayback() }
            #if targetEnvironment(simulator)
            if flags.contains("-verifyEffect") { await p.verifyEffect() }
            if flags.contains("-inspectEQ") || flags.contains("-inspectAmp") {studio=true}
            if flags.contains("-inspectEQ") { page = 1; p.open(nil) }
            if flags.contains("-inspectRoom") { p.settings.tube.enabled = true; p.open(nil); room = true }
            if flags.contains("-inspectAmp") { p.settings.tube.enabled = true; page = 2; p.open(nil) }
            #endif
        }
        #endif
    }

    private func transport(height:CGFloat,wide:Bool) -> some View {
        let reserve: CGFloat = page == 2 ? 645 : 477
        let width = wide ? min(440,max(175,height-280)) : min(375,max(124,(height-reserve)*1.06))
        return VStack(spacing:7) {
            if !studio || wide || page != 1 {
                Deck(p:p,skin:skin,strings:s,pressing:$pressing).frame(maxWidth:studio ? width:min(560,height*0.52))
            }
            if !p.systemAudio {
                HStack {
                    Button { options=true } label: {
                        Label(DiscSetup.speeds[p.disc.speed]+" RPM · "+["—","MM","MC"][p.disc.pickup],systemImage:"dial.medium")
                    }
                    if let record=p.edition, record.sides.count>1 {
                        Spacer()
                        Button { withAnimation { p.flip() } } label:{
                            Label((Cut.letter(p.sideIndex)+" → "+Cut.letter(p.nextSide))+" · "+(p.sideIndex/2 == p.nextSide/2 ? t("Flip","Перевернуть","Girar","翻面") : t("Change disc","Сменить диск","Cambiar disco","换碟")),systemImage:"arrow.triangle.2.circlepath")
                        }.buttonStyle(.bordered).background(p.awaitingFlip ? accent.opacity(0.15) : .clear,in:Capsule())
                    }
                }.font(.subheadline.monospacedDigit()).sensoryFeedback(.impact,trigger:p.sideIndex)
            }
            if p.systemAudio {
                HStack(spacing:4) {
                    if let playing = p.applePlaying {
                        Text("Apple Music").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength:0)
                        Button { p.sendApple(.previous) } label: {
                            Image(systemName:"backward.end.fill").frame(width:44,height:44)
                        }.accessibilityLabel(s[.previousTrack])
                        Button { p.sendApple(playing ? .pause : .play) } label: {
                            Image(systemName:playing ? "pause.fill" : "play.fill")
                                .frame(width:50,height:50).foregroundStyle(skin.palette.onButton).background(skin.palette.button,in:Circle())
                        }.accessibilityLabel(s[.playPause])
                        Button { p.sendApple(.next) } label: {
                            Image(systemName:"forward.end.fill").frame(width:44,height:44)
                        }.accessibilityLabel(s[.nextTrack])
                    } else {
                        Label(s[.systemAudio],systemImage:"waveform").font(.headline)
                        Spacer()
                        if p.musicAccess == .notDetermined || p.musicAccess == .denied {
                            Button(action:p.requestMusic) { Label("Apple Music",systemImage:"music.note").frame(minHeight:44) }
                        }
                    }
                }.frame(minHeight:46)
            } else {
                HStack(spacing:12) {
                    if let cover = p.cover {
                        cover.resizable().scaledToFill().frame(width:46,height:46).clipShape(RoundedRectangle(cornerRadius:6))
                    }
                    VStack(alignment:.leading,spacing:4) {
                        Text(p.title).font(.headline).lineLimit(1)
                        Text(p.artist.isEmpty ? "Vinyl Tone  /  \(p.state.duration == 0 ? s[.demo] : "Stereo")" : p.artist)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if p.queue.count > 1 {
                        Button { p.step(-1) } label: { Image(systemName:"backward.end.fill").frame(width:32,height:44) }.accessibilityLabel(s[.previousTrack])
                    }
                    Button { p.toggle() } label: {
                        Image(systemName:p.state.playing ? "pause.fill" : "play.fill")
                            .frame(width:50,height:50).foregroundStyle(skin.palette.onButton).background(skin.palette.button,in:Circle())
                    }.accessibilityLabel(s[.playPause])
                    if p.queue.count > 1 {
                        Button { p.step(1) } label: { Image(systemName:"forward.end.fill").frame(width:32,height:44) }.accessibilityLabel(s[.nextTrack])
                    }
                }
                if p.state.duration > 0 {
                    HStack {
                        Text(clock(drag ?? p.state.elapsed))
                        Slider(value:Binding(get:{drag ?? p.state.elapsed},set:{drag = $0}),in:0...max(0.01,p.state.duration)) { editing in
                            if !editing, let time = drag { p.seek(time); drag = nil }
                        }
                        Text(clock(p.state.duration))
                    }.font(.caption.monospacedDigit()).frame(height:30)
                }
            }
            HStack {
                Button { append = false; choosing = true } label: { Label(openLabel,systemImage:"folder").frame(minHeight:32) }.buttonStyle(.bordered)
                Spacer()
                PowerSwitch(skin:skin,strings:s,enabled:!p.bypass) { p.bypass = !$0 }
            }
            if studio {HStack(spacing:18) {
                if !p.systemAudio { meter(s[.meterInput],0) }
                meter(s[.meterOutput],2)
            }}
        }
    }

    private func clock(_ t:Double) -> String { String(format:"%d:%02d",Int(t)/60,Int(t)%60) }

    private func meter(_ title:String,_ first:Int) -> some View {
        let db = p.state.levels.map { 20*log10(max(0.0001,Double($0))) }
        let level = max(db[first],db[first+1])
        return VStack(spacing:4) {
            HStack {
                Text(title)
                Spacer()
                Text(level <= -80 ? "— dBFS" : String(format:"%.1f dBFS",level))
            }.font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            ForEach(first...first+1,id:\.self) { ch in
                GeometryReader { g in
                    Capsule().fill(skin.palette.border)
                    Capsule().fill(accent).frame(width:g.size.width*min(1,max(0,1+db[ch]/60)))
                    let peak = 20*log10(max(0.0001,Double(p.state.peaks[ch])))
                    if peak > -60 {
                        Rectangle().fill(peak > 0 ? Color.red : skin.palette.text).frame(width:2)
                            .offset(x:(g.size.width-2)*min(1,1+peak/60))
                    }
                }.frame(height:4)
            }
        }
    }

    private var panel: some View {
        VStack(spacing:9) {
            Picker(s[.sound],selection:$page) {
                Text(s[.vinyl]).tag(0)
                Text("EQ").tag(1)
                Text(s[.amp]).tag(2)
            }.pickerStyle(.segmented)
            if page == 0 {
                Picker(s[.vinyl],selection:$p.settings.profile) {
                    Text(s[.hiFi]).tag(Int32(0))
                    Text(s[.warm]).tag(Int32(1))
                    Text(s[.vintage]).tag(Int32(2))
                }.pickerStyle(.segmented)
                let detail: [TextKey] = [.hiFiDetail,.warmDetail,.vintageDetail]
                Text(s[detail[Int(p.settings.profile)]]).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing:18) {
                    adjust(.coloration,$p.settings.amount)
                    adjust(.recordNoise,$p.settings.noise)
                }
            } else if page == 1 { equalizer }
            else { amplifier }
        }.padding(12).background(skin.palette.panel,in:RoundedRectangle(cornerRadius:18))
    }

    private func adjust(_ title:TextKey, _ value:Binding<Double>) -> some View {
        DeckAdjustment(skin:skin,title:s[title],renderedValue:s.percent(value.wrappedValue),position:value)
    }

    private func parameter(_ title:String,_ value:Binding<Double>,_ range:ClosedRange<Double> = 0...1,_ display:String? = nil) -> some View {
        VStack(spacing:3) {
            HStack {
                Text(title)
                Spacer()
                Text(display ?? s.percent(value.wrappedValue)).monospacedDigit().foregroundStyle(accent)
            }.font(.subheadline)
            Slider(value:value,in:range).accessibilityLabel(title)
        }
    }

    private var amplifier: some View {
        let tube = p.settings.tube
        return VStack(spacing:7) {
            HStack {
                Picker(s[.ampTitle],selection:$p.settings.tube.model) {
                    ForEach(TubeModel.allCases) { model in Text(model.name).tag(model) }
                }.labelsHidden()
                Spacer()
                PowerSwitch(skin:skin,strings:s,subject:.ampTitle,enabled:tube.enabled) { p.settings.tube.enabled = $0 }
            }
            TubeLighting(presentation:heat) { glow in
                TubeChassis(model:tube.model,glow:glow.enumerated().map { i, t in
                    t * (0.85 + 0.55 * p.meter.motion.pulse(i))
                },pointer:p.meter.motion.position)
            }.aspectRatio(TubeChassis.aspectRatio,contentMode:.fit)
            Text(s[tube.model.detail]).font(.caption).foregroundStyle(.secondary)
            adjust(.ampDrive,$p.settings.tube.drive).disabled(!tube.enabled)
        }
    }

    private var equalizer: some View {
        let b = $p.settings.bands[band]
        let value = b.wrappedValue
        let preset = EQPreset.allCases.first { $0.bands == p.settings.bands }
        return VStack(spacing:7) {
            HStack {
                Menu {
                    ForEach(EQPreset.allCases) { item in
                        Button(s[item.title]) { p.settings.bands = item.bands; p.eq = true }
                    }
                } label: { Label(s[preset?.title ?? .eqCustom],systemImage:"slider.horizontal.3") }
                Spacer()
                PowerSwitch(skin:skin,strings:s,subject:.equalizer,enabled:p.eq) { p.eq = $0 }
            }
            EqualizerPlot(bands:p.settings.bands,sampleRate:p.state.sampleRate,skin:skin,strings:s,selectedBand:band)
                .equatable().frame(height:94).opacity(p.eq ? 1 : 0.4)
            Picker(s[.equalizer],selection:$band) {
                ForEach(0..<5,id:\.self) { i in Text("0\(i+1)").tag(i) }
            }.pickerStyle(.segmented)
            HStack {
                Picker(s[.eqShape],selection:b.shape) {
                    ForEach(EQShape.allCases) { shape in Text(s[shape.title]).tag(shape) }
                }.labelsHidden()
                Spacer()
                Toggle(s[.eqBandEnabled],isOn:b.enabled).labelsHidden()
            }
            parameter(s[.eqFrequency],Binding(get:{EQBand.position(value.frequency)},set:{b.frequency.wrappedValue = EQBand.frequency(at:$0).rounded()}),0...1,s.number(value.frequency)+" Hz")
            parameter(s[.eqGain],b.gain,EQBand.gainRange,s.number(value.gain,digits:1)+" dB")
            parameter("Q",b.q,EQBand.qRange,s.number(value.q,digits:2))
            Text(s[.eqWidthHint]).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private extension Studio {
    func local(_ en:String,_ ru:String,_ es:String,_ zh:String) -> String {
        switch language.resolve() {
        case .russian: ru
        case .spanish: es
        case .simplifiedChinese: zh
        default: en
        }
    }

    var queueTitle:String { s[.playQueue] }
    var instructions:String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let heading = version.map { "Vinyl Tone v" + $0 + "\n\n" } ?? ""
        return heading + local("Choose tracks, a folder or a local playlist. On applies the effect. Off restores the original sound without pausing. Tap the record to change its finish, hold to choose one. Drag the cartridge to play or pause. In 3D, drag to orbit, pinch to zoom and double-tap to exit.",
              "Выберите треки, папку или локальный плейлист. «Вкл» включает обработку, «Выкл» возвращает исходный звук без паузы. Коснитесь диска для смены цвета или удерживайте для выбора. Перетащите иглу для запуска или паузы. В 3D поворачивайте сцену пальцем, меняйте масштаб двумя, дважды коснитесь экрана для выхода.",
              "Elige pistas, una carpeta o una lista local. Encendido aplica el efecto. Apagado recupera el sonido original sin pausar. Toca el disco para cambiar el color o mantén pulsado para elegir. Arrastra la aguja para reproducir o pausar. En 3D arrastra para girar, pellizca para ampliar y toca dos veces para salir.",
              "选择歌曲、文件夹或本地播放列表。“开”启用音效，“关”恢复原声且不中断播放。轻触唱片换色，长按选择款式。拖动唱针播放或暂停。在 3D 中拖动旋转、双指缩放，双击退出。")
    }
    var queueView:some View {
        NavigationStack {
            List {
                Toggle(local("Repeat queue","Повторять очередь","Repetir cola","循环播放"),isOn:$p.repeatQueue)
                ForEach(p.queue.indices,id:\.self) { i in
                    Button { p.select(i); list = false } label: {
                        HStack {
                            Text(String(i+1)).monospacedDigit().foregroundStyle(.secondary)
                            Text(p.queue[i].deletingPathExtension().lastPathComponent).lineLimit(2)
                            Spacer()
                            if !p.systemAudio && i == p.index { Image(systemName:"waveform") }
                        }
                    }
                }
                if !p.queue.isEmpty {
                    Button(s[.stopQueue],role:.destructive) { p.clearQueue(); list = false }
                }
                Button { append = true; list = false } label: { Label(openLabel,systemImage:"plus") }
            }
            .navigationTitle(queueTitle)
            .toolbar { Button(s[.eqDone]) { list = false } }
        }
    }
}
