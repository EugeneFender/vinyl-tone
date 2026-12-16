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

struct DiscOptions:View {
    @ObservedObject var p:Player
    let t:Copy
    let pressing:Pressing
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    Picker("RPM",selection:$p.disc.speed) {
                        ForEach(0..<3) { Text(DiscSetup.speeds[$0]).tag($0) }
                    }.pickerStyle(.segmented)
                } header:{ Text("RPM") } footer:{
                    Text(t("Changes rotation and surface sounds. The track keeps its pitch.",
                           "Меняет вращение и звуки поверхности. Тональность трека сохраняется.",
                           "Cambia el giro y el ruido de superficie sin alterar el tono.","改变转速和表面噪声，保持原有音高。"))
                }
                Section(t("Cartridge","Звукосниматель","Cápsula","唱头")) {
                    Picker("",selection:$p.disc.pickup) {
                        Text(t("Flat","Нейтральный","Neutra","中性")).tag(0)
                        Text("MM").tag(1)
                        Text("MC").tag(2)
                    }.pickerStyle(.segmented)
                    Text(t("MM softens treble. MC keeps more channel separation.",
                           "MM смягчает высокие частоты. MC сильнее разделяет каналы.",
                           "MM suaviza los agudos. MC separa más los canales.","MM 柔化高频，MC 的声道分离度更高。")).font(.footnote)
                }
                Section {
                    HStack {
                        Text(t("Surface wear","Износ","Desgaste","磨损"))
                        Spacer()
                        Text(p.disc.wear,format:.percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                    Slider(value:$p.disc.wear,in:0...1)
                    Button(t("Clean record","Почистить пластинку","Limpiar disco","清洁唱片"),systemImage:"paintbrush") {
                        withAnimation { p.disc.wear = 0 }
                    }
                }
                if var record=p.edition {
                    Button(t("Save sound and finish for this record","Запомнить звук и цвет пластинки","Guardar sonido y acabado","保存声音和唱片外观")) {
                        record.sound=p.settings;record.eq=p.eq;record.setup=p.disc;record.pressing=pressing.rawValue
                        p.shelf.update(record)
                        p.edition=record
                        dismiss()
                    }
                }
            }.navigationTitle(t.deck).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("OK"){ dismiss() } }
        }.sensoryFeedback(.selection,trigger:p.disc.speed)
    }
}

