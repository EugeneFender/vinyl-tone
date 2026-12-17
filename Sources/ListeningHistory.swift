import Foundation
import Combine

struct ListeningEntry: Codable, Identifiable {
    let id: UUID
    let track: Int
    let side: Int
    let started: Date
    var seconds: Double
    var last: Date
}

struct ListeningLog: Codable {
    var entries: [ListeningEntry] = []
    var wear: [Int:Double] = [:]

    mutating func add(id: UUID, track: Int, side: Int, started: Date, seconds: Double,
                      discDuration: Double, initialWear: Double, now: Date) {
        guard seconds.isFinite, seconds>0, discDuration>0 else { return }
        if entries.last?.id == id {
            let n=entries.count-1
            entries[n].seconds += seconds
            entries[n].last = now
        } else {
            entries.append(ListeningEntry(id:id, track:track, side:side, started:started, seconds:seconds, last:now))
        }
        let disc=side/2
        wear[disc]=min(1,(wear[disc] ?? initialWear) + 0.01*seconds/discDuration)
    }
}

// Each album owns its journal. Deleting it also deletes the listening data.
final class ListeningHistory: ObservableObject {
    private var logs=[UUID:ListeningLog]()
    private var pending=[UUID:DispatchWorkItem]()
    private var unreadable=Set<UUID>()
    private let writer=DispatchQueue(label:"app.vinyltone.history",qos:.utility)
    @Published private(set) var failure:String?
    private func file(_ record:Edition)->URL { record.directory.appending(path:"listening.json") }

    func log(_ record:Edition) -> ListeningLog {
        if let cached=logs[record.id] {return cached}
        let url=file(record)
        var value=ListeningLog()
        if FileManager.default.fileExists(atPath:url.path) {
            do {value=try JSONDecoder().decode(ListeningLog.self,from:Data(contentsOf:url))}
            catch {
                unreadable.insert(record.id)
                DispatchQueue.main.async {self.failure=error.localizedDescription}
            }
        }
        logs[record.id]=value
        return value
    }

    func summary(_ record:Edition) -> (plays:Int, wear:Double)? {
        let data=log(record)
        guard !unreadable.contains(record.id) else { return nil }
        let discs=max(1,record.layout.discs)
        let total=(0..<discs).reduce(0.0) { $0+(data.wear[$1] ?? record.setup.wear) }
        return (data.entries.count,total/Double(discs))
    }

    func wear(_ record:Edition, side:Int) -> Double {
        log(record).wear[side/2] ?? record.setup.wear
    }

    func setWear(_ value:Double, record:Edition, side:Int) {
        var data=log(record)
        data.wear[side/2]=min(1,max(0,value))
        store(data,record,coalesce:true)
    }

    func heard(_ record:Edition, side:Int, track:Int, session:UUID, since:Date, seconds:Double) -> Double {
        let a=side/2*2
        let cut=record.layout
        let duration = record.durations[cut.side(a)].reduce(0,+) + record.durations[cut.side(a+1)].reduce(0,+)
        var data=log(record)
        data.add(id:session,track:track,side:side,started:since,seconds:seconds,
                 discDuration:duration,initialWear:record.setup.wear,now:Date())
        store(data,record)
        return data.wear[side/2] ?? record.setup.wear
    }

    private func store(_ data:ListeningLog,_ record:Edition,coalesce:Bool=false) {
        objectWillChange.send()
        logs[record.id]=data
        guard !unreadable.contains(record.id) else {return}
        let url=file(record)
        pending.removeValue(forKey:record.id)?.cancel()
        let work=DispatchWorkItem { [weak self] in
            do {try JSONEncoder().encode(data).write(to:url,options:.atomic)}
            catch {
                DispatchQueue.main.async { [weak self] in self?.failure=error.localizedDescription }
            }
        }
        if coalesce {
            pending[record.id]=work
            let id=record.id
            DispatchQueue.main.asyncAfter(deadline:.now()+0.2) { [weak self] in
                guard let self, self.pending[id] === work else {return}
                self.pending[id]=nil
                self.writer.async(execute:work)
            }
        } else {writer.async(execute:work)}
    }
    func flush() {
        for item in pending.values {writer.async(execute:item)}
        pending.removeAll()
        writer.sync {}
    }
    func forget(_ id:UUID) {flush();logs[id]=nil;unreadable.remove(id)}
}
