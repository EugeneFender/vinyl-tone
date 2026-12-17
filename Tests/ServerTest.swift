import Foundation

final class ServerFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading() {
        let url=request.url!
        var result=""
        switch url.path(percentEncoded:false) {
        case "/music/Users/AuthenticateByName":
            precondition(request.httpMethod=="POST")
            result=#"{"User":{"Id":"demo"},"AccessToken":"fixture"}"#
        case "/music/Items":
            precondition(request.value(forHTTPHeaderField:"Authorization")?.contains("Token=\"fixture\"")==true)
            result=#"{"Items":[{"Id":"00000000000000000000000000000001","Name":"Glass","Container":"flac","Album":"Deep"}]}"#
        case "/music/01 Track.flac", "/music/Items/00000000000000000000000000000001/Download":
            precondition(request.httpMethod=="GET")
            let header=request.value(forHTTPHeaderField:"Authorization") ?? ""
            precondition(url.path.hasSuffix("Download") ? header.contains("fixture") : header=="Basic YTpi")
            result="mock FLAC payload"
        case "/music/Sessions/Logout": break
        case "/music/", "/music":
            precondition(request.httpMethod=="PROPFIND" && request.value(forHTTPHeaderField:"Depth")=="1")
            result="""
            <d:multistatus xmlns:d="DAV:">
            <d:response><d:href>/music/</d:href></d:response>
            <d:response><d:href>/music/Album/</d:href><d:collection/></d:response>
            <d:response><d:href>/music/01%20Track.flac</d:href></d:response>
            <d:response><d:href>/music/01%20Track.flac</d:href></d:response>
            <d:response><d:href>https://other.invalid/song.wav</d:href></d:response>
            <d:response><d:href>/music/../secret.wav</d:href></d:response>
            <d:response><d:href>/music/notes.txt</d:href></d:response>
            </d:multistatus>
            """
        default: preconditionFailure("Unexpected fixture request: \(request.httpMethod ?? "?") \(url.absoluteString)")
        }
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(result.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}
@main struct Tests {
    static func main() async throws {
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[ServerFixture.self]
        for (jelly,base) in [(false,"music/"),(true,"music/"),(true,"music"),(true,"music//")] {
            let server=try MusicServer(address:"https://test.invalid/\(base)",login:"a",password:"b",jellyfin:jelly,config:config)
            try await server.signIn("a","b")
            let list=try await server.list()
            if jelly {precondition(list.count==1 && list.first!.url.path.hasSuffix("/Download"))}
            else {precondition(list.map(\.name)==["Album","01 Track.flac"] && list[0].folder)}
            let folder=URL.temporaryDirectory.appending(path:UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:folder) }
            let track=list.last!
            let files=try await server.download([track,track],into:folder)
            precondition(files.count==2 && files[0] != files[1])
            for file in files {
                let payload=try Data(contentsOf:file)
                precondition(file.lastPathComponent==track.name && payload==Data("mock FLAC payload".utf8))
            }
            for address in ["https://other.invalid/music/test.flac", "https://test.invalid/music/../private.mp3", "http://test.invalid/music/test.wav"] {
                precondition(!server.allowed(URL(string:address)!))
            }
            await server.logout()
        }
        print("WebDAV filtering, deduplication, Jellyfin authentication and duplicate file downloads passed")
    }
}
