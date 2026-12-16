import SwiftUI
import WidgetKit

struct Entry: TimelineEntry { let date:Date }
struct Provider: TimelineProvider {
    func placeholder(in context:Context) -> Entry { Entry(date:Date()) }
    func getSnapshot(in context:Context,completion:@escaping (Entry)->Void){completion(placeholder(in:context))}
    func getTimeline(in context:Context,completion:@escaping (Timeline<Entry>)->Void){
        completion(Timeline(entries:[placeholder(in:context)],policy:.never))
    }
}
private func word(_ en:String,_ ru:String,_ es:String,_ zh:String) -> String {
    switch Locale.current.language.languageCode?.identifier {
    case "ru":ru
    case "es":es
    case "zh":zh
    default:en
    }
}
private struct RecordFace: View {
    @Environment(\.widgetFamily) var family
    var body: some View {
        HStack(spacing:10) {
            ZStack {
                Circle().fill(.black)
                Canvas { c,size in
                    let r=min(size.width,size.height)/2
                    for n in 0..<34 {
                        let radius=r*(0.4+Double(n)*0.017)
                        c.stroke(Path(ellipseIn:CGRect(x:r-radius,y:r-radius,width:2*radius,height:2*radius)),
                                 with:.color(.white.opacity(n%5==0 ? 0.3:0.13)),lineWidth:0.55)
                    }
                }
                Circle().fill(AngularGradient(colors:[.clear,.white.opacity(0.23),.clear,.clear,.white.opacity(0.14),.clear],center:.center))
                Circle().fill(Color(red:0.83,green:0.31,blue:0.15)).scaleEffect(0.38)
                Circle().fill(.black).frame(width:6,height:6)
            }.aspectRatio(1,contentMode:.fit).shadow(color:.black.opacity(0.45),radius:5,y:4)
            if family == .systemMedium {
                VStack(alignment:.leading,spacing:9){
                    Text("Vinyl Tone").font(.system(size:21,weight:.medium,design:.serif))
                    Link(destination:URL(string:"vinyltone://shelf")!){
                        Label(word("Records","Коллекция","Colección","唱片架"),systemImage:"books.vertical")
                    }
                    Link(destination:URL(string:"vinyltone://player")!){
                        Label(word("Player","Плеер","Reproductor","唱机"),systemImage:"opticaldisc")
                    }
                }.font(.subheadline).foregroundStyle(.white).minimumScaleFactor(0.65)
            }
        }
        .containerBackground(for:.widget){LinearGradient(colors:[Color(red:0.32,green:0.21,blue:0.15),Color(red:0.11,green:0.09,blue:0.09)],startPoint:.topLeading,endPoint:.bottomTrailing)}
        .widgetURL(URL(string:"vinyltone://shelf"))
    }
}
@main struct RecordWidget: Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"RecordShelf",provider:Provider()){_ in RecordFace()}
            .configurationDisplayName("Vinyl Tone")
            .description(Text(word("Open your record shelf","Открыть коллекцию","Abrir colección","打开唱片架")))
            .supportedFamilies([.systemSmall,.systemMedium])
    }
}
