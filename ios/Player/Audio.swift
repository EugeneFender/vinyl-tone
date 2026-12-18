import AVFoundation

// File I/O, rendering and graph changes share one queue, never the mixer callback.
final class Audio {
    private let queue = DispatchQueue(label: "app.vinyltone.render", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var surface: Surface?
    private var file: AVAudioFile?
    private var format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    private var dsp: OpaquePointer?
    private var generation = 0
    private var request = 0
    private var cursor: Int64 = 0
    private var length: Int64 = 0
    private var playing = false
    private var scopedURL: URL?
    private var settings = VinylSettings()
    private var disc = DiscSetup.load()
    private var sideOffset = 0.0
    private var sideDuration = 0.0
    private var bypass = false
    private var eq = true
    private var pending = 0
    private var origin: Int64 = 0
    private var lastReport: Int64 = 0

    // Count frames consumed by the player, never the queued buffers or the seek distance.
    private var heardFrames:Int64=0
    private var accounted:Int64=0
    private func account(_ frame:Int64) {
        if frame>accounted { heardFrames += frame-accounted; accounted=frame }
    }
    func listeningTime(request:Int) -> Double {
        queue.sync {
            guard request==self.request else {return 0}
            if playing { account(position) }
            return Double(heardFrames)/format.sampleRate
        }
    }

    struct State {
        var heard:Double=0
        let playing: Bool
        var reported = ProcessInfo.processInfo.systemUptime
        let elapsed, duration: Double
        let levels: [Float]
        var sampleRate: Double = 48000
        var peaks: [Float] = [0,0,0,0]
        var finished = false
        var request = 0
    }
    var update: ((State) -> Void)?
    var failure: ((String, Int) -> Void)?

    init() {
        engine.attach(node)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-verifyPlayback") { engine.mainMixerNode.outputVolume = 0 }
        #endif
    }

    deinit {
        engine.stop()
        if let dsp { vinyl_destroy(dsp) }
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    func configure(_ value: VinylSettings, eq: Bool, bypass: Bool) {
        queue.async {
            self.settings = value
            self.eq = eq
            self.bypass = bypass
            self.configureDSP()
        }
    }

    func locate(_ disc:DiscSetup, offset:Double, duration:Double) {
        queue.async {
            self.disc = disc
            self.sideOffset = offset
            self.sideDuration = duration
            self.setGroove()
        }
    }

    private func setGroove() {
        guard let dsp, surface == nil else { return }
        let rate = format.sampleRate
        vinyl_locate(dsp, UInt32(disc.speed), UInt32(disc.pickup), Float(disc.wear), disc.stamp,
                     sideOffset + Double(cursor)/rate, sideDuration > 0 ? sideDuration : Double(length)/rate)
    }

    private func configureDSP() {
        guard let dsp else { return }
        let bands = eq ? settings.bands.map(\.parameters) : []
        vinyl_configure(dsp, settings.profile, Float(settings.amount), surface == nil ? Float(settings.noise) : 0,
                        bands, bands.count, settings.tube.signalPath, Float(settings.tube.drive))
    }

    private func perform(_ action: @escaping (Audio) throws -> Void) {
        queue.async {
            do { try action(self) }
            catch {
                self.stopGraph()
                self.releaseSession()
                self.report()
                self.failure?(error.localizedDescription, self.request)
            }
        }
    }

    func open(_ url: URL?, request: Int, autoplay: Bool = true, external: Bool = false) {
        perform { audio in
            audio.heardFrames=0;audio.accounted=0
            audio.request = request
            audio.stopGraph()
            audio.file = nil
            audio.scopedURL?.stopAccessingSecurityScopedResource()
            audio.scopedURL = nil
            audio.length = 0
            audio.origin = 0
            if external {
                audio.surface = Surface()
            } else if let url {
                if url.startAccessingSecurityScopedResource() { audio.scopedURL = url }
                let f = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
                guard (1...2).contains(f.processingFormat.channelCount), f.length > 0,
                      (16000...192000).contains(f.processingFormat.sampleRate) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                audio.file = f
                audio.length = f.length
            } else {
                audio.length = 48000 * 32
            }
            audio.format = AVAudioFormat(standardFormatWithSampleRate: audio.file?.processingFormat.sampleRate ?? 48000, channels: 2)!
            audio.engine.disconnectNodeOutput(audio.node)
            audio.engine.connect(audio.node, to: audio.engine.mainMixerNode, format: audio.format)
            if autoplay { try audio.start(at: 0) } else { audio.report() }
        }
    }

    func close() {
        queue.async {
            self.stopGraph()
            self.file = nil
            self.length = 0
            self.scopedURL?.stopAccessingSecurityScopedResource()
            self.scopedURL = nil
            self.releaseSession()
        }
    }

    private func stopGraph() {
        surface = nil
        generation += 1
        playing = false
        node.stop()
        engine.stop()
        pending = 0
        if let dsp { vinyl_destroy(dsp); self.dsp = nil }
    }

    private func releaseSession() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private var position: Int64 {
        guard playing, let time = node.lastRenderTime, let stamp = node.playerTime(forNodeTime: time) else { return origin }
        return min(length, origin + max(0, stamp.sampleTime))
    }

    func pause() {
        perform { audio in
            guard audio.playing else { return }
            audio.origin = audio.position
            audio.account(audio.origin)
            audio.stopGraph()
            audio.releaseSession()
            audio.report()
        }
    }

    func play() {
        perform { a in
            guard !a.playing, a.length > 0 else { return }
            try a.start(at: a.origin >= a.length ? 0 : a.origin)
        }
    }

    func seek(_ seconds: Double) {
        perform { a in
            guard a.length > 0, seconds.isFinite else { return }
            let frame = Int64(min(Double(a.length-1), max(0, seconds*a.format.sampleRate)))
            if a.playing { a.account(a.position);a.stopGraph(); try a.start(at: frame) }
            else { a.origin = frame; a.report() }
        }
    }

    private func start(at frame: Int64) throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        var mix = surface != nil
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-verifyPlayback") { mix = true }
        #endif
        try session.setCategory(.playback, mode: .default, options: mix ? [.mixWithOthers] : [])
        try session.setActive(true)
        #endif
        cursor = frame
        origin = frame
        accounted = frame
        lastReport = frame
        file?.framePosition = frame
        dsp = vinyl_create(format.sampleRate)
        guard dsp != nil else { throw CocoaError(.fileReadUnknown) }
        configureDSP()
        setGroove()
        try engine.start()
        for _ in 0..<5 { try schedule() }
        guard pending > 0 else { throw CocoaError(.fileReadCorruptFile) }
        node.play()
        playing = true
        report()
    }

    private func schedule() throws {
        guard surface != nil || cursor < length, let dsp else { return }
        let capacity = AVAudioFrameCount(surface != nil ? 1200 : min(length-cursor, Int64(format.sampleRate/40)))
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity),
              let channels = out.floatChannelData else { throw CocoaError(.fileReadUnknown) }
        if let file {
            let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity)!
            try file.read(into: input, frameCount: capacity)
            guard input.frameLength > 0 else { length = cursor; return }
            out.frameLength = input.frameLength
            for ch in 0..<2 {
                channels[ch].update(from: input.floatChannelData![min(ch,Int(input.format.channelCount)-1)], count: Int(input.frameLength))
            }
        } else {
            out.frameLength = capacity
            if surface == nil { Self.demo(channels, start: Int(cursor), frames: Int(capacity)) }
        }
        let n = Int(out.frameLength)
        var stereo = [Float](repeating: 0, count: n*2)
        if surface != nil {
            surface?.render(&stereo, noise: Float(settings.noise), amount: Float(settings.amount),
                            profile: settings.profile, tube: settings.tube.signalPath, drive: Float(settings.tube.drive))
        } else {
            for i in 0..<n { stereo[i*2] = channels[0][i]; stereo[i*2+1] = channels[1][i] }
        }
        vinyl_process_stereo(dsp, &stereo, out.frameLength)
        if surface != nil || !bypass {
            for i in 0..<n { channels[0][i] = stereo[2*i]; channels[1][i] = stereo[2*i+1] }
        }
        cursor += Int64(n)
        let token = generation
        pending += 1
        // Only wait for the output device on the last buffer. Bluetooth
        // latency must not delay refilling the software queue.
        node.scheduleBuffer(out, completionCallbackType: surface == nil && cursor >= length ? .dataPlayedBack : .dataRendered) { [weak self] _ in
            self?.perform { a in
                guard a.generation == token else { return }
                a.pending -= 1
                try a.schedule()
                if a.pending == 0 {
                    a.origin = a.length
                    a.stopGraph()
                    a.releaseSession()
                    a.report(finished: true)
                } else if a.cursor-a.lastReport >= Int64(a.format.sampleRate/10) {
                    a.report()
                }
            }
        }
    }

    private func report(finished: Bool = false) {
        lastReport = cursor
        var levels = [Float](repeating: 0, count: 4)
        var peaks = levels
        if let dsp {
            let m = vinyl_read_meters(dsp)
            levels = [m.inputLeft.rms,m.inputRight.rms,m.outputLeft.rms,m.outputRight.rms]
            peaks = [m.inputLeft.peak,m.inputRight.peak,m.outputLeft.peak,m.outputRight.peak]
            if bypass { peaks[2] = peaks[0]; peaks[3] = peaks[1]; levels[2] = levels[0]; levels[3] = levels[1] }
        }
        let frame=position
        if playing || finished {account(frame)}
        update?(State(heard:Double(heardFrames)/format.sampleRate, playing: playing, elapsed: Double(frame)/format.sampleRate,
                      duration: Double(length)/format.sampleRate, levels: levels, sampleRate: format.sampleRate, peaks: peaks, finished: finished, request: request))
    }

    static func demo(_ samples: UnsafePointer<UnsafeMutablePointer<Float>>, start: Int, frames: Int) {
        let notes = [220.0,329.63,440,523.25,392,293.66,261.63,164.81]
        for i in 0..<frames {
            let step = (start+i)/24000 % notes.count
            let t = Double((start+i)%24000)/48000
            let phase = 2 * Double.pi * notes[step] * t
            let env = min(1,t*160,(0.5-t)*50)*exp(-5*t)
            let tone = (sin(phase)+0.37*sin(2*phase)+0.15*sin(5*phase))*env
            let low = 0.15*sin(phase*0.25)*env
            samples[0][i] = Float(tone*0.23+low)
            samples[1][i] = Float(tone*0.18+low)
        }
    }
}
