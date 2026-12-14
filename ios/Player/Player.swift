import SwiftUI
import AVFoundation
#if os(iOS)
import MediaPlayer
#endif

final class Player: ObservableObject {
    private let audio = Audio()
    @Published var settings = VinylSettings.load(from: .standard) {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "vinylSettingsV2")
            configure()
        }
    }
    @Published var eq = !UserDefaults.standard.bool(forKey: "eqOff") {
        didSet { UserDefaults.standard.set(!eq, forKey: "eqOff"); configure() }
    }
    @Published var bypass = false { didSet { configure() } }
    @Published var state = Audio.State(playing: false, elapsed: 0, duration: 0, levels: [0,0,0,0])
    @Published var title = "Vinyl Tone"
    @Published var artist = ""
    @Published var error: String?
    @Published var cover: Image?
    @Published var queue: [URL] = []
    @Published private(set) var index = 0
    @Published var repeatQueue = false
    @Published var labelImage: CGImage?
    let meter = MeterDisplay()
    private var request = 0
    private var opened = false
    private var metadata: Task<Void,Never>?
    #if os(iOS)
    private var artwork: MPMediaItemArtwork?
    #endif

    init() {
        audio.update = { [weak self] state in
            DispatchQueue.main.async {
                guard let self, self.request == state.request else { return }
                self.meter.motion.advance(left: VinylLevel(rms:state.levels[2],peak:state.peaks[2]),
                                          right: VinylLevel(rms:state.levels[3],peak:state.peaks[3]), elapsed:0.1)
                if !state.playing { self.meter.motion = AmplifierMotion() }
                if state.finished && (self.index+1 < self.queue.count || (self.repeatQueue && !self.queue.isEmpty)) {
                    self.select((self.index+1)%self.queue.count)
                    return
                }
                let previous = self.state
                self.state = state
                if state.playing != previous.playing || abs(state.elapsed-previous.elapsed) > 0.4 || !state.playing {
                    self.publish()
                }
            }
        }
        audio.failure = { [weak self] message, request in
            DispatchQueue.main.async {
                guard self?.request == request else { return }
                self?.error = message
                self?.opened = false
            }
        }
        configure()
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.step(1) }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.step(-1) }
            return .success
        }
        center.playCommand.addTarget { [weak self] _ in self?.audio.play(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.audio.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.toggle() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(e.positionTime)
            return .success
        }
        let session = AVAudioSession.sharedInstance()
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] n in
            if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                self?.audio.pause()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] n in
            if n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                self?.audio.pause()
            }
        }
        #endif
    }

    private func configure() { audio.configure(settings, eq: eq, bypass: bypass) }
    func seek(_ time: Double) { audio.seek(time) }
    func toggle() {
        if !opened { open(nil) }
        else if state.playing { audio.pause() }
        else { audio.play() }
    }

    func step(_ delta: Int) {
        guard !queue.isEmpty else { return }
        select((index + delta + queue.count) % queue.count)
    }

    func select(_ i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        load(queue[i])
    }

    func enqueue(_ urls: [URL], append: Bool = false) {
        guard !urls.isEmpty else { return }
        if append && !queue.isEmpty { queue += urls; publish(); return }
        queue = urls
        select(0)
    }

    func open(_ url: URL?) {
        queue = url.map { [$0] } ?? []
        index = 0
        load(url)
    }

    private func load(_ url: URL?) {
        request += 1
        metadata?.cancel()
        artist = ""
        title = url?.deletingPathExtension().lastPathComponent ?? "Vinyl Tone · Demo"
        cover = nil
        opened = true
        labelImage = nil
        audio.open(url, request: request)
        #if os(iOS)
        artwork = nil
        guard let url else { return }
        metadata = Task { @MainActor in
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let asset = AVURLAsset(url: url)
            guard let entries = try? await asset.load(.commonMetadata) else { return }
            for entry in entries {
                if Task.isCancelled { return }
                if entry.commonKey == .commonKeyArtwork, let data = try? await entry.load(.dataValue),
                   let image = UIImage(data: data), let thumb = await image.byPreparingThumbnail(ofSize: CGSize(width: 768,height: 768)),
                   !Task.isCancelled {
                    cover = Image(uiImage: thumb)
                    labelImage = thumb.cgImage
                    artwork = MPMediaItemArtwork(boundsSize: thumb.size) { _ in thumb }
                } else if let text = try? await entry.load(.stringValue), !Task.isCancelled {
                    if entry.commonKey == .commonKeyArtist { artist = text }
                    if entry.commonKey == .commonKeyTitle { title = text }
                }
            }
            if !Task.isCancelled { publish() }
        }
        #endif
    }

    private func publish() {
        #if os(iOS)
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = queue.count > 1
        MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled = queue.count > 1
        guard state.duration > 0 else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String:Any] = [MPMediaItemPropertyTitle:title,
                                  MPMediaItemPropertyArtist:artist,
                                  MPMediaItemPropertyPlaybackDuration:state.duration,
                                  MPNowPlayingInfoPropertyElapsedPlaybackTime:state.elapsed,
                                  MPNowPlayingInfoPropertyPlaybackRate:state.playing ? 1.0 : 0.0]
        info[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #endif
    }
}

