import Foundation

// Keep the picker grant for child URLs until the queue is replaced.
final class MusicBatch: @unchecked Sendable {
    let urls: [URL]
    let skipped: Int
    private let access: URL?
    private init(_ files: [URL], lost: Int = 0, access: URL? = nil) {
        urls = files
        skipped = lost
        self.access = access
    }
    deinit { access?.stopAccessingSecurityScopedResource() }

    static let playlists = ["m3u","m3u8","pls"]
    static let formats: Set<String> = ["mp3","wav","wave","m4a","aac","aif","aiff","aifc","caf","flac","alac","au","mp4"]
    static func entries(_ list: URL) throws -> [String] {
        let scoped = list.startAccessingSecurityScopedResource()
        defer { if scoped { list.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: list)
        defer { try? handle.close() }
        let limit = 4 * 1024 * 1024
        let data = try handle.read(upToCount: limit+1) ?? Data()
        guard data.count <= limit, let text = String(data:data,encoding:.utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let lines = text.trimmingCharacters(in:CharacterSet(charactersIn:"\u{feff}"))
            .split(whereSeparator:\.isNewline).map { $0.trimmingCharacters(in:.whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        if lines.first?.lowercased() != "[playlist]" { return lines }
        var ordered = [Int:String]()
        for line in lines {
            let parts = line.split(separator:"=",maxSplits:1)
            guard parts.count == 2, parts[0].lowercased().hasPrefix("file"),
                  let index = Int(parts[0].dropFirst(4).trimmingCharacters(in:.whitespaces)) else { continue }
            ordered[index] = parts[1].trimmingCharacters(in:.whitespaces)
        }
        return ordered.keys.sorted().compactMap { ordered[$0] }
    }

    static func scan(folder: URL, playlist: URL? = nil) throws -> MusicBatch {
        let grant = folder.startAccessingSecurityScopedResource() ? folder : nil
        do {
            let root = folder.standardizedFileURL
            let keys: Set<URLResourceKey> = [.isRegularFileKey,.isSymbolicLinkKey]
            guard let walker = FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),
                    options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { throw CocoaError(.fileReadNoPermission) }
            var files = [String:URL]()
            for case let file as URL in walker {
                try Task.checkCancellation()
                guard formats.contains(file.pathExtension.lowercased()),
                      let info = try? file.resourceValues(forKeys:keys),
                      info.isRegularFile == true, info.isSymbolicLink != true else { continue }
                files[file.standardizedFileURL.path] = file
            }
            if let playlist {
                let lines = try entries(playlist)
                let parent = playlist.deletingLastPathComponent().standardizedFileURL
                let base = (parent.path + "/").hasPrefix(root.path + "/") ? parent : root
                let matches = lines.compactMap { line -> URL? in
                    let path = line.replacingOccurrences(of:"\\",with:"/")
                    guard !path.hasPrefix("/"), !path.contains(":") else { return nil }
                    for relative in [path,path.removingPercentEncoding ?? path] {
                        let target = base.appendingPathComponent(relative).standardizedFileURL.path
                        if let file = files[target] { return file }
                    }
                    return nil
                }
                return MusicBatch(matches,lost:lines.count-matches.count,access:grant)
            }
            let sorted = files.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return MusicBatch(sorted.compactMap { files[$0] },access:grant)
        } catch {
            grant?.stopAccessingSecurityScopedResource()
            throw error
        }
    }
}
