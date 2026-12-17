import Foundation
import AVFoundation
import AudioToolbox

enum ReleaseKind: String, Codable, CaseIterable {
    case single = "Single", ep = "EP", album = "LP"
    static func detect(_ hint:String, count:Int, seconds:Double, discCount:Int=1) -> Self {
        let words=Set(hint.lowercased().split(whereSeparator:{ !$0.isLetter }).map(String.init))
        if !words.isDisjoint(with:["single","сингл","单曲"]) { return .single }
        if !words.isDisjoint(with:["ep","миньон"]) || hint.lowercased().contains("мини-альбом") { return .ep }
        if !words.isDisjoint(with:["lp","album","альбом","专辑"]) { return .album }
        if discCount>1 { return .album }
        if count <= 3 && seconds <= 12*60 { return .single }
        return count <= 6 && seconds <= 30*60 ? .ep : .album
    }
}

// Each entry is the exclusive end of a side. The order is A/B, C/D, ...
struct Cut: Codable, Equatable {
    var kind:ReleaseKind
    var inches:Int
    var ends:[Int]
    var discs:Int { (ends.count+1)/2 }
    func side(_ n:Int) -> Range<Int> {
        guard ends.indices.contains(n) else { return 0..<0 }
        return (n==0 ? 0 : ends[n-1])..<ends[n]
    }
    static func letter(_ n:Int) -> String {
        var value=n+1, result=""
        while value>0 { value-=1; result=String(UnicodeScalar(65+value%26)!)+result; value/=26 }
        return result
    }
    func valid(_ count:Int) -> Bool {
        [7,10,12].contains(inches) && ends.last==count && zip([0]+ends,ends).allSatisfy { $0 <= $1 && $1 <= count }
    }
    var trackCounts:[Int] {
        var counts: [Int] = []
        var start = 0
        for i in ends.indices where i % 2 == 1 || i == ends.count - 1 {
            let stop = ends[i]
            counts.append(stop - start)
            start = stop
        }
        return counts
    }
    static func plan(_ times:[Double], kind:ReleaseKind, discs:[Int]=[], diameter:Int?=nil, rpm:Int?=nil, fixed:Bool=false) -> (Cut,Int) {
        let total=times.reduce(0,+)
        let size=diameter ?? (kind == .album ? 12 : kind == .single && total<=720 && (times.max() ?? 0)<=360 ? 7 : total<=1200 ? 10 : 12)
        let speed=rpm ?? (kind == .album || total > (size==10 ? 960 : 1800) ? 0 : 1)
        let capacity=Double(size==7 ? (speed==1 ? 360:420) : size==10 ? (speed==1 ? 480:720) : (speed==1 ? 900:1380))
        var ends=[Int]()
        let explicit = (discs.count>1 || fixed) && discs.allSatisfy{$0>0} && discs.reduce(0,+)==times.count
        var start=0
        for count in explicit ? discs : [times.count] {
            let stop=start+count
            // Minimum number of sides needed by every suffix. Long songs stay intact.
            var minimum=[Int](repeating:0,count:count+1)
            var right=count, load=0.0
            for i in (0..<count).reversed() {
                load+=times[start+i]
                while load>capacity && right>i+1 {right-=1;load-=times[start+right]}
                minimum[i]=1+minimum[right]
            }
            let base=start
            let sides=explicit ? min(2,count) : min(count,2*((minimum[0]+1)/2))
            // Balance duration while leaving at least one track for every remaining side.
            var remaining=times[start..<stop].reduce(0,+)
            for s in 0..<sides {
                let left=sides-s
                let target=remaining/Double(left)
                var sum=times[start]; start+=1
                while start<stop-(left-1) {
                    let trial=sum+times[start]
                    if left>1 && abs(target-trial)>abs(target-sum) && (explicit || minimum[start-base]<left) {break}
                    if left>1 && !explicit && trial>capacity {break}
                    sum=trial; start+=1
                }
                ends.append(start); remaining-=sum
            }
            if ends.count%2==1 && stop<times.count { ends.append(stop) }
        }
        return (Cut(kind:kind,inches:size,ends:ends),speed)
    }
}

struct ImportGroup {
    var title:String
    var artist:String
    var files:[URL]
    var discs:[Int]
    var hint:String
    var folder:URL
    var image:URL? {
        for name in ["cover.jpg","folder.jpg","front.jpg","cover.png","folder.png"] {
            let url=folder.appending(path:name)
            if let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),info.isRegularFile==true,info.isSymbolicLink != true {return url}
        }
        return nil
    }
}

