import AVFoundation
import UniformTypeIdentifiers
import MediaPlayer
import AppKit
import SwiftUI

enum VinylProfile: Int32, CaseIterable, Identifiable {
    case hiFi, warm, vintage

    var id: Int32 { rawValue }
    var title: TextKey {
        switch self {
        case .hiFi: .hiFi
        case .warm: .warm
        case .vintage: .vintage
        }
    }

    var detail: TextKey {
        switch self {
        case .hiFi: .hiFiDetail
        case .warm: .warmDetail
        case .vintage: .vintageDetail
        }
    }
}

@MainActor
final class Player: ObservableObject {
    enum State: Equatable {
        case off, connecting, waiting, active, failed(RouteError)
    }

    @Published private(set) var state = State.off
    @Published private(set) var enabled = false
    @Published private(set) var hasSignal = false
    let meter = MeterDisplay()
    @Published private(set) var sampleRate = 48_000.0
    @Published private(set) var sources: [AudioSource] = [.system]
    @Published private(set) var selection: AudioSource = .system
    @Published var settings = VinylSettings() {
        didSet {
            saveSettings()
            configureSound()
        }
    }

    @Published var equalizerOn = true {
        didSet {
            defaults.set(equalizerOn, forKey: "equalizerOn")
            configureSound()
        }
    }
    private var audibleSettings: VinylSettings {
        var result = settings
        if !equalizerOn {
            for index in result.bands.indices { result.bands[index].enabled = false }
        }
        return result
    }
    private func configureSound() {
        if local { files.configure(settings,eq:equalizerOn,bypass:!enabled); return }
        let snapshot = audibleSettings
        queue.async { [engine] in engine.configure(snapshot) }
    }

    private let engine = AudioEngine()
    private let queue = DispatchQueue(label: "com.vinyltone.audio", qos: .userInitiated)
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var sampling = false
    private var generation = 0
    private var nextRefresh = Date.distantPast
    private var nextRouteCheck = Date.distantPast

    enum ImportKind { case tracks, folder, playlist }
    private let files = Audio()
    private var fileRequest = 0
    private var metadata: Task<Void,Never>?
    private var importTask: Task<Void,Never>?
    private var remoteTargets: [(MPRemoteCommand,Any)] = []
    private var library: MusicBatch?
    @Published private(set) var tracks: [URL] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var song = ""
    @Published private(set) var cover: CGImage?
    @Published private(set) var scanning = false
    @Published var notice: String?
    let shelf = Shelf()
    @Published var disc = DiscSetup.load() {
        didSet {
            if edition == nil && !loadingRecord {
                UserDefaults.standard.set(try? JSONEncoder().encode(disc),forKey:"disc.setup")
            }
            if local { syncGroove() }
            else { queue.async { [engine, disc] in engine.configureDisc(disc) } }
        }
    }
    private var loadingRecord=false
    private var listened=0.0
    private var session=UUID()
    private var sessionStart:Date?
    private var trackingRequest:Int?
    private func checkpoint(_ total:Double, force:Bool=false) {
        guard trackingRequest==fileRequest, let record=edition else {return}
        let delta=total-listened
        guard delta>0, force || delta>=10 else {return}
        let current=shelf.history.heard(record,side:sideIndex,track:record.side(sideIndex).lowerBound+index,
                                        session:session,since:sessionStart ?? Date(),seconds:delta)
        listened=total
        if disc.wear != current {disc.wear=current}
    }
    func flushListening() {
        if trackingRequest==fileRequest { checkpoint(files.listeningTime(request:fileRequest),force:true) }
        shelf.history.flush()
    }
    private func endListening() {
        guard trackingRequest==fileRequest else {return}
        checkpoint(files.listeningTime(request:fileRequest),force:true)
        trackingRequest=nil
    }
    func setWear(_ value:Double) {
        if let record=edition {
            if trackingRequest==fileRequest { checkpoint(files.listeningTime(request:fileRequest),force:true) }
            shelf.history.setWear(value,record:record,side:sideIndex)
        }
        disc.wear=value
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
        stopFiles()
        emptyDeck = true
    }
    @Published var sideIndex = 0
    @Published var awaitingFlip = false
    var sideOffset: Double {
        guard let edition else { return 0 }
        return edition.durations[edition.side(sideIndex)].prefix(index).reduce(0,+)
    }
    var sideDuration: Double {
        guard let edition else { return fileDuration }
        return edition.durations[edition.side(sideIndex)].reduce(0,+)
    }
    func syncGroove() {
        files.locate(disc,offset:sideOffset,duration:edition == nil ? 0 : sideDuration)
    }
    func play(_ record:Edition, side n:Int, track:Int = 0) {
        let side = record.side(n)
        guard !side.isEmpty else { return }

        endListening()
        sideIndex = n
        settings = record.sound
        equalizerOn = record.eq
        var setup=record.setup
        setup.wear=shelf.history.wear(record,side:n)
        loadingRecord=true
        disc=setup
        loadingRecord=false
        replace(Array(record.files[side]),edition:record,at:track)
    }
    var nextSide:Int { edition?.sides.first(where:{$0>sideIndex}) ?? 0 }
    var flipText:String { Cut.letter(sideIndex)+" → "+Cut.letter(nextSide) }
    func flip() {
        guard var record = edition, record.sides.count > 1 else { return }
        let baseline=record.setup.wear
        record.setup = disc
        record.setup.wear=baseline
        record.sound = settings
        record.eq = equalizerOn
        play(record,side:nextSide)
    }
    func cueSide(_ fraction:Double) {
        awaitingFlip=false
        var time = min(1,max(0,fraction)) * sideDuration
        if let edition {
            for (i,duration) in edition.durations[edition.side(sideIndex)].enumerated() {
                if time < duration || i == tracks.count-1 {
                    if i != index { chooseTrack(i) }
                    files.seek(time)
                    return
                }
                time -= duration
            }
        } else { files.seek(time) }
    }
    private var fileDuration=0.0
    private var elapsed=0.0
    private var measured=0.0
    func stylus() -> Double {
        let t = sideOffset + min(fileDuration,elapsed + (playing ? max(0,ProcessInfo.processInfo.systemUptime-measured):0))
        return min(1,t/max(0.001,sideDuration))
    }
    var local: Bool { !tracks.isEmpty }

