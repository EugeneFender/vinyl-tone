import AVFoundation
import AppKit

@main
struct LocalPlaybackTest {
    @MainActor static func main() async throws {
        let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let p = Player()
        for (n,rate) in [44100.0,48000.0].enumerated() {
            let format = AVAudioFormat(standardFormatWithSampleRate:rate,channels:1)!
            let file = try AVAudioFile(forWriting:dir.appendingPathComponent(String(n)+".caf"),settings:format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(rate))!
            buffer.frameLength = buffer.frameCapacity
            for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][i] = 0.01*sin(Float(i)*0.04) }
            try file.write(from:buffer)
        }
        func wait(_ stage:String, _ condition:()->Bool) async throws {
            for _ in 0..<150 {
                if condition() { return }
                try await Task.sleep(nanoseconds:40_000_000)
            }
            print("Failed at",stage,p.notice ?? "timeout")
            throw CocoaError(.fileReadUnknown)
        }
        let library = try MusicBatch.scan(folder:dir)
        p.replace(library.urls,batch:library)
        try await wait("signal") { p.playing && p.hasSignal && p.sampleRate == 44100 }
        p.command(.toggle)
        try await wait("pause") { !p.playing }
        p.command(.toggle)
        try await wait("next") { p.index == 1 && p.sampleRate == 48000 && p.hasSignal }
        p.command(.previous)
        try await wait("previous") { p.index == 0 && p.sampleRate == 44100 && p.hasSignal }
        p.toggle()
        precondition(!p.enabled && p.local)
        p.command(.next)
        try await wait("bypass") { p.index == 1 && p.sampleRate == 48000 && p.hasSignal }
        try await wait("end") { !p.playing }
        p.stopFiles()
        precondition(!p.local && !p.enabled)
        try await ListeningTests.run(dir)
        print("macOS queue, meters, pause, sample rate transition and bypass passed")
    }
}
