import SwiftUI

final class MeterDisplay {
    var motion = AmplifierMotion()
}

struct Deck: View {
    @ObservedObject var p: Player
    let skin: StudioSkin
    let strings: AppStrings
    @Binding var pressing: Pressing
    @StateObject private var motion = TurntableAnimation()

    var body: some View {
        GeometryReader { geo in
            TurntableView(engaged:p.state.playing,skin:skin,
                          record:RecordView(skin:skin,artwork:p.labelImage,pressing:pressing),
                          strings:strings,animation:motion,showsDeck:true,
                          changePressing:{ pressing = $0 },
                          setPower:{ if p.state.playing != $0 { p.toggle() } })
                .frame(width:305,height:286)
                .scaleEffect(geo.size.width/305,anchor:.topLeading)
        }
        .aspectRatio(305.0/286,contentMode:.fit)
        .task(id:p.state.playing) { await motion.update(engaged:p.state.playing) }
    }
}
