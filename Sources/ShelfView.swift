import SwiftUI
import UniformTypeIdentifiers

struct Copy {
    let language:AppLanguage
    func callAsFunction(_ en:String,_ ru:String,_ es:String,_ zh:String) -> String {
        switch language.resolve() {
        case .russian: ru
        case .spanish: es
        case .simplifiedChinese: zh
        default: en
        }
    }
    var shelf:String { self("Record shelf","Коллекция","Colección","唱片架") }
    var add:String { self("Add record","Добавить пластинку","Añadir disco","添加唱片") }
    var cancel:String { self("Cancel","Отмена","Cancelar","取消") }
    var remove:String { self("Remove from shelf","Удалить из коллекции","Eliminar de la colección","从唱片架移除") }
    var server:String { self("Music server","Музыкальный сервер","Servidor de música","音乐服务器") }
    var save:String { self("Save","Сохранить","Guardar","保存") }
    var deck:String { self("Turntable","Проигрыватель","Tocadiscos","唱机") }
}

struct ShelfView:View {
    @ObservedObject var p:Player
    @ObservedObject var shelf:Shelf
    @Binding var pressing:Pressing
    let t:Copy
    @Environment(\.dismiss) private var dismiss
    @State private var historyRecords:[Edition]?
    @State private var search=""
    @State private var folder=false
    @State private var picker=false
    @State private var server=false
    @State private var deletion: Edition?
    @State private var task:Task<Void,Never>?
    @State private var name=""
    @State private var artist=""
    @State private var editing=false
    @State private var editor:Edition?
    @State private var progress=""
    @State private var confirmFolder=false
    @State private var regroup:Edition?
    @State private var urls=[URL]()
    @AppStorage("shelf.group") private var group = 0
    @AppStorage("shelf.sort") private var order = 0
    @AppStorage("shelf.descending") private var descending = false
    @State private var years = [String:Int]()

