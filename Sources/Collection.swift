import SwiftUI
import AVFoundation

struct DiscSetup: Codable, Equatable {
    var speed = 0
    var pickup = 1
    var wear = 0.28
    var stamp: UInt32 = 0
    static let speeds = ["33⅓", "45", "78"]
    var rpm: Double { speed == 1 ? 45 : speed == 2 ? 78 : 100.0/3 }
    var turns: Double { rpm/60 }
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
    var releaseYear:Int?

    static func year(in text:String) -> Int? {
        guard let range=text.range(of:#"(?<!\d)(?:18|19|20)\d{2}(?!\d)"#,options:.regularExpression) else {return nil}
        return Int(text[range])
    }
    static func taggedYear(_ url:URL) async -> Int? {
        let tags=Discography.tags(url)
        for key in ["year","date","releasedate","recordingdate","creationdate"] {
            if let y=year(in:tags[key] ?? "") {return y}
        }
        for item in (try? await AVURLAsset(url:url).load(.metadata)) ?? [] {
            let key=String(describing:item.key as? String ?? "").lowercased()
            if item.commonKey == .commonKeyCreationDate || ["tdrc","tyer","tdrl","©day","date","year"].contains(key) {
                if let value=try? await item.load(.stringValue),let y=year(in:value){return y}
                if let value=try? await item.load(.dateValue){return Calendar(identifier:.gregorian).component(.year,from:value)}
            }
        }
        return nil
    }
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
    var cut: Cut?
    var layout: Cut {
        if let cut, cut.valid(tracks.count) { return cut }
        return Cut.plan(durations,kind:.album).0
    }
    var sides:[Int] { let c=layout;return c.ends.indices.filter{ !c.side($0).isEmpty } }
    func side(_ n:Int) -> Range<Int> { layout.side(n) }
    var format:String {
        let c=layout
        return (c.discs>1 ? "\(c.discs) × " : "") + c.kind.rawValue + " · \(c.inches)″ · " + DiscSetup.speeds[setup.speed]+" RPM"
    }
    func save() throws {
        try JSONEncoder().encode(self).write(to:directory.appending(path:"edition.json"),options:.atomic)
    }
}

final class Shelf: ObservableObject {
    static let root = URL.applicationSupportDirectory.appending(path:"Records",directoryHint:.isDirectory)
    let history=ListeningHistory()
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
                  (0...2).contains(record.setup.speed),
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
            history.forget(edition.id)
            try FileManager.default.removeItem(at:edition.directory)
            records.removeAll { $0.id == edition.id }
        } catch { failure = error.localizedDescription }
    }

    // Copies are opt-in. A record only appears after every track and the index are committed.
    static func make(_ urls:[URL], name:String, artist:String, pressing:String,
                     setup:DiscSetup, sound:VinylSettings, eq:Bool, group:ImportGroup?=nil) async throws -> Edition {
        guard !urls.isEmpty else { throw CocoaError(.fileReadUnknown) }
        let id = UUID(), fm = FileManager.default
        var config = setup
        config.wear = 0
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
            var base=url.deletingPathExtension().lastPathComponent
            if group?.folder.deletingLastPathComponent().path==root.path {base=String(base.dropFirst(4))}
            let filename=String(format:"%03d ",index+1)+String(base.unicodeScalars.prefix(52))+"."+url.pathExtension
            let out = tmp.appending(path:filename)
            try fm.copyItem(at:url,to:out)
            let file = try AVAudioFile(forReading:out)
            guard file.length > 0, file.fileFormat.channelCount <= 2,
                  (16000...192000).contains(file.fileFormat.sampleRate) else { throw CocoaError(.fileReadCorruptFile) }
            record.tracks.append(filename)
            record.durations.append(Double(file.length)/file.fileFormat.sampleRate)
            if index == 0 {
                record.releaseYear = await Edition.taggedYear(out)
                let tags = (try? await AVURLAsset(url:out).load(.commonMetadata)) ?? []
                for tag in tags {
                    if tag.commonKey == .commonKeyArtwork, let data = try? await tag.load(.dataValue),
                       let src = CGImageSourceCreateWithData(data as CFData,nil),
                       let small = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:840] as CFDictionary) {
                        try NSBitmapImageRep(cgImage:small).representation(using:.jpeg,properties:[.compressionFactor:0.9])?.write(to:tmp.appending(path:"cover.jpg"))
                    }
                    if tag.commonKey == .commonKeyArtist && record.artist.isEmpty { record.artist = (try? await tag.load(.stringValue)) ?? "" }
                    if tag.commonKey == .commonKeyAlbumName && record.album.isEmpty { record.album = (try? await tag.load(.stringValue)) ?? "" }
                }
            }
        }
        if record.album.isEmpty { record.album = urls[0].deletingPathExtension().lastPathComponent }
        let kind=ReleaseKind.detect(group?.hint ?? record.album,count:urls.count,seconds:record.durations.reduce(0,+),discCount:group?.discs.count ?? 1)
        let plan=Cut.plan(record.durations,kind:kind,discs:group?.discs ?? [])
        record.cut=plan.0
        record.setup.speed=plan.1
        let cover=tmp.appending(path:"cover.jpg")
        if !fm.fileExists(atPath:cover.path), let url=group?.image,
           let src=CGImageSourceCreateWithURL(url as CFURL,nil),
           let image=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:840] as CFDictionary) {
            try? NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.9])?.write(to:cover)
        }
        try Task.checkCancellation()
        try JSONEncoder().encode(record).write(to:tmp.appending(path:"edition.json"),options:.atomic)
        try fm.moveItem(at:tmp,to:record.directory)
        return record
    }
}

struct ShelfArt: View {
    let record: Edition
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            let pigment = Pressing(rawValue:record.pressing)?.pigment ?? 0x282829
            LinearGradient(colors:[Color(rgb:pigment),Color(rgb:0x242331)],startPoint:.topLeading,endPoint:.bottomTrailing)
            ForEach(0..<8,id:\.self) { n in
                Circle().stroke(.white.opacity(0.18),lineWidth:1).padding(CGFloat(n)*6)
            }
            Text(record.serial).font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(.white)
            if let image { Image(nsImage:image).resizable().scaledToFill() }
        }
        .aspectRatio(1,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:3))
        .overlay(RoundedRectangle(cornerRadius:3).stroke(.white.opacity(0.15)))
        .shadow(color:.black.opacity(0.25),radius:6,y:5)
        .task(id:record.id) {
            let path = record.artwork.path
            image = await Task.detached(priority:.utility) {
                NSImage(contentsOfFile:path)
            }.value
        }
    }
}
