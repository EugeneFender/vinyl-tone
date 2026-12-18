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

    private func position() -> Double {
        let elapsed = p.state.elapsed + (p.state.playing ? max(0,ProcessInfo.processInfo.systemUptime-p.state.reported) : 0)
        let seconds = p.sideOffset + min(p.state.duration,elapsed)
        return min(1,seconds/max(0.001,p.sideDuration))
    }

    var body: some View {
        GeometryReader { geo in
            TurntableView(engaged:p.state.playing,skin:skin,
                          record:RecordView(skin:skin,artwork:p.labelImage,pressing:pressing),
                          strings:strings,animation:motion,showsDeck:true,
                          changePressing:{ pressing = $0 },
                          setPower:{ if p.state.playing != $0 { p.toggle() } },
                          playback:p.state.duration > 0 ? position : nil,
                          placeNeedle:p.state.duration > 0 ? p.cueSide : nil,sizeRatio:p.recordRatio, mountedID:p.systemAudio ? nil : p.edition?.id, side:p.sideIndex, empty:p.emptyDeck, eject:p.ejectRecord)
                .frame(width:305,height:286)
                .scaleEffect(geo.size.width/305,anchor:.topLeading)
        }
        .aspectRatio(305.0/286,contentMode:.fit)
        .onChange(of:p.disc.speed,initial:true){_,_ in motion.setSpeed(p.disc.turns)}
        .task(id:p.state.playing) { await motion.update(engaged:p.state.playing) }
    }
}