    private var labels:[String] {
        [t("Album","Альбом","Álbum","专辑"),t("Artist","Исполнитель","Artista","艺人"),
         t("Year","Год","Año","年份"),t("Release type","Тип релиза","Tipo de lanzamiento","发行类型"),
         t("Plays","Прослушивания","Reproducciones","播放次数"),t("Wear","Износ","Desgaste","磨损"),
         t("Decade","Десятилетие","Década","年代")]
    }
    private var columns:[GridItem] {
        [GridItem(.adaptive(minimum:142,maximum:240),spacing:22)]
    }
    private func albumGrid(_ items:[Entry])->some View {
        LazyVGrid(columns:columns,alignment:.leading,spacing:24) {
            ForEach(items,id:\.record.id) { item in
                let record=item.record
                NavigationLink {
                    detail(shelf.records.first(where:{$0.id==record.id}) ?? record)
                } label: {
                    VStack(alignment:.leading,spacing:5) {
                        ShelfArt(record:record).padding(.bottom,6)
                        Text(record.album).font(.headline)
                        Text((item.year.isEmpty ? "" : item.year+" · ")+record.format).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        Text(record.artist.isEmpty ? record.serial : record.artist).font(.caption).foregroundStyle(.secondary)
                        ShelfStats(record:record,history:shelf.history,t:t).padding(.top,2)
                    }.lineLimit(1)
                }.buttonStyle(.plain)
            }
        }.padding(20)
    }
    private func folderTile(_ section:ShelfSection)->some View {
        VStack(alignment:.leading,spacing:9) {
            ZStack(alignment:.bottom) {
                RoundedRectangle(cornerRadius:12).fill(.secondary.opacity(0.10))
                    .padding(.top,12)
                GeometryReader { geo in
                    let edge=geo.size.height*0.77
                    ForEach(Array(section.items.prefix(3).enumerated().reversed()),id:\.element.record.id) { n,item in
                        let center=CGFloat(min(3,section.items.count)-1)/2
                        let offset=CGFloat(n)-center
                        ShelfArt(record:item.record)
                            .frame(width:edge,height:edge)
                            .rotationEffect(.degrees(Double(offset)*9))
                            .position(x:geo.size.width/2+edge*offset*0.27,y:geo.size.height*0.51+abs(offset)*4)
                    }
                }
                HStack {
                    Image(systemName:"folder.fill")
                    Spacer()
                    Text(String(section.items.count)).monospacedDigit()
                }.font(.caption.weight(.semibold)).padding(10)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:10))
            }.aspectRatio(1.22,contentMode:.fit)
            Text(section.title).font(.headline).lineLimit(2)
        }.contentShape(Rectangle())
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(section.title)
        .accessibilityValue(String(section.items.count))
    }

    private var arrangement:some View {
        Menu {
            Picker(t("Group by","Группировка","Agrupar por","分组"),selection:$group) {
                Text(t("None","Без группировки","Sin agrupar","不分组")).tag(0)
                ForEach([1,2,6,3],id:\.self){Text(labels[$0]).tag($0)}
            }.pickerStyle(.menu)
            sorting
        } label:{ Label(t("Organize","Упорядочить","Organizar","排列"),systemImage:"arrow.up.arrow.down") }
    }
    @ViewBuilder private var sorting:some View {
            Picker(t("Sort by","Сортировка","Ordenar por","排序"),selection:$order) {
                ForEach(0..<6,id:\.self){Text(labels[$0]).tag($0)}
            }.pickerStyle(.menu)
            Divider()
            Toggle(t("Descending","По убыванию","Descendente","降序"),isOn:$descending)
    }
    private var sortMenu:some View {
        Menu { sorting } label:{
            Label(t("Sort by","Сортировка","Ordenar por","排序"),systemImage:"arrow.up.arrow.down")
        }
    }
    private struct Entry {
        let record:Edition
        let title:String
        let value:String
        let year:String
    }
    private struct ShelfSection:Identifiable {
        let id:String
        let title:String
        let items:[Entry]
    }
    private var groups:[ShelfSection] {
        var indexed=[String:[Entry]]()
        for r in shelf.records {
            let artist=r.artist.trimmingCharacters(in:.whitespacesAndNewlines)
            let y=r.releaseYear ?? years[r.id.uuidString] ?? 0
            let year=y>0 ? String(y) : ""
            let kind=r.layout.kind.rawValue
            if !search.isEmpty && ![r.album,artist,year,kind].joined(separator:" ").localizedCaseInsensitiveContains(search){continue}
            let stats=order==4 || order==5 ? shelf.history.summary(r) : nil
            func field(_ n:Int)->String {
                switch n {
                case 1:return artist
                case 2:return year
                case 3:return kind
                case 4:return stats.map{String($0.plays)} ?? ""
                case 5:return stats.map{String(Int($0.wear*100000))} ?? ""
                case 6:return y>0 ? "\(y/10*10)–\(y/10*10+9)" : ""
                default:return r.album
                }
            }
            let title=group==0 ? "" : field(group)
            let key=title.lowercased()
            indexed[key,default:[]].append(Entry(record:r,title:title,value:field(order),year:year))
        }
        return indexed.keys.sorted { a,b in
            if a.isEmpty != b.isEmpty {return !a.isEmpty}
            return a.localizedStandardCompare(b) == .orderedAscending
        }.map { key in
            let items=indexed[key]!.sorted { a,b in
                if a.value.isEmpty != b.value.isEmpty {return !a.value.isEmpty}
                let cmp=a.value.localizedStandardCompare(b.value)
                if cmp != .orderedSame {return cmp == (descending ? .orderedDescending : .orderedAscending)}
                return a.record.album.localizedStandardCompare(b.record.album) == .orderedAscending
            }
            let title=key.isEmpty ? t("Unknown","Не указано","Sin datos","未知") : items[0].title
            return ShelfSection(id:key,title:title,items:items)
        }
    }
    // Legacy albums keep their original files. Index the first track once, off the UI thread.
    private func indexYears() async {
        let store=UserDefaults.standard
        var cache=store.dictionary(forKey:"shelf.years") as? [String:Int] ?? [:]
        let records=shelf.records
        let ids=Set(records.map{$0.id.uuidString})
        cache=cache.filter{ids.contains($0.key)}
        years=cache
        for r in records where r.releaseYear==nil && cache[r.id.uuidString]==nil {
            guard !Task.isCancelled else {return}
            if let url=r.files.first {
                let year=await Edition.taggedYear(url)
                guard !Task.isCancelled else {return}
                cache[r.id.uuidString]=year ?? 0
            }
        }
        years=cache
        store.set(cache,forKey:"shelf.years")
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                if shelf.records.isEmpty {
                    VStack(spacing:18) {
                        Image(systemName:"opticaldisc").font(.system(size:72,weight:.thin)).foregroundStyle(.tint)
                        Text(t("Your first pressing","Первая пластинка","Tu primer disco","第一张唱片")).font(.title2).fontDesign(.serif)
                        Text(t("Import a discography folder or save your queue. Tracks are copied to this Mac.",
                               "Добавьте папку с дискографией или сохраните очередь. Треки скопируются на этот Mac.",
                               "Guarda un álbum o la cola como disco. Las pistas se copian al dispositivo.","把专辑或队列保存为唱片。曲目会复制到此设备。"))
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        addMenu.buttonStyle(.borderedProminent)
                    }.padding(32)
                } else {
                    let sections=groups
                    if sections.isEmpty {
                        ContentUnavailableView.search(text:search)
                    } else if group==0 {
                        albumGrid(sections[0].items)
                    } else {
                        LazyVGrid(columns:columns,alignment:.leading,spacing:24) {
                            ForEach(sections) { section in
                                NavigationLink(value:section.id) {
                                    folderTile(section)
                                }.buttonStyle(.plain)
                            }
                        }.padding(20)
                    }
                }
            }
            .navigationDestination(for:String.self) { key in
                if let section=groups.first(where:{$0.id==key}) {
                    ScrollView { albumGrid(section.items) }
                        .navigationTitle(section.title)
                        .toolbar { ToolbarItem(placement:.primaryAction){ sortMenu } }
                } else {
                    ContentUnavailableView.search(text:search)
                }
            }
            .navigationTitle(t.shelf)
            .searchable(text:$search)
            .task(id:shelf.records.map(\.id)) { await indexYears() }
            .toolbar {
                ToolbarItem(placement:.cancellationAction){ Button(t("Close","Закрыть","Cerrar","关闭")) { dismiss() } }
                ToolbarItem(placement:.automatic){ arrangement }
                ToolbarItem(placement:.automatic) {
                    Button(t.historyTitle,systemImage:"clock.arrow.circlepath") {
                        p.flushListening()
                        historyRecords=shelf.records
                    }.help(t.historyTitle)
                }
                ToolbarItem(placement:.primaryAction){ addMenu }
            }
            .disabled(shelf.busy)
            .overlay { if shelf.busy { VStack { ProgressView();Text(progress).lineLimit(1);Button(t.cancel) { task?.cancel() } }.padding(26).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)) } }
        }
        .onAppear { p.flushListening() }
        .interactiveDismissDisabled(shelf.busy)
        .sheet(isPresented:Binding(get:{historyRecords != nil},set:{if !$0 {historyRecords=nil}})) {
            HistoryView(records:historyRecords ?? [],history:shelf.history,t:t)
        }
        .sheet(item:$editor){ item in
            ReleaseEditor(record:item,t:t){ updated in
                shelf.update(updated)
            }
        }
        .confirmationDialog(t("Split by album tags","Разделить по тегам альбомов","Dividir por álbum","按专辑标签拆分"),isPresented:Binding(get:{regroup != nil},set:{if !$0 {regroup=nil}}),presenting:regroup){ record in
            Button(t("Create separate copies","Создать отдельные копии","Crear copias","创建副本")){split(record)}
        } message:{ _ in
            Text(t("This keeps the original record.","Исходная пластинка сохранится.","Se conservará el disco original.","原唱片将予以保留。"))
        }
        .alert(t.shelf,isPresented:$confirmFolder){
            Button(t("Import","Импортировать","Importar","导入")){save()}
            Button(t.cancel,role:.cancel){}
        } message:{Text(t("Copy albums from this folder and its subfolders. Disc folders stay together.","Альбомы из папки и подпапок будут скопированы в коллекцию. Диски одного издания останутся вместе.","Se copiarán los álbumes de todas las subcarpetas. Los discos de una edición se agruparán.","复制所有子文件夹的专辑，同一专辑的多张唱片会合并。"))}
        .sheet(isPresented:$server) { ServerView(t:t) { items,client in
            server=false;folder=false;urls=[]
            save(items:items,client:client)
        }.frame(width:530,height:540) }
        .fileImporter(isPresented:$picker,allowedContentTypes:folder ? [.folder] : [.audio],allowsMultipleSelection:!folder) { result in
            do { urls=try result.get(); if folder { confirmFolder = !urls.isEmpty } else { editing = !urls.isEmpty } }
            catch { shelf.failure=error.localizedDescription }
        }
        .alert(t.add,isPresented:$editing) {
            TextField(t("Album","Альбом","Álbum","专辑"),text:$name)
            TextField(t("Artist","Исполнитель","Artista","艺人"),text:$artist)
            Button(t.save){save()}
            Button(t.cancel,role:.cancel){}
        } message:{Text(t("Blank fields use file tags. Tracks will be copied.","Пустые поля заполнятся из тегов. Треки будут скопированы.","Se usarán las etiquetas para los campos vacíos. Se copiarán las pistas.","空白字段将使用文件标签。将复制曲目。"))}
        .alert("Vinyl Tone",isPresented:Binding(get:{shelf.failure != nil},set:{if !$0 {shelf.failure=nil}})) {
            Button("OK"){}
        } message: { Text(shelf.failure ?? "") }
        .confirmationDialog(t.remove,isPresented:Binding(get:{deletion != nil},set:{if !$0 {deletion=nil}}),presenting:deletion) { record in
            Button(t.remove,role:.destructive){
                if p.tracks.contains(where:{$0.deletingLastPathComponent().path == record.directory.path}) { p.stopFiles() }
                shelf.remove(record)
                dismiss()
            }
        }
    }

    private var addMenu:some View {
        Menu {
            if !p.tracks.isEmpty {
                Button(t("Current queue","Текущая очередь","Cola actual","当前队列"),systemImage:"list.bullet") {
                    folder=false;urls=p.tracks;editing=true
                }
            }
            Button(t("Audio files","Аудиофайлы","Archivos de audio","音频文件"),systemImage:"music.note") {folder=false;picker=true}
            Button(t("Folder or NAS","Папка или NAS","Carpeta o NAS","文件夹或 NAS"),systemImage:"folder") {folder=true;picker=true}
            Button("WebDAV · Jellyfin",systemImage:"externaldrive.connected.to.line.below"){server=true}
        } label:{ Label(t.add,systemImage:"plus") }
    }

    private func detail(_ record:Edition) -> some View {
        List {
            VStack(spacing:12) {
                ZStack {
                    Circle().fill(Color(rgb:Pressing(rawValue:record.pressing)?.pigment ?? 0x181818))
                        .overlay(Circle().stroke(.secondary,lineWidth:1))
                        .overlay(Circle().fill(.orange).padding(62)).offset(x:40)
                    ShelfArt(record:record).offset(x:-40)
                }.frame(width:180,height:180)
                Text(record.album).font(.title2).fontDesign(.serif)
                Text(record.artist).foregroundStyle(.secondary)
                Button(t.historyTitle,systemImage:"clock.arrow.circlepath") {
                    p.flushListening()
                    historyRecords=[record]
                }.buttonStyle(.link)
                Button(record.format,systemImage:"slider.horizontal.3"){ editor=record }
                    .disabled(p.edition?.id==record.id)
                    .help(t("Edit format when the record is off the deck","Для смены формата снимите пластинку с проигрывателя","Retire el disco para editar el formato","请先移除正在播放的唱片"))
            }.frame(maxWidth:.infinity).listRowBackground(Color.clear)
            ForEach(record.sides,id:\.self) { b in
                if !record.side(b).isEmpty {
                    Section {
                        ForEach(Array(record.side(b)),id:\.self) { i in
                            Button {
                                pressing=Pressing(rawValue:record.pressing) ?? .black
                                p.play(record,side:b,track:i-record.side(b).lowerBound)
                                dismiss()
                            } label:{
                                HStack {
                                    Text("\(Cut.letter(b))\(i-record.side(b).lowerBound+1)").font(.caption.monospaced()).foregroundStyle(.secondary)
                                    Text(record.files[i].deletingPathExtension().lastPathComponent.dropFirst(4)).lineLimit(2)
                                    Spacer()
                                    let seconds=Int(record.durations[i])
                                    Text(String(format:"%d:%02d",seconds/60,seconds%60)).font(.caption.monospacedDigit())
                                }
                            }
                        }
                    } header: {
                        DiscWearLabel(record:record,side:b,history:shelf.history,t:t)
                    }
                }
            }
            if record.tracks.count>1 {
                Button(t("Split by album tags","Разделить по тегам альбомов","Dividir por álbum","按专辑标签拆分")){regroup=record}
            }
            Button(t.remove,role:.destructive){deletion=record}
        }
    }

    private func split(_ record:Edition) {
        shelf.busy=true;progress=""
        task=Task { @MainActor in
            defer {shelf.busy=false;task=nil}
            do {
                let groups=try await Discography.groups(record.files,root:record.directory)
                guard groups.count>1 else {
                    shelf.failure=t("No separate albums found. Import the original folder.","Разные альбомы в тегах не найдены. Добавьте исходную папку.","Importa la carpeta original. No hay álbumes distintos en las etiquetas.","无法识别不同专辑，请导入原始文件夹。")
                    return
                }
                for group in groups {
                    progress=group.title
                    let copy=try await Shelf.make(group.files,name:group.title,artist:group.artist,pressing:record.pressing,setup:record.setup,sound:record.sound,eq:record.eq,group:group)
                    shelf.records.append(copy)
                }
            } catch {if !Task.isCancelled {shelf.failure=error.localizedDescription}}
        }
    }

    private func save(items:[ServerTrack]=[],client:MusicServer?=nil) {
        let source=urls, folder=folder, title=name, by=artist, disc=p.disc, sound=p.settings, eq=p.equalizerOn, color=pressing.rawValue
        name="";artist="";progress="";shelf.busy=true
        task=Task { @MainActor in
            defer { shelf.busy=false; task=nil }
            do {
                let temp=URL.temporaryDirectory.appending(path:UUID().uuidString)
                defer { if client != nil { try? FileManager.default.removeItem(at:temp); Task { await client?.logout() } } }
                let batch = try await Task.detached { try folder && client == nil ? source.first.map { try MusicBatch.scan(folder:$0) } : nil }.value
                let files = try await client?.download(items,into:temp) ?? batch?.urls ?? source
                defer { withExtendedLifetime(batch){} }
                if let batch, let root=source.first {
                    let albums=try await Discography.groups(batch.urls,root:root)
                    if albums.isEmpty { throw CocoaError(.fileReadUnknown) }
                    var failed=[String]()
                    for (i,album) in albums.enumerated() {
                        try Task.checkCancellation()
                        progress="\(i+1) / \(albums.count) · "+album.title
                        do {
                            let record=try await Shelf.make(album.files,name:album.title,artist:album.artist,pressing:color,setup:disc,sound:sound,eq:eq,group:album)
                            shelf.records.append(record)
                        } catch is CancellationError {throw CancellationError()}
                        catch {failed.append(album.title+" — "+error.localizedDescription)}
                    }
                    if !failed.isEmpty {shelf.failure=failed.prefix(5).joined(separator:"\n")}
                } else {
                    let record=try await Shelf.make(files,name:title,artist:by,pressing:color,setup:disc,sound:sound,eq:eq)
                    shelf.records.insert(record,at:0)
                }
            } catch { if !Task.isCancelled { shelf.failure=error.localizedDescription } }
        }
    }
}

