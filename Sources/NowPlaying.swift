import AppKit
import ImageIO
import SwiftUI

enum MediaCommand {
    case previous
    case toggle
    case next
}

struct SystemMedia: Decodable, Equatable, Sendable {
    struct Command: Decodable, Equatable, Sendable {
        let id: Int
        let enabled: Bool?
    }

    let bundleIdentifier: String?
    let parentApplicationBundleIdentifier: String?
    let title: String?
    let artist: String?
    let album: String?
    let playing: Bool?
    let supportedCommands: [Command]?
    let durationMicros: Double?
    let elapsedTimeMicros: Double?
    let timestampEpochMicros: Double?
    let playbackRate: Double?

    func progress(at now: Double, received: Double) -> Double? {
        guard let durationMicros, durationMicros > 0, let elapsedTimeMicros, elapsedTimeMicros >= 0 else { return nil }
        let anchor = timestampEpochMicros.map { $0 / 1e6 } ?? received
        let rate = playing == false ? 0 : (playbackRate ?? (playing == true ? 1 : 0))
        let elapsed = elapsedTimeMicros + max(0, now - anchor) * rate * 1e6
        return min(1, max(0, elapsed / durationMicros))
    }

    var sourceIdentifier: String? { parentApplicationBundleIdentifier ?? bundleIdentifier }

    func commandID(for command: MediaCommand) -> Int? {
        let candidates: [Int]
        switch command {
        case .previous: candidates = [5]
        case .next: candidates = [4]
        case .toggle: candidates = playing == nil ? [2] : [playing == true ? 1 : 0, 2]
        }
        guard let supportedCommands, !supportedCommands.isEmpty else { return candidates.first }
        return candidates.first { candidate in
            supportedCommands.contains { $0.id == candidate && $0.enabled != false }
        }
    }
}

private struct MediaUpdate: Decodable {
    let type: String
    let diff: Bool
    let payload: Payload

    struct Payload: Decodable {
        let session: SystemMedia
        let artworkData: String?

        private enum CodingKeys: CodingKey { case artworkData }

        init(from decoder: Decoder) throws {
            session = try SystemMedia(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            artworkData = try? container.decodeIfPresent(String.self, forKey: .artworkData)
        }
    }
}

private actor MediaStreamDecoder {
    private let decoder = JSONDecoder()
    private var encodedArtwork: String?
    private var thumbnail: CGImage?

    func decode(_ line: String) -> (session: SystemMedia, artwork: CGImage?)? {
        guard let update = try? decoder.decode(MediaUpdate.self, from: Data(line.utf8)),
              update.type == "data", !update.diff else { return nil }

        let session = update.payload.session
        let encoded = update.payload.artworkData.flatMap { value in
            value.utf8.count <= 12 * 1024 * 1024 ? value : nil
        }
        let artwork = session.sourceIdentifier == nil ? nil : encoded
        if artwork != encodedArtwork {
            encodedArtwork = artwork
            thumbnail = artwork.flatMap(Self.makeThumbnail)
        }
        return (session, thumbnail)
    }

    private static func makeThumbnail(_ encoded: String) -> CGImage? {
        guard let data = Data(base64Encoded: encoded),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }

        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

@MainActor
final class NowPlaying: ObservableObject {
    enum Status {
        case connecting
        case waiting
        case active(SystemMedia, artwork: CGImage?)
        case unavailable
    }

    @Published private(set) var status = Status.connecting
    @Published private(set) var sending = false
    @Published private(set) var commandFailed = false

    private var observing = false
    private var received = 0.0

    func stylus() -> Double? {
        session?.progress(at: Date().timeIntervalSince1970, received: received)
    }

    var session: SystemMedia? {
        if case .active(let session, _) = status { return session }
        return nil
    }

    var artwork: CGImage? {
        if case .active(_, let artwork) = status { return artwork }
        return nil
    }

    var sourceName: String? {
        guard let id = session?.sourceIdentifier else { return nil }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first,
           let name = app.localizedName { return name }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return url.deletingPathExtension().lastPathComponent
    }

    func observe() async {
        guard !observing else { return }
        observing = true
        status = .connecting
        defer { observing = false }

        guard let process = makeProcess(["stream", "--micros", "--no-diff", "--allow-missing-title", "--debounce=100"]) else {
            status = .unavailable
            return
        }
        let pipe = Pipe()
        process.standardOutput = pipe
        do {
            try process.run()
            defer { if process.isRunning { process.terminate() } }
            try await withTaskCancellationHandler {
                let decoder = MediaStreamDecoder()
                for try await line in pipe.fileHandleForReading.bytes.lines {
                    try Task.checkCancellation()
                    guard let update = await decoder.decode(line) else { continue }
                    try Task.checkCancellation()
                    if update.session.sourceIdentifier == nil {
                        status = .waiting
                        commandFailed = false
                    } else if update.session != session || update.artwork !== artwork {
                        if update.session.sourceIdentifier != session?.sourceIdentifier { commandFailed = false }
                        received = Date().timeIntervalSince1970
                        status = .active(update.session, artwork: update.artwork)
                    }
                }
            } onCancel: {
                if process.isRunning { process.terminate() }
            }
            if !Task.isCancelled { status = .unavailable }
        } catch {
            if !Task.isCancelled { status = .unavailable }
        }
    }

    func control(_ command: MediaCommand) async {
        guard !sending, let current = session, let commandID = current.commandID(for: command),
              let process = makeProcess(["send", String(commandID), "--force"]) else { return }
        sending = true
        commandFailed = false
        defer { sending = false }
        process.standardOutput = FileHandle.nullDevice
        let exitCode = await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() }
            catch { continuation.resume(returning: Int32(-1)) }
        }
        if exitCode != 0, current.sourceIdentifier == session?.sourceIdentifier { commandFailed = true }
    }

    private func makeProcess(_ arguments: [String]) -> Process? {
        guard let script = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl"),
              let framework = Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework"),
              FileManager.default.fileExists(atPath: framework.path) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path] + arguments
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }
}
