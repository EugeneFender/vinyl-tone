import SwiftUI
import AVFoundation
#if os(iOS)
import MediaPlayer
#endif

final class Player: ObservableObject {
    private let audio = Audio()
    let shelf = Shelf()
    @Published var disc = DiscSetup.load() {
        didSet {
            if edition == nil {UserDefaults.standard.set(try? JSONEncoder().encode(disc),forKey:"disc.setup")}
            syncGroove()
        }
    }
    @Published var edition: Edition?
    @Published var emptyDeck = UserDefaults.standard.bool(forKey:"deck.empty") {
        didSet { UserDefaults.standard.set(emptyDeck,forKey:"deck.empty") }
    }
    private var restoringDeck = false
    private func rememberDeck() {
        let store = UserDefaults.standard
        emptyDeck = false
        guard let edition else { store.removeObject(forKey:"deck.selection"); return }
        store.set([edition.id.uuidString,String(sideIndex),String(index)],forKey:"deck.selection")
    }
    private func restoreDeck() {
        guard !emptyDeck, let saved = UserDefaults.standard.stringArray(forKey:"deck.selection"),
              saved.count == 3, let record = shelf.records.first(where:{$0.id.uuidString == saved[0]}),
              let side = Int(saved[1]), record.sides.contains(side), let track = Int(saved[2]),
              record.side(side).count > track, track >= 0,
              FileManager.default.fileExists(atPath:record.files[record.side(side).lowerBound+track].path) else { return }
        restoringDeck = true
        defer { restoringDeck = false }
        play(record,side:side,track:track)
    }
    func ejectRecord() {
        guard edition != nil else { return }
        clearQueue()
        emptyDeck = true
    }
    private var listened=0.0
    private var session=UUID()
    private var sessionStart:Date?
    private var trackingRequest:Int?
    private func checkpoint(_ total:Double, force:Bool=false) {
        guard trackingRequest==request, let record=edition else {return}
        let delta=total-listened
        guard delta>0, force || delta>=10 else {return}
        let current=shelf.history.heard(record,side:sideIndex,track:record.side(sideIndex).lowerBound+index,
                                        session:session,since:sessionStart ?? Date(),seconds:delta)
        listened=total
        if disc.wear != current {disc.wear=current}
    }
    func flushListening() {
        if trackingRequest==request { checkpoint(audio.listeningTime(request:request),force:true) }
        shelf.history.flush()
    }
    private func endListening() {
        guard trackingRequest==request else {return}
        checkpoint(audio.listeningTime(request:request),force:true)
        trackingRequest=nil
    }
    func setWear(_ value:Double) {
        if let record=edition {
            if trackingRequest==request { checkpoint(audio.listeningTime(request:request),force:true) }
            shelf.history.setWear(value,record:record,side:sideIndex)
        }
        disc.wear=value
    }