struct ServerView:View {
    let t:Copy
    let add:([ServerTrack],MusicServer)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var jelly=false
    @State private var address="https://"
    @State private var user=""
    @State private var password=""
    @State private var search=""
    @State private var client:MusicServer?
    @State private var folders=[URL]()
    @State private var rows=[ServerTrack]()
    @State private var selection=Set<URL>()
    @State private var loading=false
    @State private var failed=""
    @State private var more=false
    @State private var transferred=false
    @State private var job:Task<Void,Never>?
    var body:some View {
        NavigationStack {
            Form {
                if client == nil {
                    Picker("",selection:$jelly){Text("WebDAV").tag(false);Text("Jellyfin").tag(true)}.pickerStyle(.segmented)
                    TextField("https://",text:$address).autocorrectionDisabled()
                    TextField(t("Username","Логин","Usuario","用户名"),text:$user).autocorrectionDisabled()
                    SecureField(t("Password","Пароль","Contraseña","密码"),text:$password)
                    Button(t("Connect","Подключиться","Conectar","连接")) { load([]) }
                    Text(t("HTTPS only. Credentials stay in memory for this session. Choose files you can download.",
                           "Только HTTPS. Данные входа хранятся в памяти на время сеанса. Выбирайте файлы, которые можно скачивать.",
                           "Solo HTTPS. Las credenciales se conservan en memoria durante la sesión. Elige archivos que puedas descargar.",
                           "仅支持 HTTPS。凭据仅在本次会话中保存在内存。请选择允许下载的文件。")).font(.footnote)
                } else {
                    if !folders.isEmpty { Button("↑  "+(folders.last?.lastPathComponent ?? "")) {load(Array(folders.dropLast()))} }
                    TextField(t("Filter","Фильтр","Filtrar","筛选"),text:$search)
                    ForEach(rows.filter{search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)}) { row in
                        Button {
                            if row.folder {load(folders+[row.url])}
                            else if !selection.insert(row.url).inserted {selection.remove(row.url)}
                        } label: {
                            Label(row.name,systemImage:row.folder ? "folder" : selection.contains(row.url) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    if more {Button(t("More","Ещё","Más","更多")) {load([],next:true)} }
                }
                if loading {ProgressView()}
                if !failed.isEmpty {Text(failed).foregroundStyle(.red)}
            }.disabled(loading).navigationTitle(t.server)
            .toolbar {
                ToolbarItem(placement:.cancellationAction){ Button(t.cancel){dismiss()} }
                ToolbarItem(placement:.confirmationAction){
                    if let client, !selection.isEmpty {
                        Button("\(t.add) · \(selection.count)") {
                            transferred=true
                            add(rows.filter{selection.contains($0.url)},client)
                        }.disabled(loading)
                    }
                }
            }
        }.onDisappear { job?.cancel(); if !transferred, let client { Task { await client.logout() } } }
    }
    private func load(_ path:[URL],next:Bool=false) {
        loading=true;failed=""
        job=Task { @MainActor in
            defer {loading=false}
            do {
                let source=try client ?? MusicServer(address:address,login:user,password:password,jellyfin:jelly)
                if client==nil {try await source.signIn(user,password)}
                let entries=try await source.list(path.last,offset:next ? rows.count : 0)
                try Task.checkCancellation()
                password=""; client=source; folders=path
                if !next { selection=[]; search=""; rows=[] }
                rows.append(contentsOf:entries)
                more=jelly && entries.count==200
            } catch {failed=error.localizedDescription}
        }
    }
}
