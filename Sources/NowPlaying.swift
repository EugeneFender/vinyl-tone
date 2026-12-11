import AppKit
import CoreServices
import SwiftUI

enum MediaApp: String, CaseIterable, Identifiable, Sendable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"
    case yandex = "ru.yandex.desktop.music"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .music: "Apple Music"
        case .spotify: "Spotify"
        case .yandex: "Яндекс Музыка"
        }
    }
    var eventClass: OSType { fourCC(self == .music ? "hook" : "spfy") }
}

enum MediaCommand: String, Sendable {
    case previous = "Prev"
    case toggle = "PlPs"
    case next = "Next"
}

struct NowPlayingTrack: Equatable, Sendable {
    let app: MediaApp
    let title: String
    let artist: String
    let album: String
    let playing: Bool
    var canToggle = true
    var canGoBack = true
    var canGoForward = true
}

private func fourCC(_ value: String) -> OSType {
    value.utf8.reduce(0) { ($0 << 8) | OSType($1) }
}

private struct MediaTarget: Sendable {
    let app: MediaApp
    let pid: pid_t

    private var address: NSAppleEventDescriptor { NSAppleEventDescriptor(processIdentifier: pid) }

    func permission(prompt: Bool = false) -> OSStatus {
        if app == .yandex {
            let allowed = prompt ? YandexPlayer.requestAccess() : YandexPlayer.hasAccess
            return allowed ? noErr : OSStatus(errAEEventWouldRequireUserConsent)
        }
        let target = address
        return withExtendedLifetime(target) {
            AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), prompt)
        }
    }

    func track() -> NowPlayingTrack? {
        if app == .yandex { return YandexPlayer(pid: pid).track() }
        let root = NSAppleEventDescriptor.null()
        guard let state = property("pPlS", of: root)?.enumCodeValue else { return nil }
        let playing = state == fourCC("kPSP")
        let paused = state == fourCC("kPSp")
        guard playing || paused || state == fourCC("kPSS") else { return nil }

        guard playing || paused, let track = specifier("pTrk", of: root) else {
            return NowPlayingTrack(app: app, title: "", artist: "", album: "", playing: playing,
                                   canGoBack: false, canGoForward: false)
        }
        return NowPlayingTrack(app: app, title: property("pnam", of: track)?.stringValue ?? "",
                               artist: property("pArt", of: track)?.stringValue ?? "",
                               album: property("pAlb", of: track)?.stringValue ?? "", playing: playing)
    }

    func send(_ command: MediaCommand) -> Bool {
        if app == .yandex { return YandexPlayer(pid: pid).command(command) }
        return permission() == noErr && reply(app.eventClass, fourCC(command.rawValue), object: nil) != nil
    }

    private func specifier(_ code: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let key = NSAppleEventDescriptor(typeCode: fourCC(code))
        guard var containerDesc = container.aeDesc?.pointee, var keyDesc = key.aeDesc?.pointee else { return nil }
        var specifier = AEDesc()
        let status = withExtendedLifetime((container, key)) {
            CreateObjSpecifier(DescType(cProperty), &containerDesc, DescType(formPropertyID),
                               &keyDesc, false, &specifier)
        }
        return status == noErr ? NSAppleEventDescriptor(aeDescNoCopy: &specifier) : nil
    }

    private func property(_ code: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        guard let object = specifier(code, of: container) else { return nil }
        return reply(AEEventClass(kAECoreSuite), AEEventID(kAEGetData), object: object)?
            .paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
    }

    private func reply(_ eventClass: AEEventClass, _ id: AEEventID,
                       object: NSAppleEventDescriptor?) -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor(eventClass: eventClass, eventID: id,
                                           targetDescriptor: address, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object, forKeyword: AEKeyword(keyDirectObject)) }
        guard let answer = try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 0.75),
              answer.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0 == 0 else { return nil }
        return answer
    }
}

