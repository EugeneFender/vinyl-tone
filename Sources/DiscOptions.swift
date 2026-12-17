import SwiftUI

struct DiscOptions: View {
    @ObservedObject var p: Player
    let t: Copy
    let pressing: Pressing
    let skin: StudioSkin
    let artwork: CGImage?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var saveError: String?
    @State private var cleaning = false
    @State private var elapsed = 0.0
    private var palette: StudioPalette { skin.palette }
    private var surface: String { t("Surface wear","Износ пластинки","Desgaste del disco","唱片磨损") }
    private var clean: String { t("Clean record","Очистить пластинку","Limpiar disco","清洁唱片") }
    private var washed: String { t("Record clean","Пластинка чистая","Disco limpio","唱片已清洁") }
    private var cycle: CleaningCycle { CleaningCycle(time:elapsed, reduced:reduced, turns:p.disc.turns) }
    private var wear: Double { p.disc.wear * (1-cycle.swept) }
    private var pickupDetail: String {
        switch p.disc.pickup {
        case 1: t("Softer high frequencies.","Мягче звучат высокие частоты.","Agudos más suaves.","高频更柔和。")
        case 2: t("Wider stereo separation.","Более чёткое разделение каналов.","Mayor separación estéreo.","声道分离度更高。")
        default: t("No cartridge coloration.","Без окраски звукоснимателя.","Sin coloración de la cápsula.","不添加唱头音染。")
        }
    }

    var body: some View {
        VStack(spacing: 22) {
            HStack {
                Text(t.deck).font(.system(size:24,weight:.medium,design:.serif))
                Spacer()
                Button(t("Done","Готово","Listo","完成")) { dismiss() }
                    .buttonStyle(.plain).foregroundStyle(palette.accent).font(.body.weight(.semibold))
                    .keyboardShortcut(.defaultAction)
            }
            HStack(spacing: 32) {
                VStack(spacing: 23) {
                    CleaningDisc(skin:skin,pressing:pressing,artwork:artwork,wear:p.disc.wear,cycle:cycle)
                        .frame(width:246,height:246)
                    cleanButton
                }.frame(width:262)
                VStack(alignment:.leading,spacing: 20) {
                    wearControl
                    rule
                    VStack(alignment:.leading,spacing:8) {
                        heading(t("Speed","Скорость","Velocidad","转速"))
                        segments(DiscSetup.speeds.map { $0+" RPM" },selection:$p.disc.speed)
                            .help(t("The pitch stays the same.","Тональность записи сохраняется.","El tono no cambia.","音高保持不变。"))
                    }
                    rule
                    VStack(alignment:.leading,spacing:8) {
                        heading(t("Cartridge","Звукосниматель","Cápsula","唱头"))
                        segments([t("Flat","Нейтральный","Neutra","中性"),"MM","MC"],selection:$p.disc.pickup)
                        Text(pickupDetail).font(.callout).foregroundStyle(palette.secondary).lineLimit(1).minimumScaleFactor(0.85)
                    }
                }.disabled(cleaning)
            }
            if var record=p.edition {
                rule
                Button {
                    record.sound=p.settings; record.eq=p.equalizerOn
                    let baseline=record.setup.wear
                    record.setup=p.disc; record.setup.wear=baseline; record.pressing=pressing.rawValue
                    p.shelf.failure=nil
                    p.shelf.update(record)
                    if let failure=p.shelf.failure { saveError=failure; p.shelf.failure=nil }
                    else { p.edition=record; dismiss() }
                } label: {
                    Label(t("Save sound and finish for this record","Запомнить звук и цвет пластинки","Guardar sonido y acabado","保存声音和唱片外观"),systemImage:"bookmark")
                }.buttonStyle(.plain).foregroundStyle(palette.accent).disabled(cleaning)
            }
        }
        .padding(.horizontal,30).padding(.vertical,26)
        .frame(width:680)
        .fixedSize(horizontal:false,vertical:true)
        .background(palette.panel.ignoresSafeArea())
        .foregroundStyle(palette.text).tint(palette.accent)
        .preferredColorScheme(palette.scheme)
        .alert("Vinyl Tone",isPresented:Binding(get:{saveError != nil},set:{ if !$0 {saveError=nil} })) {
            Button("OK") {}
        } message: {Text(saveError ?? "")}
        .onExitCommand { dismiss() }
        .task(id:cleaning) {
            guard cleaning else { return }
            let start=ProcessInfo.processInfo.systemUptime
            let duration=cycle.duration
            while elapsed<duration {
                do { try await Task.sleep(for:.milliseconds(16)) } catch {return}
                elapsed=min(duration,ProcessInfo.processInfo.systemUptime-start)
            }
            finish()
        }
        .onDisappear { if cleaning {finish()} }
    }

