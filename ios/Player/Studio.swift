import SwiftUI
import UniformTypeIdentifiers

@main
struct VinylTone: App {
    @StateObject private var player = Player()
    var body: some Scene {
        WindowGroup {
            Studio(p:player).preferredColorScheme(.dark)
        }
    }
}

struct Studio: View {
    @ObservedObject var p: Player
    @AppStorage("language") private var language = AppLanguage.system
    @AppStorage("wood") private var wood = true
    @State private var page = 0
    @State private var band = 0
    @State private var importing = false
    @State private var drag: Double?
    private var s: AppStrings { AppStrings(language) }
    private var accent: Color { wood ? Color(red:1,green:0.67,blue:0.36) : Color(red:0.54,green:0.88,blue:0.79) }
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
                VStack(spacing:20) {
                    HStack {
                        Text("Vinyl Tone").font(.system(size:30,weight:.medium,design:.serif))
                        Spacer()
                        Menu {
                            Button(openLabel,systemImage:"folder") { importing = true }
                            Button("Demo",systemImage:"waveform") { p.open(nil) }
                            Toggle(s[.skinWalnut],isOn:$wood)
                            Picker(s[.languageMenu],selection:$language) {
                                ForEach(AppLanguage.allCases) { item in
                                    Text(item == .system ? "iOS" : item.title(in:s)).tag(item)
                                }
                            }
                        } label: { Image(systemName:"ellipsis.circle").font(.title2).frame(width:44,height:44) }
                    }
                    let layout = wide ? AnyLayout(HStackLayout(alignment:.top,spacing:28)) : AnyLayout(VStackLayout(spacing:18))
                    layout {
                        transport.frame(maxWidth:.infinity)
                        panel.frame(maxWidth:.infinity)
                    }
                }
                .padding(20).frame(maxWidth:1150).frame(maxWidth:.infinity)
            }
        }
        .background(LinearGradient(colors:[accent.opacity(0.09),.clear],startPoint:.top,endPoint:.center)
            .background(Color(white:0.065)).ignoresSafeArea())
        .tint(accent)
        .fileImporter(isPresented:$importing,allowedContentTypes:[.audio]) { result in
            switch result {
            case .success(let url): p.open(url)
            case .failure(let error): p.error = error.localizedDescription
            }
        }
        .alert("Vinyl Tone",isPresented:Binding(get:{ p.error != nil },set:{ if !$0 { p.error = nil } })) {
            Button("OK") { p.error = nil }
        } message: { Text(p.error ?? "") }
        #if targetEnvironment(simulator) && DEBUG
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-verifyPlayback") { p.open(nil) } }
        .onChange(of:p.state.elapsed) { _, time in
            if time > 0.25, time < 0.6, p.state.levels.allSatisfy({ $0 > 0 && $0.isFinite }),
               ProcessInfo.processInfo.arguments.contains("-verifyPlayback") {
                try? Data("passed".utf8).write(to: URL.documentsDirectory.appending(path:"playback-check"))
            }
        }
        #endif
    }

    private var transport: some View {
        VStack(spacing:12) {
            Deck(playing:p.state.playing,cover:p.cover,progress:p.state.elapsed/max(1,p.state.duration),accent:accent,wood:wood)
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
                Button { p.toggle() } label: {
                    Image(systemName:p.state.playing ? "pause.fill" : "play.fill")
                        .frame(width:50,height:50).foregroundStyle(.black).background(accent,in:Circle())
                }.accessibilityLabel(s[.playPause])
            }
            if p.state.duration > 0 {
                HStack {
                    Text(clock(drag ?? p.state.elapsed))
                    Slider(value:Binding(get:{drag ?? p.state.elapsed},set:{drag = $0}),in:0...max(0.01,p.state.duration)) { editing in
                        if !editing, let time = drag { p.seek(time); drag = nil }
                    }
                    Text(clock(p.state.duration))
                }.font(.caption.monospacedDigit())
            }
            HStack {
                Button { importing = true } label: { Label(openLabel,systemImage:"folder").frame(minHeight:32) }.buttonStyle(.bordered)
                Spacer()
                Toggle("DSP",isOn:Binding(get:{!p.bypass},set:{p.bypass = !$0})).fixedSize()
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
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(db[ch] > 0 ? .red : accent).frame(width:g.size.width*min(1,max(0,1+db[ch]/60)))
                }.frame(height:4)
            }
        }
    }

    private var panel: some View {
        VStack(spacing:16) {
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
                parameter(s[.coloration],$p.settings.amount)
                parameter(s[.recordNoise],$p.settings.noise)
            } else if page == 1 { equalizer }
            else { amplifier }
        }.padding(16).background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:18))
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
        let names = ["single-ended","push-pull","chime","headroom","velvet"]
        return VStack(spacing:12) {
            Toggle(s[.ampTitle],isOn:$p.settings.tube.enabled)
            Image(names[Int(tube.model.rawValue)-1]+".jpg").resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:10))
            Picker(s[.ampTitle],selection:$p.settings.tube.model) {
                ForEach(TubeModel.allCases) { model in Text(model.name).tag(model) }
            }
            Text(s[tube.model.detail]).font(.caption).foregroundStyle(.secondary)
            parameter(s[.ampDrive],$p.settings.tube.drive).disabled(!tube.enabled)
        }
    }

    private var equalizer: some View {
        let b = $p.settings.bands[band]
        let value = b.wrappedValue
        let preset = EQPreset.allCases.first { $0.bands == p.settings.bands }
        return VStack(spacing:12) {
            Toggle(s[.eqParametric],isOn:$p.eq)
            Menu {
                ForEach(EQPreset.allCases) { item in
                    Button(s[item.title]) { p.settings.bands = item.bands; p.eq = true }
                }
            } label: { Label(s[preset?.title ?? .eqCustom],systemImage:"slider.horizontal.3") }
            Picker(s[.equalizer],selection:$band) {
                ForEach(0..<5,id:\.self) { i in Text("0\(i+1)").tag(i) }
            }.pickerStyle(.segmented)
            Toggle(s[.eqBandEnabled],isOn:b.enabled)
            Picker(s[.eqShape],selection:b.shape) {
                ForEach(EQShape.allCases) { shape in Text(s[shape.title]).tag(shape) }
            }
            parameter(s[.eqFrequency],Binding(get:{EQBand.position(value.frequency)},set:{b.frequency.wrappedValue = EQBand.frequency(at:$0).rounded()}),0...1,s.number(value.frequency)+" Hz")
            parameter(s[.eqGain],b.gain,EQBand.gainRange,s.number(value.gain,digits:1)+" dB")
            parameter("Q",b.q,EQBand.qRange,s.number(value.q,digits:2))
            Text(s[.eqWidthHint]).font(.caption).foregroundStyle(.secondary)
        }
    }
}
