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
    private static let latestPage = URL(string: "https://github.com/\(repository)/releases/latest")!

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
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }

        var request = request(to: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 200 {
            return try decode(data)
        }

        // The shared network may have exhausted GitHub's unauthenticated API limit.
        // The public release redirect can identify the same stable tag without the API.
        let page = try await head(latestPage, using: session)
        let release = try fromReleasePage(page)
        let asset = try await head(release.downloadURL, using: session)
        guard asset.scheme == "https",
              let host = asset.host,
              ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(host)
        else { throw URLError(.badServerResponse) }
        return release
    }

    static func decode(_ data: Data) throws -> Self {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard !payload.draft, !payload.prerelease else { throw URLError(.cannotParseResponse) }
        let release = try Self(tag: payload.tag_name)
        guard payload.assets.contains(where: {
            $0.state == "uploaded" && $0.browser_download_url == release.downloadURL.absoluteString
        }) else { throw URLError(.cannotParseResponse) }
        return release
    }

    static func fromReleasePage(_ url: URL) throws -> Self {
        let prefix = "/\(repository)/releases/tag/"
        guard url.scheme == "https", url.host == "github.com", url.port == nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.hasPrefix(prefix)
        else { throw URLError(.cannotParseResponse) }
        return try Self(tag: String(url.path.dropFirst(prefix.count)))
    }

    private init(tag: String) throws {
        let number = String(tag.dropFirst())
        guard tag.hasPrefix("v"), let version = ReleaseVersion(number),
              let url = URL(string: "https://github.com/\(Self.repository)/releases/download/\(tag)/VinylTone-\(number).dmg")
        else { throw URLError(.cannotParseResponse) }
        self.number = number
        self.version = version
        downloadURL = url
    }

    private static func request(to url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("Vinyl-Tone", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func head(_ url: URL, using session: URLSession) async throws -> URL {
        var request = request(to: url)
        request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
              let result = response.url
        else { throw URLError(.badServerResponse) }
        return result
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
