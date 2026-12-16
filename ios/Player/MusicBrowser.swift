import SwiftUI
import MusicKit

/// User-initiated playback stays in Music. No audio or images are copied to the deck.
struct MusicBrowser:View {
    @ObservedObject var p:Player
    let t:Copy
    @Environment(\.dismiss) private var dismiss
    @State private var status=MusicAuthorization.currentStatus
    @State private var albums=[Album]()
    @State private var playlists=[Playlist]()
    @State private var query=""
    @State private var problem=""
    @State private var busy=false
    var body:some View {
        NavigationStack {
            List {
                if status == .authorized {
                    Section(t("Playlists","Плейлисты","Listas","播放列表")) {
                        ForEach(playlists) { item in
                            Button { play([item]) } label:{Label(item.name,systemImage:"music.note.list")}
                        }
                    }
                    Section(t("Albums","Альбомы","Álbumes","专辑")) {
                        ForEach(albums) { item in
                            Button { play([item]) } label:{Label(item.title+" · "+item.artistName,systemImage:"play.circle")}
                        }
                    }
                    if !busy && albums.isEmpty && playlists.isEmpty && problem.isEmpty {
                        Text(t("No results in your library","В медиатеке ничего не найдено","Sin resultados en la biblioteca","资料库中没有结果"))
                    }
                } else if status == .notDetermined {
                    Button(t("Allow library access","Разрешить доступ к медиатеке","Permitir acceso a la biblioteca","允许访问资料库")) {
                        Task { status = await MusicAuthorization.request(); p.refreshMusic(); await load() }
                    }
                } else { Button(t("Settings","Настройки","Ajustes","设置")){p.requestMusic()} }
                if busy { ProgressView() }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            }.navigationTitle("Apple Music").searchable(text:$query)
            .task(id:query){ await load() }
            .toolbar {Button(t.cancel){dismiss()} }
        }
    }
    private func load() async {
        guard status == .authorized else {return}
        do {
            try await Task.sleep(for:.milliseconds(250))
            busy=true;problem=""
            var a=MusicLibraryRequest<Album>()
            var l=MusicLibraryRequest<Playlist>()
            a.limit=100; l.limit=100
            if !query.isEmpty {
                a.filter(matching:\.title,contains:query)
                l.filter(matching:\.name,contains:query)
            }
            let records=try await a.response()
            let lists=try await l.response()
            try Task.checkCancellation()
            albums=Array(records.items); playlists=Array(lists.items)
        } catch {if !Task.isCancelled {problem=error.localizedDescription}}
        if !Task.isCancelled {busy=false}
    }
    private func play(_ queue:MusicPlayer.Queue) {
        Task { @MainActor in
            p.bypass=true
            p.useSystem()
            let player=SystemMusicPlayer.shared
            player.queue=queue
            do { try await player.play(); p.refreshMusic(); dismiss() }
            catch {problem=error.localizedDescription}
        }
    }
}