struct ShelfView:View {
    @ObservedObject var p:Player
    @ObservedObject var shelf:Shelf
    @Binding var pressing:Pressing
    let t:Copy
    @Environment(\.dismiss) private var dismiss
    @State private var search=""
    @State private var folder=false
    @State private var picker=false
    @State private var server=false
    @State private var deletion: Edition?
    @State private var task:Task<Void,Never>?
    @State private var name=""
    @State private var artist=""
    @State private var editing=false
    @State private var urls=[URL]()
    private var rows:[Edition] {
        shelf.records.filter { search.isEmpty || ($0.album+" "+$0.artist).localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                if shelf.records.isEmpty {
                    VStack(spacing:18) {
                        Image(systemName:"opticaldisc").font(.system(size:72,weight:.thin)).foregroundStyle(.tint)
                        Text(t("Your first pressing","Первая пластинка","Tu primer disco","第一张唱片")).font(.title2).fontDesign(.serif)
                        Text(t("Save an album or the current queue as a record. Tracks are copied to this device.",
                               "Сохраните альбом или очередь как пластинку. Треки копируются на устройство.",
                               "Guarda un álbum o la cola como disco. Las pistas se copian al dispositivo.","把专辑或队列保存为唱片。曲目会复制到此设备。"))
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        addMenu.buttonStyle(.borderedProminent)
                    }.padding(32)
                } else {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:142,maximum:240),spacing:22)],alignment:.leading,spacing:24) {
                        ForEach(rows) { record in
                            NavigationLink {
                                detail(record)
                            } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    ShelfArt(record:record).padding(.bottom,6)
                                    Text(record.album).font(.headline).fontDesign(.serif)
                                    Text(record.artist.isEmpty ? record.serial : record.artist).font(.caption).foregroundStyle(.secondary)
                                }.lineLimit(1)
                            }.buttonStyle(.plain)
                        }
                    }.padding(20)
                }
            }
            .navigationTitle(t.shelf)
            .searchable(text:$search)
            .toolbar {
                ToolbarItem(placement:.cancellationAction){ Button(t("Close","Закрыть","Cerrar","关闭")) { dismiss() } }
                ToolbarItem(placement:.primaryAction){ addMenu }
            }
            .disabled(shelf.busy)
            .overlay { if shelf.busy { VStack { ProgressView();Button(t.cancel) { task?.cancel() } }.padding(26).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)) } }
        }
        .interactiveDismissDisabled(shelf.busy)
        .sheet(isPresented:$server) { ServerView(t:t) { items,client in
            server=false
            save(items:items,client:client)
        } }
        .fileImporter(isPresented:$picker,allowedContentTypes:folder ? [.folder] : [.audio],allowsMultipleSelection:!folder) { result in
            do { urls=try result.get(); editing = !urls.isEmpty }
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
                if p.queue.contains(where:{$0.deletingLastPathComponent().path == record.directory.path}) { p.clearQueue() }
                shelf.remove(record)
                dismiss()
            }
        }
    }

    private var addMenu:some View {
        Menu {
            if !p.queue.isEmpty {
                Button(t("Current queue","Текущая очередь","Cola actual","当前队列"),systemImage:"list.bullet") {
                    folder=false;urls=p.queue;editing=true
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
                Text(record.serial+"   /   "+DiscSetup.speeds[record.setup.speed]+" RPM").font(.caption.monospaced())
            }.frame(maxWidth:.infinity).listRowBackground(Color.clear)
            ForEach([false,true],id:\.self) { b in
                if !record.side(b).isEmpty {
                    Section(b ? "B":"A") {
                        ForEach(Array(record.side(b)),id:\.self) { i in
                            Button {
                                pressing=Pressing(rawValue:record.pressing) ?? .black
                                p.play(record,b:b,track:i-record.side(b).lowerBound)
                                dismiss()
                            } label:{
                                HStack {
                                    Text("\(b ? "B":"A")\(i-record.side(b).lowerBound+1)").font(.caption.monospaced()).foregroundStyle(.secondary)
                                    Text(record.files[i].deletingPathExtension().lastPathComponent.dropFirst(4)).lineLimit(2)
                                    Spacer()
                                    let seconds=Int(record.durations[i])
                                    Text(String(format:"%d:%02d",seconds/60,seconds%60)).font(.caption.monospacedDigit())
                                }
                            }
                        }
                    }
                }
            }
            Button(t.remove,role:.destructive){deletion=record}
        }.navigationBarTitleDisplayMode(.inline)
    }

    private func save(items:[ServerTrack]=[],client:MusicServer?=nil) {
        let source=urls, folder=folder, title=name, by=artist, disc=p.disc, sound=p.settings, eq=p.eq, color=pressing.rawValue
        name="";artist="";shelf.busy=true
        task=Task { @MainActor in
            defer { shelf.busy=false; task=nil }
            do {
                let temp=URL.temporaryDirectory.appending(path:UUID().uuidString)
                defer { if client != nil { try? FileManager.default.removeItem(at:temp); Task { await client?.logout() } } }
                let batch = try await Task.detached { try folder && client == nil ? source.first.map { try MusicBatch.scan(folder:$0) } : nil }.value
                let files = try await client?.download(items,into:temp) ?? batch?.urls ?? source
                defer { withExtendedLifetime(batch){} }
                let record=try await Shelf.make(files,name:title,artist:by,pressing:color,setup:disc,sound:sound,eq:eq)
                shelf.records.insert(record,at:0)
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
                    TextField("https://",text:$address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(t("Username","Логин","Usuario","用户名"),text:$user).textInputAutocapitalization(.never).autocorrectionDisabled()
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
            }.disabled(loading).navigationTitle(t.server).navigationBarTitleDisplayMode(.inline)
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
