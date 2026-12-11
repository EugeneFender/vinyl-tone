import Foundation
import SwiftUI

struct ReleaseVersion: Comparable, Sendable {
    private let numbers: [Int]

    init?(_ version: String) {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        let digits = parts.compactMap { part -> Int? in
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(part)
        }
        guard digits.count == parts.count else { return nil }
        numbers = digits.count == 2 ? digits + [0] : digits
    }

    var key: String { numbers.map { String($0) }.joined(separator: ".") }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.numbers.lexicographicallyPrecedes(rhs.numbers)
    }
}

struct AppRelease: Sendable {
    let number: String
    let version: ReleaseVersion
    let downloadURL: URL

    private static let repository = "EugeneFender/vinyl-tone"
    private static let endpoint = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    private struct Payload: Decodable {
        struct Asset: Decodable {
            let browser_download_url: String
            let state: String
        }

        let tag_name: String
        let prerelease: Bool
        let draft: Bool
        let assets: [Asset]
    }

    static func fetchLatest() async throws -> Self {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Vinyl-Tone", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> Self {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let number = String(payload.tag_name.dropFirst())
        guard !payload.draft, !payload.prerelease, payload.tag_name.hasPrefix("v"),
              let version = ReleaseVersion(number)
        else { throw URLError(.cannotParseResponse) }

        let expected = "https://github.com/\(repository)/releases/download/\(payload.tag_name)/VinylTone-\(number).dmg"
        guard payload.assets.contains(where: { $0.state == "uploaded" && $0.browser_download_url == expected }),
              let url = URL(string: expected)
        else { throw URLError(.cannotParseResponse) }
        return Self(number: number, version: version, downloadURL: url)
    }
}

@MainActor
final class AppUpdates: ObservableObject {
    enum Notice {
        case available(AppRelease)
        case upToDate(String)
        case failed

        var title: TextKey {
            switch self {
            case .available: .updateAvailable
            case .upToDate: .updateUpToDate
            case .failed: .updateFailed
            }
        }

        func message(in strings: AppStrings) -> String {
            switch self {
            case .available(let release): strings.format(.updateAvailableText, release.number)
            case .upToDate(let installed): strings.format(.updateUpToDateText, installed)
            case .failed: strings[.updateFailedText]
            }
        }
    }

    @Published private(set) var notice: Notice?
    @Published private(set) var checkingManually = false
    private let installed: String
    private let defaults: UserDefaults
    private let fetch: @Sendable () async throws -> AppRelease
    private let notifiedKey = "lastNotifiedUpdateVersion"
    private var checkedAtLaunch = false
    private var request: Task<Void, Never>?

    init(installed: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         defaults: UserDefaults = .standard,
         fetch: @escaping @Sendable () async throws -> AppRelease = { try await AppRelease.fetchLatest() }) {
        self.installed = installed
        self.defaults = defaults
        self.fetch = fetch
    }

    func checkAtLaunch() {
        guard !checkedAtLaunch else { return }
        checkedAtLaunch = true
        check()
    }

    func checkManually() {
        guard notice == nil, !checkingManually else { return }
        checkingManually = true
        check()
    }

    func dismiss() {
        notice = nil
    }

    private func check() {
        guard request == nil else { return }
        request = Task { [weak self, fetch] in
            do {
                let release = try await fetch()
                self?.finish(release)
            } catch {
                self?.finish(nil)
            }
        }
    }

    private func finish(_ release: AppRelease?) {
        let manual = checkingManually
        checkingManually = false
        request = nil
        guard let release, let current = ReleaseVersion(installed) else {
            if manual { notice = .failed }
            return
        }
        guard release.version > current else {
            if manual { notice = .upToDate(installed) }
            return
        }
        guard manual || defaults.string(forKey: notifiedKey) != release.version.key else { return }
        defaults.set(release.version.key, forKey: notifiedKey)
        notice = .available(release)
    }
}
