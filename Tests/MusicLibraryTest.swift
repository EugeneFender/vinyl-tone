import Foundation

@main
struct MusicLibraryTest {
    static func main() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let album = root.appendingPathComponent("Album")
        try FileManager.default.createDirectory(at:album,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        for name in ["10.wav","2.wav","cover.jpg"] {
            try Data().write(to:album.appendingPathComponent(name))
        }
        let folder = try MusicBatch.scan(folder:root)
        precondition(folder.urls.map(\.lastPathComponent) == ["2.wav","10.wav"])
        for ext in ["m3u","m3u8","pls"] {
            let file = root.appendingPathComponent("mix."+ext)
            let text = ext == "pls" ? "[playlist]\nFile10=Album/10.wav\nFile2=Album/2.wav\nFile1=Album/10.wav\nFile3=missing.wav"
                : "\u{feff}#EXTM3U\r\nAlbum/10.wav\nAlbum\\2.wav\nmissing.wav\nAlbum/10.wav"
            try Data(text.utf8).write(to:file)
            let batch = try MusicBatch.scan(folder:root,playlist:file)
            precondition(batch.skipped == 1 && batch.urls.map(\.lastPathComponent) == ["10.wav","2.wav","10.wav"])
        }
        print("Apple folder, M3U, M3U8, PLS passed")
    }
}
