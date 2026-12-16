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

    init() {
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
    }

    var profile: VinylProfile { VinylProfile(rawValue: settings.profile) ?? .hiFi }

    func select(_ source: AudioSource) {
        guard source != selection else { return }
        selection = source
        defaults.set(source.id, forKey: "sourceID")
        defaults.set(source.name, forKey: "sourceName")
        if enabled { reconnect() }
    }

    func toggle() {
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
        guard enabled, !sampling else { return }
        sampling = true
        let selection = selection
        let settings = audibleSettings
        let generation = generation
        let checkRoute = now >= nextRouteCheck
        if checkRoute { nextRouteCheck = now.addingTimeInterval(1.5) }
        queue.async { [engine, weak self] in
            var result = engine.route == nil ? State.waiting : State.active
            do {
                if checkRoute {
                    if selection == .system || selection.pid != nil,
                       let route = try AudioRoute.resolve(selection) {
                        if engine.route != route { try engine.start(route, settings: settings) }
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