#if targetEnvironment(simulator) && DEBUG
extension Player {
    private func testTrack() throws -> URL {
        let url = URL.temporaryDirectory.appending(path:"mono-test.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
        let file = try AVAudioFile(forWriting:url,settings:format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:88200)!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) {
            buffer.floatChannelData![0][i] = 0.07 * sin(Float(i) * 0.13)
        }
        try file.write(from:buffer)
        return url
    }

    @MainActor
    func verifyPlayback() async {
        let marker = URL.documentsDirectory.appending(path:"playback-check")
        func record(_ result:String) { try? Data(result.utf8).write(to:marker,options:.atomic) }
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<100 {
                if condition() { return }
                try await Task.sleep(nanoseconds:50_000_000)
            }
            throw CocoaError(.fileReadUnknown)
        }
        var stage = "demo"
        do {
            open(nil)
            try await wait { self.state.elapsed > 0.25 && self.state.levels.allSatisfy { $0 > 0 && $0.isFinite } }
            stage = "mono"
            open(try testTrack())
            try await wait { self.state.duration == 2 && self.state.elapsed > 0.2 && self.state.levels[0] > 0 && self.state.levels[0] == self.state.levels[1] }
            stage = "pause"
            toggle()
            try await wait { !self.state.playing }
            stage = "seek"
            seek(1)
            try await wait { self.state.elapsed == 1 }
            bypass = true
            stage = "bypass"
            toggle()
            try await wait { self.state.playing && self.state.elapsed > 1.15 && self.state.levels[0] > 0 && self.state.levels[0] == self.state.levels[2] }
            stage = "end"
            try await wait { !self.state.playing && self.state.elapsed == 2 }
            bypass = false
            stage = "queue"
            let first = try testTrack()
            let second = URL.temporaryDirectory.appending(path:"second-test.caf")
            try Data(contentsOf:first).write(to:second)
            enqueue([first,second])
            try await wait { self.state.playing && self.state.elapsed > 0.1 }
            seek(1.7)
            try await wait { self.index == 1 && self.state.playing && self.state.elapsed < 1 }
            stage = "previous"
            step(-1)
            try await wait { self.index == 0 && self.title == "mono-test" && self.state.elapsed > 0.1 }
            stage = "repeat"
            repeatQueue = true
            select(1)
            seek(1.7)
            try await wait { self.index == 0 && self.state.playing && self.state.elapsed < 1 }
            repeatQueue = false
            open(nil)
            record("passed")
        } catch { record("failure at "+stage+" "+(self.error ?? error.localizedDescription)) }
    }
}
#endif

#if targetEnvironment(simulator) && DEBUG
extension Player {
    @MainActor
    func verifyEffect() async {
        let marker = URL.documentsDirectory.appending(path:"effect-check")
        func note(_ value:String) { try? Data(value.utf8).write(to:marker,options:.atomic) }
        func code(_ s:String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
        let desc = AudioComponentDescription(componentType:kAudioUnitType_Effect,
            componentSubType:code("VntE"),componentManufacturer:code("VnTl"),
            componentFlags:0,componentFlagsMask:0)
        do {
            note("discover")
            let node = try await AVAudioUnit.instantiate(with:desc,options:[])
            let au = node.auAudioUnit
            guard let tree = au.parameterTree, tree.allParameters.count == 31 else { note("missing parameters"); return }
            tree.parameter(withAddress:3)?.value = 3
            tree.parameter(withAddress:7)?.value = -6
            note("allocate")
            try au.allocateRenderResources()
            defer { au.deallocateRenderResources() }
            let format = au.outputBusses[0].format
            let output = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:512)!
            output.frameLength = 512
            var timestamp = AudioTimeStamp()
            timestamp.mFlags = .sampleTimeValid
            let render = au.renderBlock
            let input: AURenderPullInputBlock = { _,_,count,_,buffers in
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    guard let data = buffer.mData else { return kAudio_ParamError }
                    for i in 0..<Int(count) { data.assumingMemoryBound(to:Float.self)[i] = i%16 < 8 ? 0.125 : -0.125 }
                }
                return noErr
            }
            for bypass in [false,true] {
                au.shouldBypassEffect = bypass
                var flags = AudioUnitRenderActionFlags()
                let status = render(&flags,&timestamp,512,0,output.mutableAudioBufferList,input)
                guard status == noErr else { note("render error \(status)"); return }
                timestamp.mSampleTime += 512
                for ch in 0...1 {
                    let signal = UnsafeBufferPointer(start:output.floatChannelData![ch],count:512)
                    let dry = signal.enumerated().allSatisfy { $0.element == ($0.offset%16 < 8 ? 0.125 : -0.125) }
                    guard signal.allSatisfy({$0.isFinite}),signal.contains(where:{abs($0)>0.001}),dry == bypass else {
                        note("signal or bypass failure"); return
                    }
                }
            }
            note("passed")
        } catch { note("failed: "+String(describing:error)) }
    }
}
#endif
