import SwiftUI

extension Copy {
    var trackPlays:String {self("Track plays","Запуски треков","Reproducciones","播放次数")}
    var averageWear:String {self("Average disc wear","Средний износ пластинок","Desgaste medio de los discos","唱片平均磨损")}
    var historyTitle:String {self("Listening history","История прослушиваний","Historial de escucha","播放历史")}
    var wearTitle:String {self("Wear","Износ","Desgaste","磨损")}
    var wearHint:String {
        self("One complete play adds 1% wear to this disc. Cleaning preserves your history.",
             "Полное прослушивание добавляет 1% износа этой пластинке. Очистка сохраняет историю.",
             "Una reproducción completa suma un 1 % de desgaste al disco. Limpiarlo conserva el historial.",
             "每完整播放一张唱片增加 1% 磨损。清洁不会删除播放历史。")
    }
}

struct HistoryView:View {
    let records:[Edition]
    @ObservedObject var history:ListeningHistory
    let t:Copy
    @Environment(\.dismiss) private var dismiss
    private struct Row:Identifiable {
        let record:Edition
        let entry:ListeningEntry
        var id:UUID {entry.id}
    }
    private var rows:[Row] {
        records.flatMap { record in
            history.log(record).entries.compactMap { entry in
                record.tracks.indices.contains(entry.track) ? Row(record:record,entry:entry) : nil
            }
        }.sorted { $0.entry.last > $1.entry.last }
    }
    var body:some View {
        let entries=rows
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(t.historyTitle).font(.title2.weight(.medium)).fontDesign(.serif)
                Spacer()
                Button(t("Done","Готово","Listo","完成")){dismiss()}.keyboardShortcut(.defaultAction)
            }
            if let failure=history.failure {Text(failure).foregroundStyle(.red)}
            if entries.isEmpty {
                ContentUnavailableView(t("Play a record from your shelf","Включите пластинку из коллекции","Reproduce un disco de tu colección","请播放收藏中的唱片"),systemImage:"clock")
            } else {
                Text(t.trackPlays+"  \(entries.count)   ·   "+duration(entries.reduce(0){$0+$1.entry.seconds}))
                    .foregroundStyle(.secondary).monospacedDigit()
                ScrollView {
                    LazyVStack(spacing:10) {
                        ForEach(entries) { row in
                            HStack(spacing:12) {
                                ShelfArt(record:row.record).frame(width:42,height:42).clipped()
                                VStack(alignment:.leading,spacing:4) {
                                    Text(String((row.record.tracks[row.entry.track] as NSString).deletingPathExtension.dropFirst(4)))
                                        .fontWeight(.medium).lineLimit(1)
                                    Text([row.record.artist,row.record.album,Cut.letter(row.entry.side)].filter{!$0.isEmpty}.joined(separator:" · "))
                                        .lineLimit(1).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment:.trailing,spacing:4) {
                                    Text(duration(row.entry.seconds)).monospacedDigit()
                                    Text(row.entry.last,format:.dateTime.day().month().year().hour().minute()).font(.caption).foregroundStyle(.secondary)
                                }.fixedSize()
                            }
                            Divider()
                        }
                    }
                }
            }
            Text(t.wearHint).font(.callout).foregroundStyle(.secondary)
        }.padding(24).frame(maxWidth:640,maxHeight:.infinity)
    }
    private func duration(_ seconds:Double)->String {
        let n=Int(seconds.rounded())
        return n>=3600 ? String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60) : String(format:"%d:%02d",n/60,n%60)
    }
}

struct DiscWearLabel:View {
    let record:Edition
    let side:Int
    @ObservedObject var history:ListeningHistory
    let t:Copy
    var body:some View {
        HStack {
            Text("\(side/2+1) / \(record.layout.discs)    ·    "+Cut.letter(side))
            Spacer()
            Text(t.wearTitle+"  "+history.wear(record,side:side).formatted(.percent.precision(.fractionLength(0...1))))
                .monospacedDigit().help(t.wearHint)
        }
    }
}

struct ShelfStats:View {
    let record:Edition
    @ObservedObject var history:ListeningHistory
    let t:Copy

    var body:some View {
        let stats=history.summary(record)
        let count=stats?.plays.formatted() ?? "—"
        let wear=stats?.wear.formatted(.percent.precision(.fractionLength(0...1))) ?? "—"
        let wearTitle=record.layout.discs>1 ? t.averageWear : t.wearTitle
        let description=t.trackPlays+"  "+count+" · "+wearTitle+"  "+wear
        HStack(spacing:6) {
            Image(systemName:"play.fill").font(.system(size:9))
            Text(count)
            Circle().frame(width:2.5,height:2.5).opacity(0.65)
            Text(t.wearTitle+" "+wear)
        }
        .font(.caption.monospacedDigit().weight(.medium))
        .foregroundStyle(.secondary)
        .lineLimit(1).minimumScaleFactor(0.8)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(description)
        .help(description)
    }
}
