import AppKit
import SwiftUI

enum MediaCommand {
    case previous
    case toggle
    case next
}

struct SystemMedia: Decodable, Equatable {
    struct Command: Decodable, Equatable {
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
    let payload: SystemMedia
}

@MainActor
final class NowPlaying: ObservableObject {
    enum Status {
        case connecting
        case waiting
        case active(SystemMedia)
        case unavailable
    }

    @Published private(set) var status = Status.connecting
    @Published private(set) var sending = false
    @Published private(set) var commandFailed = false

    private var observing = false

    var session: SystemMedia? {
        if case .active(let session) = status { return session }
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

        guard let process = makeProcess(["stream", "--no-diff", "--no-artwork",
                                         "--allow-missing-title", "--debounce=100"]) else {
            status = .unavailable
            return
        }
        let pipe = Pipe()
        process.standardOutput = pipe
        do {
            try process.run()
            defer { if process.isRunning { process.terminate() } }
            try await withTaskCancellationHandler {
                let decoder = JSONDecoder()
                for try await line in pipe.fileHandleForReading.bytes.lines {
                    try Task.checkCancellation()
                    guard let update = try? decoder.decode(MediaUpdate.self, from: Data(line.utf8)),
                          update.type == "data", !update.diff else { continue }
                    let current = update.payload
                    if current.sourceIdentifier == nil {
                        status = .waiting
                        commandFailed = false
                    } else if current != session {
                        if current.sourceIdentifier != session?.sourceIdentifier { commandFailed = false }
                        status = .active(current)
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
