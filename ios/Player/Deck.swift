import SwiftUI

struct Deck: View {
    let playing: Bool
    let cover: Image?
    let progress: Double
    let accent: Color
    let wood: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var start = Date()
    @State private var offset = 0.0
    @State private var pressing = 0
    private let finishes: [Color] = [Color(white: 0.09), .indigo, .teal, .red, .orange]

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let w = g.size.width
            let size = h * 0.88
            ZStack {
                LinearGradient(colors:[Color(white:0.27),Color(white:0.115)],startPoint:.topLeading,endPoint:.bottomTrailing)
                if wood { Image("walnut.jpg").resizable().scaledToFill().frame(width:w,height:h).clipped() }
                ForEach([0.05,0.95],id:\.self) { (x:Double) in
                    ForEach([0.08,0.92],id:\.self) { (y:Double) in
                        Circle().fill(.black.opacity(0.55)).frame(width:6).overlay(Rectangle().fill(.gray).frame(width:4,height:1)).position(x:x*w,y:y*h)
                    }
                }
                ZStack {
                    Circle().fill(.linearGradient(colors:[.white,.gray,.black,.gray],startPoint:.topLeading,endPoint:.bottomTrailing))
                        .shadow(color:.black.opacity(0.7),radius:5,y:5)
                    Circle().fill(finishes[pressing].gradient).padding(5)
                    Canvas { ctx, rect in
                        for i in 0..<42 {
                            let r = 7 + Double(i)*rect.width*0.0067
                            ctx.stroke(Path(ellipseIn:CGRect(origin:.zero,size:rect).insetBy(dx:r,dy:r)),with:.color(.black.opacity(0.55)),lineWidth:0.6)
                        }
                    }
                    Circle().fill(AngularGradient(colors:[.clear,.white.opacity(0.22),.clear,.black.opacity(0.58),.clear,.white.opacity(0.18),.clear,.black.opacity(0.45),.clear],center:.center)).padding(5)
                    TimelineView(.animation(minimumInterval:1.0/30,paused: !playing || reduced)) { time in
                        ZStack {
                            Circle().fill(accent)
                            if let cover { cover.resizable().scaledToFill() }
                            else { Text("V T").font(.system(size:size*0.067,weight:.black,design:.serif)).foregroundStyle(.black).offset(y:-size*0.065) }
                        }
                        .frame(width:size*0.32,height:size*0.32).clipShape(Circle())
                        .rotationEffect(.degrees(reduced ? 0 : offset + (playing ? time.date.timeIntervalSince(start)*200 : 0)))
                    }
                    Circle().fill(.linearGradient(colors:[.white,.gray,.black],startPoint:.topLeading,endPoint:.bottomTrailing)).frame(width:8)
                }
                .frame(width:size,height:size).contentShape(Circle())
                .onTapGesture { pressing = (pressing+1)%finishes.count }
                .position(x:w*0.383,y:h/2)
                Circle().fill(.black.gradient).frame(width:h*0.2).overlay(Circle().stroke(.gray,lineWidth:2)).position(x:w*0.84,y:h*0.2)
                ZStack(alignment:.top) {
                    Capsule().fill(.linearGradient(colors:[.gray,.white,.black],startPoint:.leading,endPoint:.trailing)).frame(width:h*0.033,height:h*0.7)
                    RoundedRectangle(cornerRadius:3).fill(.gray.gradient).frame(width:h*0.1,height:h*0.12)
                    RoundedRectangle(cornerRadius:2).fill(accent).frame(width:h*0.071,height:h*0.13).offset(y:h*0.62)
                }
                .rotationEffect(.degrees(playing ? 25+progress*19 : 0),anchor:UnitPoint(x:0.5,y:0.15))
                .shadow(radius:3,x:2,y:3).position(x:w*0.84,y:h*0.445)
                .animation(reduced ? nil : .easeInOut(duration:0.65),value:playing)
            }
            .clipShape(RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(.white.opacity(0.16)))
        }
        .aspectRatio(1.45,contentMode:.fit)
        .onChange(of:playing) { _, on in
            if on { start = Date() }
            else { offset = (offset+Date().timeIntervalSince(start)*200).truncatingRemainder(dividingBy:360) }
        }
    }
}