enum Discography {
    struct Track {
        let url:URL
        let folder:URL
        let album:String
        let artist:String
        let disc:Int
        let number:Int
        let hint:String
    }
    static func number(_ text:String) -> Int {
        Int(text.split(whereSeparator:{!$0.isNumber}).first ?? "") ?? 0
    }
    static func tags(_ url:URL) -> [String:String] {
        var id:AudioFileID?
        guard AudioFileOpenURL(url as CFURL,.readPermission,0,&id)==noErr, let id else {return [:]}
        defer { AudioFileClose(id) }
        var size=UInt32(MemoryLayout<CFDictionary?>.size)
        var raw:UnsafeRawPointer?
        guard AudioFileGetProperty(id,kAudioFilePropertyInfoDictionary,&size,&raw)==noErr, let raw else {return [:]}
        let dict=Unmanaged<CFDictionary>.fromOpaque(raw).takeRetainedValue()
        var result=[String:String]()
        for (key,value) in (dict as? [String:Any]) ?? [:] {
            let text=String(describing:value).trimmingCharacters(in:.whitespacesAndNewlines)
            if !text.isEmpty { result[key.lowercased().filter(\.isLetter)]=text }
        }
        return result
    }
    static func read(_ url:URL, root:URL) async -> Track {
        let tags=tags(url)
        var album=tags["album"] ?? "", artist=tags["albumartist"] ?? ""
        var disc=number(tags["discnumber"] ?? tags["disknumber"] ?? "")
        var number=number(tags["tracknumber"] ?? tags["track"] ?? "")
        var type=tags["musicbrainzalbumtype"] ?? tags["releasetype"] ?? ""
        let metadata=(try? await AVURLAsset(url:url).load(.metadata)) ?? []
        for item in metadata {
            let key=item.identifier?.rawValue.split(separator:"/").last?.lowercased() ?? ""
            if key.contains("releasetype") || key.contains("albumtype") {type=(try? await item.load(.stringValue)) ?? type}
            if key=="tpos" || key=="disk" || key=="trck" || key=="trkn" {
                let isDisc=key=="tpos" || key=="disk"
                var n=Self.number((try? await item.load(.stringValue)) ?? "")
                if let data=try? await item.load(.dataValue), data.count>=4, data.prefix(2)==Data([0,0]) {n=Int(data[2])*256+Int(data[3])}
                if n>0 { if isDisc {disc=n} else {number=n} }
            }
            if album.isEmpty && item.commonKey == .commonKeyAlbumName {album=(try? await item.load(.stringValue)) ?? ""}
            if key=="tpe2" || key=="aart" {artist=(try? await item.load(.stringValue)) ?? artist}
        }
        if artist.isEmpty {artist=tags["artist"] ?? ""}
        var folder=url.deletingLastPathComponent().standardizedFileURL
        let name=folder.lastPathComponent
        if folder.path != root.standardizedFileURL.path,
           name.range(of:#"(?i)^(?:cd|disc|disk|диск|lp)[ ._-]*\d+(?:\b.*)?$"#,options:.regularExpression) != nil {
            disc=Self.number(name)
            folder=folder.deletingLastPathComponent()
        }
        let hint=type
        return Track(url:url,folder:folder,album:album,artist:artist,disc:max(1,disc),number:number,hint:hint)
    }
    static func groups(_ files:[URL], root:URL) async throws -> [ImportGroup] {
        var tracks=[Track]()
        for url in files {
            try Task.checkCancellation()
            tracks.append(await read(url,root:root))
        }
        return group(tracks)
    }
    static func group(_ tracks:[Track]) -> [ImportGroup] {
        var result=[ImportGroup]()
        for (dir,items) in Dictionary(grouping:tracks,by:\.folder) {
            let names=Set(items.map{$0.album.lowercased()}.filter{!$0.isEmpty})
            let groups=Dictionary(grouping:items){ $0.album.isEmpty && names.count==1 ? names.first! : $0.album.lowercased() }
            for (_,group) in groups {
                let sorted=group.sorted {
                    if $0.disc != $1.disc {return $0.disc<$1.disc}
                    if $0.number != $1.number {return ($0.number==0 ? Int.max:$0.number)<($1.number==0 ? Int.max:$1.number)}
                    return $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending
                }
                let counts=Dictionary(grouping:sorted,by:\.disc).sorted{$0.key<$1.key}.map{$0.value.count}
                let title=sorted.first(where:{!$0.album.isEmpty})?.album ?? dir.lastPathComponent
                let artist=sorted.first(where:{!$0.artist.isEmpty})?.artist ?? ""
                let hint=sorted.first(where:{!$0.hint.isEmpty})?.hint ?? title+" "+dir.lastPathComponent
                result.append(ImportGroup(title:title,artist:artist,files:sorted.map(\.url),discs:counts,hint:hint,folder:dir))
            }
        }
        return result.sorted { ($0.artist+$0.title).localizedStandardCompare($1.artist+$1.title) == .orderedAscending }
    }
}
