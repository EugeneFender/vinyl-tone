import Foundation

struct ServerTrack: Identifiable, Hashable {
    let url: URL
    let name: String
    let folder: Bool
    var id: URL { url }
}

// Do not send credentials to redirects, even on the same host.
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping @Sendable (URLRequest?)->Void) { completionHandler(nil) }
}

final class MusicServer {
    let root: URL
    private let session: URLSession
    private var authorization: String
    private var userID: String?
    let jellyfin: Bool
    private let client = "MediaBrowser Client=\"Vinyl Tone\", Device=\"iOS\", DeviceId=\"\(UUID().uuidString)\", Version=\"0.6.0\""

    init(address:String, login:String, password:String, jellyfin:Bool, config:URLSessionConfiguration = .ephemeral) throws {
        guard let url = URL(string:address), url.scheme?.lowercased()=="https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { throw URLError(.badURL) }
        // Keep exactly one trailing slash on a server mounted below the host root.
        guard var parts=URLComponents(url:url,resolvingAgainstBaseURL:false) else {throw URLError(.badURL)}
        var path=parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        parts.percentEncodedPath=path+"/"
        guard let base=parts.url else {throw URLError(.badURL)}
        root=base
        self.jellyfin = jellyfin
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 30
        session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        authorization = jellyfin ? client : (login.isEmpty ? "" : "Basic "+Data((login+":"+password).utf8).base64EncodedString())
    }
    deinit { session.invalidateAndCancel() }

    func allowed(_ url:URL) -> Bool {
        let path = url.path.removingPercentEncoding ?? url.path
        let base = root.path.hasSuffix("/") ? root.path : root.path+"/"
        return url.scheme=="https" && url.host?.lowercased()==root.host?.lowercased() && url.port==root.port
          && url.user==nil && url.password==nil && url.fragment==nil && !path.contains("\\")
          && !path.split(separator:"/").contains("..") && (path==root.path || path.hasPrefix(base))
    }
    private func request(_ url:URL) throws -> URLRequest {
        guard allowed(url) else { throw URLError(.badURL) }
        var r=URLRequest(url:url)
        if !authorization.isEmpty { r.setValue(authorization,forHTTPHeaderField:"Authorization") }
        return r
    }
    private func check(_ response:URLResponse) throws {
        guard let http=response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if [401,403].contains(http.statusCode) { throw URLError(.userAuthenticationRequired) }
        guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
    }
    private func data(_ r:URLRequest) async throws -> Data {
        let (bytes,response)=try await session.bytes(for:r)
        try check(response)
        var body=Data()
        for try await byte in bytes {
            if body.count >= 8*1024*1024 { throw URLError(.dataLengthExceedsMaximum) }
            body.append(byte)
        }
        return body
    }
    func signIn(_ username:String,_ password:String) async throws {
        guard jellyfin else { return }
        var r=try request(root.appending(component:"Users").appending(component:"AuthenticateByName"))
        r.httpMethod="POST"
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.httpBody=try JSONSerialization.data(withJSONObject:["Username":username,"Pw":password])
        struct Login: Decodable { struct Account:Decodable { let Id:String }; let User:Account; let AccessToken:String }
        let reply=try JSONDecoder().decode(Login.self,from:try await data(r))
        guard !reply.AccessToken.isEmpty,reply.AccessToken.allSatisfy({$0.isLetter || $0.isNumber || "-._".contains($0)}) else { throw URLError(.cannotParseResponse) }
        authorization=client+", Token=\""+reply.AccessToken+"\""
        userID=reply.User.Id
    }
    func logout() async {
        if userID != nil, var r=try? request(root.appending(component:"Sessions").appending(component:"Logout")) {
            r.httpMethod="POST"
            _ = try? await session.data(for:r)
        }
        userID=nil
        authorization=""
        session.invalidateAndCancel()
    }
    func list(_ folder:URL? = nil, offset:Int = 0) async throws -> [ServerTrack] {
        if let userID {
            let url=root.appending(path:"Items").appending(queryItems:[
                URLQueryItem(name:"UserId",value:userID),URLQueryItem(name:"Recursive",value:"true"),
                URLQueryItem(name:"IncludeItemTypes",value:"Audio"),URLQueryItem(name:"SortBy",value:"Album,ParentIndexNumber,IndexNumber,SortName"),
                URLQueryItem(name:"Fields",value:"MediaSources"),URLQueryItem(name:"StartIndex",value:String(offset)),
                URLQueryItem(name:"Limit",value:"200")])
            struct Page:Decodable {
                struct Item:Decodable { let Id, Name:String; let Container, Album:String? }
                let Items:[Item]
            }
            let page=try JSONDecoder().decode(Page.self,from:try await data(request(url)))
            return page.Items.compactMap { item in
                guard UUID(uuidString:item.Id) != nil || (item.Id.count==32 && item.Id.allSatisfy(\.isHexDigit)) else { return nil }
                let name=[item.Album,item.Name].compactMap{$0}.joined(separator:" · ")
                let ext=item.Container?.split(separator:",").first.map(String.init) ?? "audio"
                return ServerTrack(url:root.appending(component:"Items").appending(component:item.Id).appending(component:"Download"),name:name+"."+ext,folder:false)
            }
        }
        let url=folder ?? root
        var r=try request(url)
        r.httpMethod="PROPFIND"
        r.setValue("1",forHTTPHeaderField:"Depth")
        r.setValue("application/xml",forHTTPHeaderField:"Content-Type")
        r.httpBody=Data("<propfind xmlns=\"DAV:\"><prop><resourcetype/></prop></propfind>".utf8)
        return try parseDAV(try await data(r),base:url)
    }
    func parseDAV(_ data:Data,base:URL) throws -> [ServerTrack] {
        let parser=XMLParser(data:data), index=DAVIndex()
        parser.shouldProcessNamespaces=true
        parser.shouldResolveExternalEntities=false
        parser.delegate=index
        guard parser.parse() else { throw URLError(.cannotParseResponse) }
        var seen=Set<URL>()
        return index.items.compactMap { path,isDir -> ServerTrack? in
            guard let u=URL(string:path,relativeTo:base)?.absoluteURL.standardized,allowed(u),
                  u.path != base.path,seen.insert(u).inserted,
                  isDir || MusicBatch.formats.contains(u.pathExtension.lowercased()) else { return nil }
            return ServerTrack(url:u,name:u.lastPathComponent,folder:isDir)
        }.sorted { $0.folder != $1.folder ? $0.folder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func download(_ items:[ServerTrack],into directory:URL) async throws -> [URL] {
        var urls=[URL]()
        for item in items {
            try Task.checkCancellation()
            guard !item.folder else { throw URLError(.badURL) }
            let (file,response)=try await session.download(for:request(item.url))
            try check(response)
            let folder=directory.appending(path:String(urls.count))
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let name=(item.name as NSString).lastPathComponent
            guard !["",".",".."].contains(name) else { throw URLError(.badURL) }
            let url=folder.appendingPathComponent(name)
            try FileManager.default.moveItem(at:file,to:url)
            urls.append(url)
        }
        return urls
    }
}
private final class DAVIndex:NSObject,XMLParserDelegate {
    var items=[(String,Bool)]()
    private var href="",reading=false,folder=false
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        if name=="response" { href="";folder=false }
        if name=="href" { reading=true }
        if name=="collection" { folder=true }
    }
    func parser(_ parser:XMLParser,foundCharacters text:String) { if reading { href+=text } }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
        if name=="href" { reading=false }
        if name=="response" && !href.isEmpty { items.append((href.trimmingCharacters(in:.whitespacesAndNewlines),folder)) }
    }
}
