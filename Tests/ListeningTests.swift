import AVFoundation
import Foundation

enum ListeningTests {
    static func clocks() {
        for (mode,rpm) in [100.0/3,45,78].enumerated() {
            let turns=DiscSetup(speed:mode).turns
            var motor=TurntableMotion()
            motor.setSpeed(turns,at:0)
            motor.setEngaged(true,at:0)
            let begin=TurntableMotion.transitionDuration
            var previous=motor.frame(at:begin).angle
            var angle=0.0, time=0.0, i=0
            while time<60 {
                let dt=min(60-time,[1.0/120,1.0/60,0.041,0.076][i%4])
                time+=dt; i+=1
                let next=motor.frame(at:begin+time).angle
                let delta=(next-previous).remainder(dividingBy:360)
                precondition(abs(delta-dt*rpm*6)<1e-8)
                angle+=delta
                previous=next
            }
            precondition(abs(angle/360-rpm)<1e-8)
            motor.setSpeed(1.3,at:begin+60)
            precondition(abs(motor.frame(at:begin+60).angle-previous)<1e-8)
            var peak=0.0, last=0.0
            for j in 0...3500 {
                let sample=CleaningCycle(time:Double(j)/1000,reduced:false,turns:turns).swept
                peak=max(peak,(sample-last)*60000)
                precondition(sample>=last && peak<=rpm+1e-7)
                last=sample
            }
            precondition(last==1 && abs(peak-rpm)<1e-6)
            print("60 s video clock",angle/360,"rpm, period",1/turns,"s, brush peak",peak)
        }
    }

    @MainActor static func run(_ directory:URL) async throws {
        clocks()
        let source=directory.appending(path:"test.caf")
        let fmt=AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        do {
            var settings=fmt.settings
            settings[AVLinearPCMIsNonInterleaved]=false
            let file=try AVAudioFile(forWriting:source,settings:settings)
            let pcm=AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:48000)!
            pcm.frameLength=48000
            for c in 0..<2 {for i in 0..<48000 {pcm.floatChannelData![c][i]=0.01*sin(Float(i)/7)}}
            try file.write(from:pcm)
        }
        var record=try await Shelf.make(Array(repeating:source,count:4),name:"Test",artist:"Test",
            pressing:"black",setup:DiscSetup(),sound:VinylSettings(),eq:true)
        defer {try? FileManager.default.removeItem(at:record.directory)}
        record.cut=Cut(kind:.album,inches:12,ends:[1,2,3,4])
        try record.save()
        let p=Player()
        func wait(_ name:String,_ condition:()->Bool) async throws {
            for _ in 0..<300 {
                if condition() {return}
                try await Task.sleep(for:.milliseconds(20))
            }
            fatalError("timeout: "+name)
        }
        let history=p.shelf.history
        precondition(history.summary(record)?.plays==0 && history.summary(record)?.wear==0)
        p.play(record,side:0)
        try await wait("A") {p.awaitingFlip}
        precondition(abs(p.disc.wear-0.005)<1e-8)
        p.flip()
        try await wait("B") {p.awaitingFlip}
        precondition(abs(p.disc.wear-0.01)<1e-8)
        p.flip()
        try await wait("C") {p.playing}
        precondition(p.disc.wear==0)
        try await Task.sleep(for:.milliseconds(180))
        p.command(.toggle)
        try await wait("pause") {!p.playing}
        let partial=history.log(record).entries.last!.seconds
        p.cueSide(0.85)
        try await Task.sleep(for:.milliseconds(300))
        p.flushListening()
        precondition(history.log(record).entries.last!.seconds==partial)
        p.command(.toggle)
        try await wait("after seek") {p.awaitingFlip}
        let log=history.log(record)
        precondition(log.entries.count==3 && abs(log.entries[2].seconds-partial-0.15)<0.001)
        precondition(abs(p.disc.wear-log.entries[2].seconds/200)<1e-8)
        p.setWear(0)
        p.stopFiles()
        p.flushListening()
        let disk=ListeningHistory()
        precondition(disk.log(record).entries.count==3 && disk.wear(record,side:2)==0)
        precondition(abs(disk.wear(record,side:0)-0.01)<1e-8)
        let summary=disk.summary(record)!
        precondition(summary.plays==3 && abs(summary.wear-0.005)<1e-8)
        let single=Edition(id:UUID(),album:"Legacy",artist:"Test",tracks:record.tracks,
                           durations:record.durations,pressing:"black",setup:DiscSetup(wear:0.28),
                           sound:record.sound,eq:true)
        precondition(disk.summary(single)?.plays==0 && disk.summary(single)?.wear==0.28)
        print("Shelf summaries passed: new, legacy, partial play and cleaned double LP")
        print("Separate A/B and C/D wear, partial play, pause, seek, cleaning, history reload passed")
    }
}