    func choose(_ kind: ImportKind, strings: AppStrings) {
        guard !scanning else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = kind == .folder
        panel.canChooseFiles = kind != .folder
        panel.allowsMultipleSelection = kind == .tracks
        panel.title = strings[.openMusic]
        if kind == .tracks { panel.allowedContentTypes = [.audio] }
        if kind == .playlist { panel.allowedContentTypes = MusicBatch.playlists.compactMap { UTType(filenameExtension:$0) } }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if kind == .tracks && !MusicBatch.playlists.contains(url.pathExtension.lowercased()) {
            replace(panel.urls)
            return
        }
        scanning = true
        let folder = kind == .folder ? url : url.deletingLastPathComponent()
        importTask = Task {
            defer { scanning = false }
            do {
                let result = try await Task.detached(priority:.userInitiated) {
                    try MusicBatch.scan(folder:folder,playlist:kind == .folder ? nil : url)
                }.value
                guard !Task.isCancelled else { return }
                guard !result.urls.isEmpty else { notice = strings[.emptySongs]; return }
                replace(result.urls,batch:result)
                if result.skipped > 0 { notice = strings[.skippedSongs]+" · "+String(result.skipped) }
            } catch { notice = error.localizedDescription }
        }
    }

    func replace(_ urls:[URL], batch:MusicBatch? = nil, edition:Edition? = nil, at:Int = 0) {
        guard !urls.isEmpty else { return }
        endListening()
        if edition==nil && self.edition != nil {disc=DiscSetup.load()}
        generation += 1
        queue.sync { [engine] in engine.stop() }
        library = batch
        if !local {
            enabled = true
            installCommands()
        }
        self.edition=edition
        tracks = urls
        configureSound()
        chooseTrack(min(max(0,at),urls.count-1))
    }

