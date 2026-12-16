import SwiftUI
import AVFoundation

struct DiscSetup: Codable, Equatable {
    var speed = 0
    var pickup = 1
    var wear = 0.28
    var stamp: UInt32 = 0
    static let speeds = ["33⅓", "45", "78"]
    var turns: Double { speed == 1 ? 0.75 : speed == 2 ? 1.3 : 5.0 / 9 }
    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey:"disc.setup"),
              let saved = try? JSONDecoder().decode(Self.self,from:data) else { return .init() }
        return saved
    }
}

struct Edition: Identifiable, Codable {
    let id: UUID
    var album: String
    var artist: String
    var tracks: [String]
    var durations: [Double]
    var pressing: String
    var setup: DiscSetup
    var sound: VinylSettings
    var eq: Bool
    var serial: String { "VT · " + id.uuidString.prefix(8) }
    var directory: URL { Shelf.root.appending(path:id.uuidString) }
    var files: [URL] { tracks.map { directory.appending(path:$0) } }
    var artwork: URL { directory.appending(path:"cover.jpg") }
    var split: Int {
        guard durations.count > 1 else { return tracks.count }
        let half = durations.reduce(0,+) / 2
        var total = 0.0, best = Double.infinity, index = 1
        for i in 1..<durations.count {
            total += durations[i-1]
            if abs(total-half) < best { best = abs(total-half); index = i }
        }
        return index
    }
    func side(_ b: Bool) -> Range<Int> { b ? split..<tracks.count : 0..<split }
    func save() throws {
        try JSONEncoder().encode(self).write(to:directory.appending(path:"edition.json"),options:.atomic)
    }
}

final class Shelf: ObservableObject {
    static let root = URL.applicationSupportDirectory.appending(path:"Records",directoryHint:.isDirectory)
    @Published var records = [Edition]()
    @Published var busy = false
    @Published var failure: String?
    init() {
        let root = Shelf.root
        let paths = (try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
        records = paths.compactMap { path -> Edition? in
            guard let data = try? Data(contentsOf:path.appending(path:"edition.json")),
                  let record = try? JSONDecoder().decode(Edition.self,from:data),
                  record.id.uuidString == path.lastPathComponent, !record.tracks.isEmpty,
                  record.tracks.count == record.durations.count,
                  record.tracks.allSatisfy({ !$0.contains("/") && $0 != ".." }) else { return nil }
            return record
        }.sorted { $0.album.localizedStandardCompare($1.album) == .orderedAscending }
    }
    func update(_ edition: Edition) {
        guard let i = records.firstIndex(where:{$0.id == edition.id}) else { return }
        do { try edition.save(); records[i] = edition } catch { failure = error.localizedDescription }
    }
    func remove(_ edition: Edition) {
        do {
            try FileManager.default.removeItem(at:edition.directory)
            records.removeAll { $0.id == edition.id }
        } catch { failure = error.localizedDescription }
    }

    // Copies are opt-in. A record only appears after every track and the index are committed.
    static func make(_ urls:[URL], name:String, artist:String, pressing:String,
                     setup:DiscSetup, sound:VinylSettings, eq:Bool) async throws -> Edition {
        guard !urls.isEmpty else { throw CocoaError(.fileReadUnknown) }
        let id = UUID(), fm = FileManager.default
        var config = setup
        config.stamp = UInt32.random(in:1...UInt32.max)
        var record = Edition(id:id,album:name,artist:artist,tracks:[],durations:[],pressing:pressing,
                             setup:config,sound:sound,eq:eq)
        let tmp = root.appending(path:"."+id.uuidString)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:tmp) }
        for (index,url) in urls.enumerated() {
            try Task.checkCancellation()
            guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            let filename = String(format:"%03d ",index+1) + String(url.deletingPathExtension().lastPathComponent.unicodeScalars.prefix(52)) + "." + url.pathExtension
            let out = tmp.appending(path:filename)
            try fm.copyItem(at:url,to:out)
            let file = try AVAudioFile(forReading:out)
            guard file.length > 0, file.fileFormat.channelCount <= 2,
                  (16000...192000).contains(file.fileFormat.sampleRate) else { throw CocoaError(.fileReadCorruptFile) }
            record.tracks.append(filename)
            record.durations.append(Double(file.length)/file.fileFormat.sampleRate)
            if index == 0 {
                let tags = (try? await AVURLAsset(url:out).load(.commonMetadata)) ?? []
                for tag in tags {
                    if tag.commonKey == .commonKeyArtwork, let data = try? await tag.load(.dataValue),
                       let image = UIImage(data:data), let small = await image.byPreparingThumbnail(ofSize:CGSize(width:840,height:840)) {
                        try small.jpegData(compressionQuality:0.9)?.write(to:tmp.appending(path:"cover.jpg"))
                    }
                    if tag.commonKey == .commonKeyArtist && record.artist.isEmpty { record.artist = (try? await tag.load(.stringValue)) ?? "" }
                    if tag.commonKey == .commonKeyAlbumName && record.album.isEmpty { record.album = (try? await tag.load(.stringValue)) ?? "" }
                }
            }
        }
        if record.album.isEmpty { record.album = urls[0].deletingPathExtension().lastPathComponent }
        try Task.checkCancellation()
        try JSONEncoder().encode(record).write(to:tmp.appending(path:"edition.json"),options:.atomic)
        try fm.moveItem(at:tmp,to:record.directory)
        return record
    }
}

struct ShelfArt: View {
    let record: Edition
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            let pigment = Pressing(rawValue:record.pressing)?.pigment ?? 0x282829
            LinearGradient(colors:[Color(rgb:pigment),Color(rgb:0x242331)],startPoint:.topLeading,endPoint:.bottomTrailing)
            ForEach(0..<8,id:\.self) { n in
                Circle().stroke(.white.opacity(0.18),lineWidth:1).padding(CGFloat(n)*6)
            }
            Text(record.serial).font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(.white)
            if let image { Image(uiImage:image).resizable().scaledToFill() }
        }
        .aspectRatio(1,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:3))
        .overlay(RoundedRectangle(cornerRadius:3).stroke(.white.opacity(0.15)))
        .shadow(color:.black.opacity(0.25),radius:6,y:5)
        .task(id:record.id) {
            let path = record.artwork.path
            image = await Task.detached(priority:.utility) {
                UIImage(contentsOfFile:path)?.preparingThumbnail(of:CGSize(width:480,height:480))
            }.value
        }
    }
}