@MainActor
final class NowPlaying: ObservableObject {
    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var runningApps: [MediaApp] = []
    @Published private(set) var needsPermission: [MediaApp] = []
    @Published private(set) var pending = false
    @Published private(set) var failure: String?

    private let queue = DispatchQueue(label: "app.vinyltone.media", qos: .utility)
    private var selectedSource: AudioSource = .system
    private var refreshing = false
    private var generation = 0
    private var timer: Timer?

    init() {
        let timer = Timer(timeInterval: 1.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func follow(_ source: AudioSource) {
        guard selectedSource.id != source.id else { return }
        generation += 1
        selectedSource = source
        track = nil
        runningApps = []
        needsPermission = []
        failure = nil
        refresh()
    }

    func requestAccess(_ app: MediaApp) {
        guard !pending, let target = target(app) else { return }
        pending = true
        failure = nil
        let operation = generation
        queue.async { [weak self] in
            let result = target.permission(prompt: true)
            DispatchQueue.main.async {
                guard let self else { return }
                self.pending = false
                if self.generation == operation, result != noErr {
                    self.failure = app == .yandex
                        ? "Разрешите Vinyl Tone в разделе «Универсальный доступ»."
                        : "Разрешите управление \(app.title) в настройках автоматизации."
                }
                self.refresh()
            }
        }
    }

    func openSettings(for app: MediaApp) {
        let pane = app == .yandex ? "Privacy_Accessibility" : "Privacy_Automation"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    func control(_ command: MediaCommand) {
        guard !pending, let track, let target = target(track.app) else { return }
        pending = true
        failure = nil
        let operation = generation
        queue.async { [weak self] in
            let success = target.send(command)
            DispatchQueue.main.async {
                guard let self else { return }
                self.pending = false
                if self.generation == operation, !success {
                    self.failure = "Не удалось отправить команду в \(target.app.title)."
                }
                self.refresh()
            }
        }
    }

    private func target(_ app: MediaApp) -> MediaTarget? {
        guard let process = NSRunningApplication.runningApplications(withBundleIdentifier: app.rawValue)
            .first(where: { !$0.isTerminated }) else { return nil }
        return MediaTarget(app: app, pid: process.processIdentifier)
    }

    private func refresh() {
        guard !refreshing, !pending else { return }
        let apps = selectedSource.id == AudioSource.system.id ? MediaApp.allCases
            : MediaApp.allCases.filter { $0.rawValue == selectedSource.bundleID || $0.id == selectedSource.id }
        let targets = apps.compactMap { target($0) }
        let running = targets.map(\.app)
        if runningApps != running {
            runningApps = running
            failure = nil
        }
        if targets.isEmpty {
            if track != nil { track = nil }
            if !needsPermission.isEmpty { needsPermission = [] }
            return
        }

        refreshing = true
        let previous = track
        let operation = generation
        queue.async { [weak self] in
            var approvals = [MediaApp]()
            var tracks = [NowPlayingTrack]()
            for target in targets {
                switch target.permission() {
                case noErr:
                    if let track = target.track() { tracks.append(track) }
                case OSStatus(errAEEventWouldRequireUserConsent), OSStatus(errAEEventNotPermitted):
                    approvals.append(target.app)
                default:
                    break
                }
            }
            let newlyPlaying = tracks.first { $0.playing && $0.app != previous?.app }
            let current = tracks.first { $0.app == previous?.app }
            let selection = previous?.playing == false ? newlyPlaying ?? current : current
            let playing = selection?.playing == true ? selection
                : tracks.first { $0.playing } ?? tracks.first { !$0.title.isEmpty } ?? current ?? tracks.first
            let required = approvals
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshing = false
                guard self.generation == operation else {
                    self.refresh()
                    return
                }
                if self.track != playing { self.track = playing }
                if self.needsPermission != required {
                    self.needsPermission = required
                    if required.isEmpty { self.failure = nil }
                }
            }
        }
    }
}
