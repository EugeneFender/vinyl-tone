import Foundation

@main struct ReleaseTests {
    static func main() async throws {
        let single=Cut.plan([195,208],kind:.single)
        precondition(single.0.inches==7 && single.1==1 && single.0.ends==[1,2])
        let ep=Cut.plan([235,235,235,235],kind:.ep)
        precondition(ep.0.inches==10 && ep.1==1)
        let lp=Cut.plan(Array(repeating:240.0,count:10),kind:.album)
        precondition(lp.0.inches==12 && lp.1==0 && lp.0.ends==[5,10])
        precondition(Cut.plan(Array(repeating:240,count:16),kind:.album).0.ends==[4,8,12,16])
        precondition(Cut.plan([100,180,110,120,100],kind:.album,discs:[1,4]).0.ends==[1,1,3,5])
        precondition(Cut.letter(26)=="AA")
        for count in 1...160 {
            let samples=(0..<count).map{Double(60+($0*133+count*37)%690)}
            let layout=Cut.plan(samples,kind:.album).0
            precondition(layout.valid(count))
            for s in layout.ends.indices {
                let range=layout.side(s)
                precondition(!range.isEmpty && samples[range].reduce(0,+)<=1380)
            }
        }
        let dir=URL(fileURLWithPath:"/test/Discography")
        func track(_ path:String,_ album:String,_ disc:Int,_ n:Int) -> Discography.Track {
            let file=dir.appending(path:path)
            return Discography.Track(url:file,folder:file.deletingLastPathComponent(),album:album,artist:"Artist",disc:disc,number:n,hint:"")
        }
        let rows=Discography.group([track("A/a","A",2,1),track("A/z","A",1,1),track("B/b","B",1,1),track("B/c","C",1,1)])
        precondition(rows.count==3 && rows[0].discs==[1,1] && rows[0].files[0].lastPathComponent=="z")
        print("Release types, physical sides, 160 track sequences and discography grouping passed")
    }
}
