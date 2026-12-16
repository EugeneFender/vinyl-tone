import AVFoundation
import SwiftUI

// Standalone simulator fixture. Never reads Vinyl Tone data or account credentials.
@main
struct NetworkDSP: App {
    var body: some Scene {
        WindowGroup { Text("Network DSP test").task { await run() } }
    }

    func run() async {
        let marker = URL.documentsDirectory.appending(path:"results")
        var report = ""
        guard let port = CommandLine.arguments.dropFirst().first.flatMap(Int.init) else { return }
        for ext in CommandLine.arguments.dropFirst(2) {
            do {
                let url = URL(string:"http://127.0.0.1:\(port)/tone.\(ext)")!
                let stats = try await Self.check(url)
                report += "\(ext) \(stats)\n"
            } catch { report += "\(ext) failed \(error)\n" }
            try? Data(report.utf8).write(to: marker,options:.atomic)
        }
    }

    static func check(_ url: URL) async throws -> String {
        // AVAssetReader rejects remote URLs. Test a bounded prefix with
        // AVAudioFile, the same Float32 decoder used by the local player.
        var request = URLRequest(url:url)
        let partial = url.pathExtension != "m4a"
        if partial { request.setValue("bytes=0-98303",forHTTPHeaderField:"Range") }
        let (data, response) = try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == (partial ? 206 : 200),
              partial ? data.count == 98304 : data.count > 98304 else {
            throw CocoaError(.fileReadUnknown)
        }
        let local = URL.temporaryDirectory.appending(path:url.lastPathComponent)
        try data.write(to:local)
        defer { try? FileManager.default.removeItem(at:local) }
        let file = try AVAudioFile(forReading:local,commonFormat:.pcmFormatFloat32,interleaved:false)
        let format = file.processingFormat
        guard format.sampleRate == 48000, format.channelCount == 2,
              let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:1200) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard let vinyl = vinyl_create(48000), let tube = vinyl_create(48000) else {
            throw CocoaError(.fileReadUnknown)
        }
        defer { vinyl_destroy(vinyl); vinyl_destroy(tube) }
        vinyl_configure(vinyl,1,0.8,0,nil,0,0,0)
        vinyl_configure(tube,1,0.8,0,nil,0,1,0.75)
        var frames = 0, input = 0.0, color = 0.0, warmth = 0.0
        while frames < 48000 {
            try file.read(into:buffer,frameCount:1200)
            let n = Int(buffer.frameLength)
            guard n > 0, let pcm = buffer.floatChannelData else { break }
            var dry = [Float](repeating:0,count:n * 2)
            for i in 0..<n {
                dry[2*i] = pcm[0][i]
                dry[2*i+1] = pcm[1][i]
            }
            var a = dry, b = dry
            vinyl_process_stereo(vinyl,&a,UInt32(n))
            vinyl_process_stereo(tube,&b,UInt32(n))
            for i in dry.indices {
                input += Double(dry[i] * dry[i])
                color += Double((a[i]-dry[i]) * (a[i]-dry[i]))
                warmth += Double((b[i]-a[i]) * (b[i]-a[i]))
            }
            frames += n
        }
        let rms = [input,color,warmth].map { sqrt($0 / Double(2*max(frames,1))) }
        guard frames >= 48000, rms.allSatisfy({ $0.isFinite && $0 > 0.00001 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return "passed bytes=\(data.count) frames=\(frames) RMS(input,vinyl delta,tube delta)=\(rms)"
    }
}