    @Published var sideIndex = 0
    var recordRatio:Double {systemAudio ? 1:Double(edition?.layout.inches ?? 12)/12}
    var nextSide:Int {edition?.sides.first(where:{$0>sideIndex}) ?? 0}
    @Published var awaitingFlip = false
    var sideOffset: Double {
        guard let edition else { return 0 }
        return edition.durations[edition.side(sideIndex)].prefix(index).reduce(0,+)
    }
    var sideDuration: Double {
        guard let edition else { return state.duration }
        return edition.durations[edition.side(sideIndex)].reduce(0,+)
    }
    func syncGroove() {
        audio.locate(disc,offset:sideOffset,duration:edition == nil ? 0 : sideDuration)
    }
    func play(_ record:Edition, side n:Int, track:Int = 0) {
        let side = record.side(n)
        guard !side.isEmpty else { return }
        importRevision += 1
        libraries.removeAll()
        endListening()
        edition = record
        sideIndex = n
        settings = record.sound
        eq = record.eq
        var setup=record.setup
        setup.wear=shelf.history.wear(record,side:n)
        disc=setup
        queue = Array(record.files[side])
        select(min(max(track,0),queue.count-1))
    }
    func flip() {
        guard var record = edition, record.sides.count>1 else { return }
        let base=record.setup.wear
        record.setup = disc; record.setup.wear=base
        record.sound = settings
        record.eq = eq
        play(record,side:nextSide)
    }
    func cueSide(_ fraction:Double) {
        var time = min(1,max(0,fraction)) * sideDuration
        if let edition {
            for (i,duration) in edition.durations[edition.side(sideIndex)].enumerated() {
                if time < duration || i == queue.count-1 {
                    if i != index { select(i) }
                    seek(time)
                    return
                }
                time -= duration
            }
        } else { seek(time) }
    }
    @Published var settings = VinylSettings.load(from: .standard) {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "vinylSettingsV2")
            configure()
        }
    }
    @Published var eq = !UserDefaults.standard.bool(forKey: "eqOff") {
        didSet { UserDefaults.standard.set(!eq, forKey: "eqOff"); configure() }
    }
    @Published private(set) var systemAudio = true
    @Published var bypass = true {
        didSet {
            configure()
            if systemAudio && oldValue != bypass { monitorMusic() }
        }
    }
    private var monitor: Timer?
    private var renderingSurface = false
    private var detectedMusic = false
    #if DEBUG
    private var testMusic: Bool?
    #endif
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
    private var importRevision = 0
    private var libraries: [MusicBatch] = []
    @Published private(set) var scanning = false
    private var request = 0
    private var opened = false
    private var metadata: Task<Void,Never>?
    #if os(iOS)
    private var artwork: MPMediaItemArtwork?
    @Published private(set) var musicAccess = MPMediaLibrary.authorizationStatus()
    private lazy var music = MusicTransport { [weak self] playing in
        guard let self, self.systemAudio else { return }
        self.applePlaying = playing
    }
    @Published private(set) var applePlaying: Bool?
    func sendApple(_ command: MusicCommand) {
        guard systemAudio, applePlaying != nil else { return }
        music.send(command)
    }

    func refreshMusic() {
        musicAccess = MPMediaLibrary.authorizationStatus()
        guard systemAudio else { return }
        if musicAccess == .authorized { music.start() }
        else {
            music.stop()
            applePlaying = nil
        }
    }

    func requestMusic() {
        switch MPMediaLibrary.authorizationStatus() {
        case .notDetermined:
            MPMediaLibrary.requestAuthorization { [weak self] _ in
                DispatchQueue.main.async { self?.refreshMusic() }
            }
        case .denied:
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        default: refreshMusic()
        }
    }
    #endif

    init() {
        audio.update = { [weak self] state in
            DispatchQueue.main.async {
                guard let self, self.request == state.request else { return }
                if self.sessionStart==nil && state.playing {self.sessionStart=Date()}
                self.checkpoint(state.heard,force:!state.playing || state.finished)
                if state.finished {self.session=UUID();self.sessionStart=nil}
                self.meter.motion.advance(left: VinylLevel(rms:state.levels[2],peak:state.peaks[2]),
                                          right: VinylLevel(rms:state.levels[3],peak:state.peaks[3]), elapsed:0.1)
                if !state.playing { self.meter.motion = AmplifierMotion() }
                if state.finished && (self.index+1 < self.queue.count || (self.repeatQueue && !self.queue.isEmpty)) {
                    self.select((self.index+1)%self.queue.count)
                    return
                }
                if state.finished, let record = self.edition, record.sides.last != self.sideIndex, record.sides.count>1 {
                    self.awaitingFlip = true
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
                guard let self else { return }
                self.error = message
                if self.systemAudio { self.bypass = true; return }
                self.opened = false
                if self.index + 1 < self.queue.count { self.select(self.index + 1) }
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
        setTransport(false)
        let session = AVAudioSession.sharedInstance()
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] n in
            if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                self?.interrupt()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] n in
            if n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                self?.interrupt()
            }
        }
        #endif
        restoreDeck()
    }

    deinit { monitor?.invalidate() }

    private func interrupt() {
        if systemAudio { bypass = true }
        else { audio.pause() }
    }

    private func setTransport(_ enabled: Bool) {
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
                        center.changePlaybackPositionCommand] { command.isEnabled = enabled }
        center.nextTrackCommand.isEnabled = enabled && queue.count > 1
        center.previousTrackCommand.isEnabled = enabled && queue.count > 1
        #endif
    }

    private func monitorMusic() {
        detectedMusic = false
        monitor?.invalidate()
        monitor = nil
        if !bypass {
            monitor = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
                self?.syncMusic()
            }
        }
        syncMusic()
    }

    private func syncMusic() {
        guard systemAudio else { return }
        var active = false
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        active = !bypass && (session.isOtherAudioPlaying || session.secondaryAudioShouldBeSilencedHint)
        #endif
        #if DEBUG
        active = testMusic ?? active
        #endif
        // Some sources never advertise a session. Honour manual power until
        // iOS has actually identified another player during this run.
        if active { detectedMusic = true }
        let desired = !bypass && (active || !detectedMusic)
        guard desired != renderingSurface else { return }
        renderingSurface = desired
        request += 1
        if desired { audio.open(nil, request: request, external: true) }
        else {
            audio.close()
            resetDisplay()
        }
    }

    private func resetDisplay() {
        state = Audio.State(playing:false,elapsed:0,duration:0,levels:[0,0,0,0])
        meter.motion = AmplifierMotion()
    }

    func useSystem() {
        importRevision += 1
        guard !systemAudio else { return }
        endListening()
        request += 1
        metadata?.cancel()
        audio.close()
        opened = false
        UserDefaults.standard.removeObject(forKey:"deck.selection")
        systemAudio = true
        setTransport(false)
        #if os(iOS)
        artwork = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #endif
        title = "Vinyl Tone"
        artist = ""
        cover = nil
        labelImage = nil
        resetDisplay()
        refreshMusic()
        monitorMusic()
    }

    private func configure() { audio.configure(settings, eq: eq, bypass: bypass) }
    func seek(_ time: Double) { audio.seek(time) }
    func toggle() {
        if systemAudio { emptyDeck = false; bypass.toggle(); return }
        if awaitingFlip { flip(); return }
        if !opened { if queue.isEmpty { open(nil) } else { select(index) } }
        else if state.playing { audio.pause() }
        else { audio.play() }
    }

    func step(_ delta: Int) {
        guard !queue.isEmpty else { return }
        select((index + delta + queue.count) % queue.count)
    }

    func select(_ i: Int) {
        guard queue.indices.contains(i) else { return }
        endListening()
        index = i
        load(queue[i])
    }

    @MainActor
    func importFolder(_ folder: URL, playlist: URL?, append: Bool, strings: AppStrings) async {
        guard !scanning else { return }
        scanning = true
        let before = importRevision
        defer { scanning = false }
        do {
            let batch = try await Task.detached(priority:.userInitiated) {
                try MusicBatch.scan(folder:folder,playlist:playlist)
            }.value
            guard importRevision == before else { return }
            guard !batch.urls.isEmpty else { error = strings[.emptySongs]; return }
            enqueue(batch.urls,append:append,batch:batch)
            if batch.skipped > 0 { error = strings[.skippedSongs] + " · " + String(batch.skipped) }
        } catch { self.error = error.localizedDescription }
    }

    func clearQueue() {
        if !systemAudio {
            bypass = true
            useSystem()
        }
        importRevision += 1
        endListening()
        if edition != nil {disc=DiscSetup.load()}
        edition = nil
        awaitingFlip = false
        UserDefaults.standard.removeObject(forKey:"deck.selection")
        queue = []
        libraries.removeAll()
        index = 0
    }

    func enqueue(_ urls: [URL], append: Bool = false, batch: MusicBatch? = nil) {
        guard !urls.isEmpty else { return }
        importRevision += 1
        endListening()
        if edition != nil {disc=DiscSetup.load()}
        edition = nil
        awaitingFlip = false
        syncGroove()
        if !append { libraries.removeAll() }
        if let batch { libraries.append(batch) }
        if append && !queue.isEmpty { queue += urls; publish(); return }
        queue = urls
        select(0)
    }

    func open(_ url: URL?) {
        importRevision += 1
        libraries.removeAll()
        endListening()
        if edition != nil {disc=DiscSetup.load()}
        edition = nil
        queue = url.map { [$0] } ?? []
        index = 0
        load(url)
    }

    private func load(_ url: URL?) {
        awaitingFlip = false
        syncGroove()
        if systemAudio {
            monitor?.invalidate()
            monitor = nil
            renderingSurface = false
            music.stop()
            applePlaying = nil
            systemAudio = false
            bypass = false
            setTransport(true)
        }
        resetDisplay()
        request += 1
        trackingRequest=edition==nil ? nil:request
        listened=0;session=UUID();sessionStart=nil
        metadata?.cancel()
        artist = ""
        title = url?.deletingPathExtension().lastPathComponent ?? "Vinyl Tone · Demo"
        if edition != nil { title = String(title.dropFirst(4)) }
        cover = nil
        opened = true
        labelImage = nil
        rememberDeck()
        audio.open(url, request: request, autoplay: !restoringDeck)
        if let artworkURL = edition?.artwork, let image = UIImage(contentsOfFile:artworkURL.path) {
            cover = Image(uiImage:image)
            labelImage = image.cgImage
        }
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
        guard !systemAudio else { return }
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

#if DEBUG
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
        var stage = "external"
        record("running")
        do {
            testMusic = false
            bypass = false
            try await wait { self.state.playing }
            testMusic = true
            syncMusic()
            try await wait { self.state.playing && self.state.duration == 0 }
            guard AVAudioSession.sharedInstance().categoryOptions.contains(.mixWithOthers),
                  !MPRemoteCommandCenter.shared().playCommand.isEnabled else { throw CocoaError(.fileReadUnknown) }
            testMusic = false
            try await wait { !self.state.playing }
            testMusic = true
            try await wait { self.state.playing }
            bypass = true
            try await wait { !self.state.playing }
            stage = "demo"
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
            let mix = URL.temporaryDirectory.appending(path:"test.m3u8")
            try Data("#EXTM3U\nmono-test.caf\nmissing.caf\nsecond-test.caf".utf8).write(to:mix)
            let batch = try MusicBatch.scan(folder:first.deletingLastPathComponent(),playlist:mix)
            guard batch.urls.map(\.lastPathComponent) == [first.lastPathComponent,second.lastPathComponent],
                  batch.skipped == 1 else { throw CocoaError(.fileReadCorruptFile) }
            enqueue(batch.urls,batch:batch)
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
            clearQueue()
            guard queue.isEmpty && !state.playing else { throw CocoaError(.fileReadUnknown) }
            let root = URL.temporaryDirectory.appending(path:UUID().uuidString)
            let album = root.appending(path:"Album")
            try FileManager.default.createDirectory(at:album,withIntermediateDirectories:true)
            defer { try? FileManager.default.removeItem(at:root) }
            for name in ["10.caf","2.caf"] {
                try FileManager.default.copyItem(at:first,to:album.appending(path:name))
            }
            stage = "folder"
            await importFolder(root,playlist:nil,append:false,strings:AppStrings(.system))
            try await wait { self.queue.map(\.lastPathComponent) == ["2.caf","10.caf"] && self.state.elapsed > 0.1 }
            for ext in ["m3u","m3u8","pls"] {
                stage = ext
                let url = root.appending(path:"mix." + ext)
                let body = ext == "pls" ? "[playlist]\nFile2=Album/2.caf\nFile1=Album/10.caf" : "#EXTM3U\nAlbum/10.caf\nAlbum/2.caf"
                try Data(body.utf8).write(to:url)
                await importFolder(root,playlist:url,append:false,strings:AppStrings(.system))
                try await wait { self.title == "10" && self.state.elapsed > 0.1 }
                seek(1.7)
                try await wait { self.title == "2" && self.state.playing }
            }
            stage = "append"
            await importFolder(root,playlist:nil,append:true,strings:AppStrings(.system))
            guard queue.count == 4 && index == 1 else { throw CocoaError(.fileReadUnknown) }
            useSystem()
            try await wait { self.state.playing && self.state.duration == 0 }
            select(2)
            try await wait { self.state.elapsed > 0.1 && self.index == 2 }
            clearQueue()
            let savedDisc = disc
            defer { disc = savedDisc }
            stage = "record shelf"
            let editionTest = try await Shelf.make([first,second,first,second],name:"Test",artist:"Demo",
                pressing:"jade",setup:DiscSetup(speed:1,pickup:2,wear:0.3),sound:settings,eq:eq)
            defer { try? FileManager.default.removeItem(at:editionTest.directory) }
            guard editionTest.side(0).count == 2, Shelf().records.contains(where:{$0.id==editionTest.id && $0.setup.speed==1}) else {
                throw CocoaError(.fileReadUnknown)
            }
            play(editionTest,side:0)
            try await wait { self.state.playing && self.index == 0 }
            stage = "cue side"
            cueSide(0.86)
            try await wait { self.index == 1 && self.state.elapsed > 1.35 }
            try await wait { self.awaitingFlip && !self.state.playing }
            stage = "flip"
            flip()
            try await wait { self.sideIndex==1 && self.index == 0 && self.state.playing }
            stage = "restore paused side"
            shelf.records = Shelf().records
            let snapshot = UserDefaults.standard.object(forKey:"deck.selection")
            clearQueue()
            UserDefaults.standard.set(snapshot,forKey:"deck.selection")
            restoreDeck()
            try await wait { self.sideIndex==1 && self.state.duration>0 && !self.state.playing }
            guard edition?.id==editionTest.id && index==0 else {throw CocoaError(.fileReadUnknown)}
            stage = "remove without deleting"
            ejectRecord()
            restoreDeck()
            guard edition==nil && emptyDeck && Shelf().records.contains(where:{$0.id==editionTest.id}) else {throw CocoaError(.fileReadUnknown)}
            shelf.history.flush()
            guard !ListeningHistory().log(editionTest).entries.isEmpty else {throw CocoaError(.fileReadUnknown)}
            stage = "external privacy"
            guard systemAudio, artist.isEmpty, cover == nil, labelImage == nil else {
                throw CocoaError(.fileReadUnknown)
            }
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
