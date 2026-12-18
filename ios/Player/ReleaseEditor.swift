import SwiftUI
import Foundation

struct CatalogueEntry:Identifiable {
    let id:String
    let name:String
    let kind:ReleaseKind
    let inches:Int?
    let discs:[Int]
    var year:Int?
}

actor Catalogue {
    static let shared=Catalogue()
    private var last=Date.distantPast
    func search(_ album:String,artist:String,count:Int) async throws -> [CatalogueEntry] {
        let delay=max(0,last.timeIntervalSinceNow+1.1)
        last=Date().addingTimeInterval(delay)
        try await Task.sleep(for:.seconds(delay))
        func quoted(_ s:String)->String {
            s.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"")
        }
        var components=URLComponents(string:"https://musicbrainz.org/ws/2/release/")!
        let query="release:\"\(quoted(album))\" AND tracks:\(count)" + (artist.isEmpty ? "" : " AND artist:\"\(quoted(artist))\"")
        components.queryItems=[URLQueryItem(name:"query",value:query),URLQueryItem(name:"fmt",value:"json"),URLQueryItem(name:"limit",value:"30")]
        guard let url=components.url else {throw URLError(.badURL)}
        var request=URLRequest(url:url,timeoutInterval:12)
        request.setValue("VinylTone/0.6.0 (https://github.com/EugeneFender/vinyl-tone)",forHTTPHeaderField:"User-Agent")
        let (data,response)=try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode==200 else {throw URLError(.badServerResponse)}
        return try Self.parse(data,count:count)
    }
    static func parse(_ data:Data,count:Int) throws -> [CatalogueEntry] {
        let json=try JSONSerialization.jsonObject(with:data) as? [String:Any]
        return (json?["releases"] as? [[String:Any]] ?? []).compactMap { r in
            guard let id=r["id"] as? String,let title=r["title"] as? String,
                  let group=r["release-group"] as? [String:Any],let type=group["primary-type"] as? String,
                  let kind=ReleaseKind(rawValue:type=="Album" ? "LP":type),
                  let media=r["media"] as? [[String:Any]] else {return nil}
            let counts=media.compactMap{$0["track-count"] as? Int}
            guard counts.count==media.count,counts.reduce(0,+)==count else {return nil}
            let format=media.first?["format"] as? String ?? ""
            let size=[7,10,12].first{format.hasPrefix(String($0)+"\"")}
            let credit=(r["artist-credit"] as? [[String:Any]])?.first?["name"] as? String ?? ""
            let label=[credit,title,type,r["date"] as? String ?? "",r["country"] as? String ?? "",String(counts.count)+" × "+format].filter{!$0.isEmpty}.joined(separator:" · ")
            return CatalogueEntry(id:id,name:label,kind:kind,inches:size,discs:counts,year:Edition.year(in:r["date"] as? String ?? ""))
        }
    }
}

struct ReleaseEditor:View {
    let record:Edition
    let t:Copy
    let commit:(Edition)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind:ReleaseKind
    @State private var inches:Int
    @State private var rpm:Int
    @State private var cut:Cut
    @State private var query=false
    @State private var results=[CatalogueEntry]()
    @State private var status=""
    @State private var selectedYear:Int?
    init(record:Edition,t:Copy,commit:@escaping(Edition)->Void) {
        self.record=record;self.t=t;self.commit=commit
        _kind=State(initialValue:record.layout.kind)
        _inches=State(initialValue:record.layout.inches)
        _rpm=State(initialValue:record.setup.speed)
        _cut=State(initialValue:record.layout)
    }
    func apply(_ type:ReleaseKind,size:Int?=nil,speed:Int?=nil,counts:[Int]=[]) {
        let plan=Cut.plan(record.durations,kind:type,discs:counts,diameter:size,rpm:speed)
        kind=type; inches=plan.0.inches; rpm=plan.1; cut=plan.0
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(record.album).font(.title2.bold()).lineLimit(1)
            Picker(t("Release","Релиз","Edición","发行"),selection:Binding(get:{kind},set:{ apply($0,counts:cut.trackCounts) })) {
                ForEach(ReleaseKind.allCases,id:\.self){ Text($0.rawValue).tag($0) }
            }
            Picker(t("Size","Размер","Tamaño","尺寸"),selection:Binding(get:{inches},set:{apply(kind,size:$0,speed:rpm,counts:cut.trackCounts)})) {
                ForEach([7,10,12],id:\.self){Text("\($0)″").tag($0)}
            }
            Picker("RPM",selection:Binding(get:{rpm},set:{apply(kind,size:inches,speed:$0,counts:cut.trackCounts)})) {ForEach(DiscSetup.speeds.indices,id:\.self){Text(DiscSetup.speeds[$0]).tag($0)}}
            HStack {
                Text("\(cut.discs) × \(inches)″  ·  "+cut.ends.indices.filter{!cut.side($0).isEmpty}.map{Cut.letter($0)}.joined(separator:" / ")).lineLimit(1).font(.callout.monospaced())
                Spacer()
                Stepper(t("Discs","Пластинки","Discos","唱片"),value:Binding(get:{cut.discs},set:{n in
                    let boundaries=(0...n).map { $0*record.tracks.count/n }
                    let counts=zip(boundaries,boundaries.dropFirst()).map{ pair in pair.1-pair.0 }
                    cut=Cut.plan(record.durations,kind:kind,discs:counts,diameter:inches,rpm:rpm,fixed:true).0
                }),in:1...record.tracks.count).fixedSize()
            }
            Divider()
            Text(t("Search sends album, artist and track count to MusicBrainz.","Поиск передаст в MusicBrainz название альбома, исполнителя и число треков.","La búsqueda envía álbum, artista y número de pistas a MusicBrainz.","搜索将专辑、艺人及曲目数发送至 MusicBrainz。")).foregroundStyle(.secondary)
            HStack {
                Button("MusicBrainz",systemImage:"magnifyingglass"){query=true}.disabled(query)
                if query { ProgressView().controlSize(.small) }
                Text(status).font(.caption)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    ForEach(results) { result in
                        Button(result.name) {
                            apply(result.kind,size:result.inches,counts:result.discs)
                            selectedYear=result.year
                            status=result.name
                        }.buttonStyle(.plain).foregroundStyle(.tint).multilineTextAlignment(.leading)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack {
                Spacer()
                Button(t.cancel){dismiss()}.keyboardShortcut(.cancelAction)
                Button(t.save) {
                    var copy=record
                    if let selectedYear {copy.releaseYear=selectedYear}
                    copy.cut=cut; copy.setup.speed=rpm
                    commit(copy); dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }.pickerStyle(.segmented).padding(26).frame(maxWidth:580,maxHeight:.infinity)
        .task(id:query){
            guard query else {return}
            defer {query=false}
            status="";results=[]
            do {
                results=try await Catalogue.shared.search(record.album,artist:record.artist,count:record.tracks.count)
                if results.isEmpty {status=t("No matches","Совпадений нет","Sin resultados","未找到匹配项")}
            } catch {status=error.localizedDescription}
        }
    }
}