    func chooseTrack(_ n:Int) {
        guard tracks.indices.contains(n) else { return }
        endListening()
        index = n
        elapsed=0;fileDuration=0;awaitingFlip=false
        syncGroove()
        fileRequest += 1
        trackingRequest=edition == nil ? nil : fileRequest
        listened=0;session=UUID();sessionStart=nil
        let url = tracks[n]
        song = String(url.deletingPathExtension().lastPathComponent.dropFirst(edition == nil ? 0 : 4))
        state = enabled ? .active : .off
        resetMeters()
        cover = nil
        rememberDeck()
        files.open(url,request:fileRequest,autoplay: !restoringDeck)
        metadata?.cancel()
        metadata = Task {
            if let artwork=edition?.artwork, let src=CGImageSourceCreateWithURL(artwork as CFURL,nil) {
                cover=CGImageSourceCreateImageAtIndex(src,0,nil)
            }
            let asset = AVURLAsset(url:url)
            guard let entries = try? await asset.load(.commonMetadata) else { return }
            for item in entries {
                if item.commonKey == .commonKeyTitle, let title = try? await item.load(.stringValue),
                   !Task.isCancelled { song = title }
                if item.commonKey == .commonKeyArtwork, let data = try? await item.load(.dataValue),
                   !Task.isCancelled, let src = CGImageSourceCreateWithData(data as CFData,nil) {
                    cover = CGImageSourceCreateThumbnailAtIndex(src,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceThumbnailMaxPixelSize:768] as CFDictionary)
                }
            }
            if !Task.isCancelled { publishTrack() }
        }
    }

    func command(_ command:MediaCommand) {
        switch command {
        case .toggle: if awaitingFlip { flip() } else if playing { files.pause() } else { files.play() }
        case .previous: chooseTrack(index-1)
        case .next: chooseTrack(index+1)
        }
    }

    func stopFiles() {
        importTask?.cancel()
        guard local else { return }
        endListening()
        if edition != nil {disc=DiscSetup.load()}
        fileRequest += 1
        metadata?.cancel()
        defaults.removeObject(forKey:"deck.selection")
        edition=nil; awaitingFlip=false
        files.close()
        tracks = []
        library = nil
        cover = nil
        playing = false
        enabled = false
        state = .off
        resetMeters()
        for (command,token) in remoteTargets { command.removeTarget(token) }
        remoteTargets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func installCommands() {
        let center = MPRemoteCommandCenter.shared()
        func add(_ command:MPRemoteCommand, _ action:@escaping @MainActor (Player)->Void) {
            let token = command.addTarget { [weak self] _ in
                Task { @MainActor in if let self, self.local { action(self) } }
                return .success
            }
            remoteTargets.append((command,token))
        }
        add(center.togglePlayPauseCommand) { $0.command(.toggle) }
        add(center.playCommand) { $0.files.play() }
        add(center.pauseCommand) { $0.files.pause() }
        add(center.nextTrackCommand) { $0.command(.next) }
        add(center.previousTrackCommand) { $0.command(.previous) }
    }

    private func publishTrack() {
        guard local else { return }
        let center = MPRemoteCommandCenter.shared()
        center.previousTrackCommand.isEnabled = index > 0
        center.nextTrackCommand.isEnabled = index+1 < tracks.count
        var info:[String:Any] = [MPMediaItemPropertyTitle:song,MPNowPlayingInfoPropertyPlaybackQueueIndex:index,
            MPNowPlayingInfoPropertyPlaybackQueueCount:tracks.count]
        if let cover {
            let image = NSImage(cgImage:cover,size:.zero)
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize:image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }

    private func receive(_ value:Audio.State) {
        guard local, fileRequest == value.request else { return }
        if sessionStart==nil && value.playing {sessionStart=Date()}
        checkpoint(value.heard,force:!value.playing || value.finished)
        if value.finished {session=UUID();sessionStart=nil}
        if value.finished && index+1 < tracks.count { chooseTrack(index+1); return }
        fileDuration=value.duration
        elapsed=value.elapsed
        measured=ProcessInfo.processInfo.systemUptime
        if value.finished, let edition, edition.sides.last != sideIndex { awaitingFlip=true }
        let changed = playing != value.playing
        if changed { playing = value.playing }
        if changed || value.elapsed == 0 { publishTrack() }
        if sampleRate != value.sampleRate { sampleRate = value.sampleRate }
        func level(_ i:Int) -> VinylLevel { VinylLevel(rms:value.levels[i],peak:value.peaks[i]) }
        if playing {
            meter.update(VinylMeters(inputLeft:level(0),inputRight:level(1),outputLeft:level(2),outputRight:level(3)))
            if hasSignal != meter.hasInput { hasSignal = meter.hasInput }
        } else { resetMeters() }
    }

    init() {
        files.update = { [weak self] value in
            DispatchQueue.main.async { self?.receive(value) }
        }
        files.failure = { [weak self] message,request in
            DispatchQueue.main.async {
                guard let self, self.fileRequest == request else { return }
                if self.index+1 < self.tracks.count { self.chooseTrack(self.index+1) }
                else { self.notice = message; self.stopFiles() }
            }
        }
        refreshSources()
        if let id = defaults.string(forKey: "sourceID"), id != AudioSource.system.id {
            selection = sources.first { $0.id == id } ??
                AudioSource(id: id, name: defaults.string(forKey: "sourceName") ?? "",
                            pid: nil, bundleID: nil, path: nil)
        }
        settings = VinylSettings.load(from: defaults)
        equalizerOn = defaults.object(forKey: "equalizerOn") as? Bool ?? true
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        restoreDeck()
    }

    var profile: VinylProfile { VinylProfile(rawValue: settings.profile) ?? .hiFi }

    func select(_ source: AudioSource) {
        let resume = local && enabled
        stopFiles()
        guard source != selection || resume else { return }
        if resume { enabled = true }
        selection = source
        defaults.set(source.id, forKey: "sourceID")
        defaults.set(source.name, forKey: "sourceName")
        if enabled { reconnect() }
    }

    func toggle() {
        emptyDeck = false
        if local {
            enabled.toggle()
            state = enabled ? .active : .off
            configureSound()
            return
        }
        if enabled {
            generation += 1
            enabled = false
            state = .off
            resetMeters()
            queue.async { [engine] in engine.stop() }
        } else {
            enabled = true
            reconnect()
        }
    }

    var eqPreset: EQPreset? { EQPreset.allCases.first { $0.bands == settings.bands } }

    func useEqualizerPreset(_ preset: EQPreset) {
        settings.bands = preset.bands
        if !equalizerOn { equalizerOn = true }
    }

    func resetEqualizer() { useEqualizerPreset(.flat) }

    func openAudioPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: "vinylSettingsV2")
        }
    }

    private func refreshSources() {
        let applications = NSWorkspace.shared.runningApplications.compactMap { app -> AudioSource? in
            guard app.activationPolicy == .regular, !app.isTerminated,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  let name = app.localizedName, let url = app.bundleURL else { return nil }
            let path = url.resolvingSymlinksInPath().path
            return AudioSource(id: app.bundleIdentifier ?? path, name: name,
                               pid: app.processIdentifier, bundleID: app.bundleIdentifier, path: path)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var seen = Set<String>()
        let updated = [.system] + applications.filter { seen.insert($0.id).inserted }
        if sources != updated { sources = updated }
        if let current = updated.first(where: { $0.id == selection.id }) {
            if selection != current { selection = current }
        } else if selection.pid != nil {
            selection = AudioSource(id: selection.id, name: selection.name, pid: nil,
                                    bundleID: selection.bundleID, path: selection.path)
        }
    }

    private func resetMeters() {
        meter.reset()
        if hasSignal { hasSignal = false }
    }

    private func reconnect() {
        generation += 1
        state = .connecting
        resetMeters()
        nextRouteCheck = .distantPast
        queue.async { [engine] in engine.stop() }
        tick()
    }

    private func tick() {
        let now = Date()
        if now >= nextRefresh {
            refreshSources()
            nextRefresh = now.addingTimeInterval(2)
        }
        guard !local, enabled, !sampling else { return }
        sampling = true
        let selection = selection
        let settings = audibleSettings
        let disc = disc
        let generation = generation
        let checkRoute = now >= nextRouteCheck
        if checkRoute { nextRouteCheck = now.addingTimeInterval(1.5) }
        queue.async { [engine, weak self] in
            var result = engine.route == nil ? State.waiting : State.active
            do {
                if checkRoute {
                    if selection == .system || selection.pid != nil,
                       let route = try AudioRoute.resolve(selection) {
                        if engine.route != route { try engine.start(route, settings: settings, disc: disc) }
                        result = .active
                    } else {
                        engine.stop()
                        result = .waiting
                    }
                }
            } catch {
                engine.stop()
                result = .failed(error as? RouteError ?? RouteError(.connectionFailed))
            }
            let signal = engine.meters
            let status = result
            let rate = engine.route?.rate
            DispatchQueue.main.async {
                guard let self else { return }
                self.sampling = false
                guard self.generation == generation else { return }
                if case .failed = status {
                    self.enabled = false
                    self.resetMeters()
                }
                if self.state != status { self.state = status }
                if let rate, self.sampleRate != rate { self.sampleRate = rate }
                guard status == .active else { self.resetMeters(); return }
                self.meter.update(signal)
                let active = self.meter.hasInput
                if active != self.hasSignal { self.hasSignal = active }
            }
        }
    }
}
