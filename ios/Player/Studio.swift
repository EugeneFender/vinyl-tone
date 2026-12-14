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
    @AppStorage("language") private var language = AppLanguage.system
    @AppStorage("skin") private var skin = StudioSkin.walnut
    @AppStorage("pressing") private var pressing = Pressing.black
    @StateObject private var heat = AmplifierPresentation()
    @State private var room = false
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
    private var openLabel: String {
        switch language.resolve() {
        case .russian: "Открыть файл"
        case .spanish: "Abrir archivo"
        case .simplifiedChinese: "打开音频"
        default: "Open audio"
        }
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 700
            ScrollView {
                VStack(spacing:10) {
                    HStack {
                        Text("Vinyl Tone").font(.system(size:30,weight:.medium,design:.serif))
                        Spacer()
                        Button { room = true } label: { Image(systemName:"cube").frame(width:42,height:44) }
                            .accessibilityLabel(s[.roomTitle])
                        Button { append = false; list = true } label: { Image(systemName:"list.bullet").frame(width:42,height:44) }
                            .accessibilityLabel(queueTitle)
                        Menu {
                            Button(openLabel,systemImage:"folder") { append = false; importing = true }
                            Button("Demo",systemImage:"waveform") { p.open(nil) }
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
                    let layout = wide ? AnyLayout(HStackLayout(alignment:.top,spacing:28)) : AnyLayout(VStackLayout(spacing:18))
                    layout {
                        transport(height:geo.size.height,wide:wide).frame(maxWidth:.infinity)
                        panel.frame(maxWidth:.infinity)
                    }
                }
                .padding(.horizontal,16).padding(.vertical,8).frame(maxWidth:1150).frame(maxWidth:.infinity)
            }
        }
        .background(LinearGradient(colors:[accent.opacity(0.09),.clear],startPoint:.top,endPoint:.center)
            .background(skin.palette.background).ignoresSafeArea())
        .tint(accent)
        .preferredColorScheme(skin.palette.scheme)
        .onChange(of:power,initial:true) { _, value in heat.follow(value) }
        .fullScreenCover(isPresented:$room) {
            ListeningRoom(skin:skin,model:p.settings.tube.model,pressing:pressing,artwork:p.labelImage,
                          spinning:p.state.playing,glowing:power.enabled,meter:p.meter,thermals:heat.thermals,
                          exit:{ room = false }).ignoresSafeArea().statusBarHidden()
                .accessibilityAction(.escape) { room = false }
        }
        .sheet(isPresented:$list,onDismiss:{ if append { importing = true } }) { queueView }
        .alert(s[.helpTitle],isPresented:$help) { Button("OK") {} } message: { Text(instructions) }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.audio],allowsMultipleSelection:true) { result in
            switch result {
            case .success(let urls): p.enqueue(urls,append:append)
            case .failure(let error): p.error = error.localizedDescription
            }
        }
        .alert("Vinyl Tone",isPresented:Binding(get:{ p.error != nil },set:{ if !$0 { p.error = nil } })) {
            Button("OK") { p.error = nil }
        } message: { Text(p.error ?? "") }
        #if targetEnvironment(simulator) && DEBUG
        .task {
            let flags = ProcessInfo.processInfo.arguments
            if flags.contains("-verifyEffect") { await p.verifyEffect() }
            if flags.contains("-inspectEQ") { page = 1; p.open(nil) }
            if flags.contains("-verifyPlayback") { await p.verifyPlayback() }
            if flags.contains("-inspectRoom") { p.settings.tube.enabled = true; p.open(nil); room = true }
            if flags.contains("-inspectAmp") { p.settings.tube.enabled = true; page = 2; p.open(nil) }
        }
        #endif
    }

    private func transport(height:CGFloat,wide:Bool) -> some View {
        let reserve: CGFloat = page == 2 ? 645 : 477
        let width = wide ? min(440,max(175,height-280)) : min(375,max(124,(height-reserve)*1.06))
        return VStack(spacing:7) {
            if wide || page != 1 {
                Deck(p:p,skin:skin,strings:s,pressing:$pressing).frame(maxWidth:width)
            }
            HStack(spacing:12) {
                if let cover = p.cover {
                    cover.resizable().scaledToFill().frame(width:46,height:46).clipShape(RoundedRectangle(cornerRadius:6))
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(p.title).font(.headline).lineLimit(1)
                    Text(p.artist.isEmpty ? "Vinyl Tone  /  \(p.state.duration == 0 ? "Demo" : "Stereo")" : p.artist)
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
            HStack {
                Button { append = false; importing = true } label: { Label(openLabel,systemImage:"folder").frame(minHeight:32) }.buttonStyle(.bordered)
                Spacer()
                Button { p.bypass.toggle() } label: {
                    DeckPowerLabel(skin:skin,enabled:!p.bypass,title:"DSP")
                }.buttonStyle(DeckKeyStyle(skin:skin,active:!p.bypass))
            }
            HStack(spacing:18) {
                meter(s[.meterInput],0)
                meter(s[.meterOutput],2)
            }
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
                Text("AMP").tag(2)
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
                Toggle(s[.ampInChain],isOn:$p.settings.tube.enabled).fixedSize()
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
                Toggle("EQ",isOn:$p.eq).fixedSize()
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

    var queueTitle:String { local("Play queue","Очередь","Cola","播放队列") }
    var instructions:String {
        local("Select one or more tracks. Tap the record to change its finish, hold to choose one. Drag the cartridge to play or pause. In 3D, drag to orbit, pinch to zoom and double-tap to exit.",
              "Выберите один или несколько треков. Коснитесь диска для смены цвета или удерживайте для выбора. Перетащите иглу для запуска или паузы. В 3D поворачивайте сцену пальцем, меняйте масштаб двумя, дважды коснитесь экрана для выхода.",
              "Selecciona una o varias pistas. Toca el disco para cambiar el color o mantén pulsado para elegir. Arrastra la aguja para reproducir o pausar. En 3D arrastra para girar, pellizca para ampliar y toca dos veces para salir.",
              "选择一首或多首曲目。轻触唱片换色，长按选择款式。拖动唱针播放或暂停。在 3D 中拖动旋转、双指缩放，双击退出。")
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
                            if i == p.index { Image(systemName:"waveform") }
                        }
                    }
                }
                Button { append = true; list = false } label: { Label(openLabel,systemImage:"plus") }
            }
            .navigationTitle(queueTitle)
            .toolbar { Button(s[.eqDone]) { list = false } }
        }
    }
}
