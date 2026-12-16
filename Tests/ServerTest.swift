import Foundation

final class ServerFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading() {
        let url=request.url!
        var result=""
        switch url.path {
        case "/music/Users/AuthenticateByName":
            precondition(request.httpMethod=="POST")
            result=#"{"User":{"Id":"demo"},"AccessToken":"fixture"}"#
        case "/music/Items":
            precondition(request.value(forHTTPHeaderField:"Authorization")?.contains("Token=\"fixture\"")==true)
            result=#"{"Items":[{"Id":"00000000000000000000000000000001","Name":"Glass","Container":"flac","Album":"Deep"}]}"#
        case "/music/Sessions/Logout": break
        default:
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
        for jelly in [false,true] {
            let server=try MusicServer(address:"https://test.invalid/music/",login:"a",password:"b",jellyfin:jelly,config:config)
            try await server.signIn("a","b")
            let list=try await server.list()
            if jelly {precondition(list.count==1 && list.first!.url.path.hasSuffix("/Download"))}
            else {precondition(list.map(\.name)==["Album","01 Track.flac"] && list[0].folder)}
            await server.logout()
        }
        print("WebDAV filtering, deduplication, Jellyfin authentication and library listing passed")
    }
}