    private func finish() {
        // A single change avoids re-seeking the local renderer on every animation frame.
        p.setWear(0)
        elapsed=0
        cleaning=false
    }
    private var rule: some View { Rectangle().fill(palette.border).frame(height:1) }
    private func heading(_ text:String) -> some View {
        Text(text).font(.system(size:14,weight:.semibold))
    }
    private var wearControl: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(alignment:.firstTextBaseline) {
                heading(surface).help(t.wearHint)
                Spacer()
                Text(wear,format:.percent.precision(.fractionLength(0...1)))
                    .font(.system(size:23,weight:.medium,design:.rounded)).monospacedDigit()
                    .foregroundStyle(palette.accent)
            }
            WearSlider(value:Binding(get:{wear},set:{p.setWear($0)}),palette:palette,label:surface)
            HStack {
                Text(t("New","Новая","Nuevo","全新"))
                Spacer()
                Text(t("Worn","Изношенная","Gastado","磨损"))
            }.foregroundStyle(palette.secondary).font(.caption)
        }
    }

    private func segments(_ titles:[String],selection:Binding<Int>) -> some View {
        HStack(spacing:2) {
            ForEach(titles.indices,id:\.self) { index in
                let selected=selection.wrappedValue==index
                Button {selection.wrappedValue=index} label:{
                    Text(titles[index]).lineLimit(1).minimumScaleFactor(0.85)
                        .font(.system(size:12,weight:.medium))
                        .foregroundStyle(selected ? palette.text:palette.secondary)
                        .frame(maxWidth:.infinity,minHeight:29)
                        .background(selected ? palette.panel:Color.clear,in:RoundedRectangle(cornerRadius:7))
                        .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(selected ? palette.accent.opacity(0.55):.clear))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
            }
        }.padding(3).background(palette.inset,in:RoundedRectangle(cornerRadius:10))
    }

    private var cleanButton: some View {
        let done = p.disc.wear == 0
        let text = cleaning ? t("Cleaning…","Очистка…","Limpiando…","清洁中…") : done ? washed : clean
        return Button {cleaning=true} label:{
            Label(text,systemImage:cleaning ? "sparkles" : done ? "checkmark" : "paintbrush")
                .font(.system(size:13,weight:.semibold))
                .foregroundStyle(done ? palette.secondary:palette.onButton)
                .frame(width:222,height:36)
                .background(done ? palette.inset:palette.button,in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(cleaning || done)
    }
}

private struct WearSlider: View {
    @Binding var value: Double
    let palette: StudioPalette
    let label: String
    @FocusState private var focused:Bool

    var body:some View {
        GeometryReader { proxy in
            let travel=max(1,proxy.size.width-18)
            let x=travel*value
            ZStack(alignment:.leading) {
                Capsule().fill(palette.secondary.opacity(0.24)).frame(height:5)
                Capsule().fill(palette.accent).frame(width:x+9,height:5)
                ForEach(1...3,id:\.self) { i in
                    Circle().fill(palette.background.opacity(0.55)).frame(width:2,height:2)
                        .offset(x:8+travel*CGFloat(i)/4)
                }
                Circle().fill(palette.text).frame(width:16,height:16)
                    .overlay(Circle().stroke(palette.background.opacity(0.18)))
                    .shadow(color:.black.opacity(0.22),radius:3,y:1)
                    .offset(x:x+1)
            }.frame(maxHeight:.infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { event in
                focused=true
                let percent=(event.location.x-9)*100/travel
                value=min(100,max(0,percent.rounded()))/100
            })
        }
        .frame(height:22)
        .focusable().focused($focused)
        .onKeyPress(.leftArrow){value=max(0,value-0.01);return .handled}
        .onKeyPress(.rightArrow){value=min(1,value+0.01);return .handled}
        .accessibilityRepresentation {
            Slider(value:$value,in:0...1,step:0.01){ Text(label) }
        }
    }
}

struct CleaningCycle {
    let turns:Double
    private let ramp=0.16
    // The two linear ramps together consume one ramp interval at full speed.
    private var pass:Double { 1/(turns*(1-ramp)) }
    var duration:Double {reduced ? 0.35 : 0.42+pass+0.45}
    init(time:Double,reduced:Bool,turns:Double) {
        self.time=time;self.reduced=reduced;self.turns=turns
    }
    let time:Double
    let reduced:Bool
    private func ease(_ x:Double) -> Double {
        let v=min(1,max(0,x))
        return v*v*(3-2*v)
    }
    var contact:Double { reduced ? 0 : ease(time/0.42)*(1-ease((time-0.42-pass)/0.45)) }
    // One full pass under the brush, with a short acceleration and coast.
    var swept:Double {
        if reduced {return ease(time/0.35)}
        let t=min(1,max(0,(time-0.42)/pass))
        if t<ramp {return t*t/(2*ramp*(1-ramp))}
        if t>1-ramp {return 1-(1-t)*(1-t)/(2*ramp*(1-ramp))}
        return (t-ramp/2)/(1-ramp)
    }
}

struct CleaningDisc: View {
    let skin:StudioSkin
    let pressing:Pressing
    let artwork:CGImage?
    let wear:Double
    let cycle:CleaningCycle
    private let bearing = -37.0
    var body:some View {
        ZStack {
            RecordView(skin:skin,artwork:artwork,pressing:pressing)
                .rotationEffect(.degrees(cycle.reduced ? 0 : cycle.swept*360))
                .shadow(color:.black.opacity(0.32),radius:10,y:7)
            RecordLight(skin:skin)
            dust
            if cycle.contact>0 {
                CarbonBrush()
                    .frame(width:98,height:27)
                    .shadow(color:.black.opacity(0.8),radius:2+6*(1-cycle.contact),x:1,y:3+6*(1-cycle.contact))
                    .offset(x:80+44*(1-cycle.contact),y:-10-16*(1-cycle.contact))
                    .rotationEffect(.degrees(bearing))
                    .opacity(cycle.contact)
            }
        }.accessibilityHidden(true)
    }
    private var dust:some View {
        Canvas { context,size in
            context.translateBy(x:size.width/2,y:size.height/2)
            // Stable polar coordinates make every speck follow its own groove until contact.
            var seed:UInt32=0x5126abcd
            func sample() -> Double {
                seed=1664525 &* seed &+ 1013904223
                return Double(seed)/4294967296
            }
            let count=Int(ceil(wear*190))
            for i in 0..<count {
                let distance=sample()
                let radius=sqrt(1681.0+sample()*11315.0)
                if !cycle.reduced && distance<=cycle.swept {continue}
                let turn=(cycle.reduced ? 0 : cycle.swept)-distance
                let angle=bearing * .pi/180+2 * .pi*turn
                let x=cos(angle)*radius, y=sin(angle)*radius
                let alpha=(0.35+Double(i%7)*0.07)*(cycle.reduced ? 1-cycle.swept:1)
                let d=i%9==0 ? 1.9 : 1.1
                let rect=CGRect(x:x,y:y,width:d,height:d)
                context.fill(Path(ellipseIn:rect.offsetBy(dx:0.45,dy:0.6)),with:.color(.black.opacity(alpha)))
                context.fill(Path(ellipseIn:rect),with:.color(.white.opacity(alpha)))
                if i%13==2 {
                    var fiber=Path()
                    fiber.move(to:rect.origin)
                    fiber.addQuadCurve(to:CGPoint(x:x+5*cos(angle),y:y+5*sin(angle)),
                        control:CGPoint(x:x+2*cos(angle)-sin(angle),y:y+2*sin(angle)+cos(angle)))
                    context.stroke(fiber,with:.color(.white.opacity(alpha*0.65)),lineWidth:0.65)
                }
            }
        }
    }
}

private struct CarbonBrush: View {
    var body:some View {
        Canvas { ctx,size in
            for i in 0..<180 {
                let x=4+Double(i)*0.5
                let h=23+Double((i*11)%7)*0.5
                var hair=Path()
                hair.move(to:CGPoint(x:x,y:14))
                hair.addLine(to:CGPoint(x:x-0.6,y:h))
                ctx.stroke(hair,with:.color(Color(white:0.13+Double(i%9)*0.042)),lineWidth:0.55)
            }
            let bar=Path(roundedRect:CGRect(x:0,y:0,width:size.width,height:19),cornerRadius:4)
            let colors=[0x77746f,0xf4ede0,0xaaa79f,0x848178,0x393833].map{Color(rgb:UInt32($0))}
            ctx.fill(bar,with:.linearGradient(Gradient(colors:colors),startPoint:.zero,endPoint:CGPoint(x:0,y:19)))
            ctx.stroke(bar,with:.color(.black.opacity(0.75)),lineWidth:0.7)
            let grip=Path(roundedRect:CGRect(x:11,y:3,width:76,height:12),cornerRadius:3)
            ctx.fill(grip,with:.color(Color(white:0.115)))
            for i in 0..<33 {
                let x=Double(i)*2+17
                ctx.fill(Path(CGRect(x:x,y:5,width:0.75,height:8)),with:.color(.white.opacity(0.19)))
            }
        }
    }
}
