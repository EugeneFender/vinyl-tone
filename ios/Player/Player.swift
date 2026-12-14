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
    private var opened = false
    private var metadata: Task<Void,Never>?
    #if os(iOS)
    private var artwork: MPMediaItemArtwork?
    #endif

    init() {
        audio.update = { [weak self] state in
            DispatchQueue.main.async {
                guard let self else { return }
                let previous = self.state
                self.state = state
                if state.playing != previous.playing || abs(state.elapsed-previous.elapsed) > 0.4 || !state.playing {
                    self.publish()
                }
            }
        }
        audio.failure = { [weak self] message in
            DispatchQueue.main.async { self?.error = message; self?.opened = false }
        }
        configure()
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()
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

    func open(_ url: URL?) {
        metadata?.cancel()
        artist = ""
        title = url?.deletingPathExtension().lastPathComponent ?? "Vinyl Tone · Demo"
        cover = nil
        opened = true
        audio.open(url)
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
            open(nil)
            record("passed")
        } catch { record("failure at "+stage+" "+(self.error ?? error.localizedDescription)) }
    }
}
#endif
