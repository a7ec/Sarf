import SwiftUI
import WidgetKit

enum Span: String {
    case day, week, month
    var names:[String] {
        switch self {
        case .day: return ["مصروفات اليوم","Today"]
        case .week: return ["مصروفات الأسبوع","This week"]
        case .month: return ["مصروفات الشهر","This month"]
        }
    }
}
struct Entry: TimelineEntry {
    let date:Date
    let span:Span
    let snapshot:WidgetSummary?
    let values:[Double]
    let amount:Double?
    let count:Int
    var arabic:Bool { snapshot?.language == "ar" || (snapshot == nil && Locale.current.language.languageCode?.identifier == "ar") }
    var title:String { span.names[arabic ? 0 : 1] }
    var code:String { snapshot?.currency ?? "" }
    var number:String {
        guard let amount,let snapshot else { return "—" }
        return amount.formatted(.number.precision(.fractionLength(snapshot.precision)).locale(Locale(identifier:snapshot.language)))
    }
    var caption:String {
        if snapshot == nil { return arabic ? "افتح صرفياتي" : "Open Sarf" }
        if amount == nil { return arabic ? "سعر الصرف غير متوفر" : "Rate unavailable" }
        return arabic ? "العمليات  ·  \(count)" : "Purchases  ·  \(count)"
    }
}
struct Provider: TimelineProvider {
    let span:Span
    func placeholder(in context:Context) -> Entry {
        Entry(date:Date(),span:span,snapshot:nil,values:[2,4,3,7,5,1,6],amount:nil,count:0)
    }
    func getSnapshot(in context:Context,completion:@escaping (Entry)->Void) { completion(entry(Date())) }
    func getTimeline(in context:Context,completion:@escaping (Timeline<Entry>)->Void) {
        let c = Calendar(identifier:.gregorian)
        let now = Date()
        let tomorrow = c.date(byAdding:.day,value:1,to:c.startOfDay(for:now))!
        completion(Timeline(entries:[entry(now),entry(tomorrow)],policy:.after(tomorrow)))
    }
    func entry(_ date:Date) -> Entry {
        let snapshot = WidgetSummary.location.flatMap { try? Data(contentsOf:$0) }.flatMap { try? JSONDecoder().decode(WidgetSummary.self,from:$0) }
        return entry(date, using:snapshot)
    }
    func entry(_ date:Date, using snapshot: WidgetSummary?) -> Entry {
        let c = Calendar(identifier:.gregorian)
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.calendar = c
        f.dateFormat = "yyyy-MM-dd"
        let n = span == .month ? c.component(.day,from:date) : span == .week ? (c.component(.weekday,from:date)+7-(snapshot?.firstWeekday ?? 2))%7+1 : 7
        let dates = (1...n).map { f.string(from:c.date(byAdding:.day,value:$0-n,to:date)!) }
        let keys = span == .day ? Array(dates.suffix(1)) : dates
        let unavailable = snapshot == nil || keys.contains { snapshot?.missing.contains($0) == true }
        let amount = keys.reduce(0.0) { $0 + (snapshot?.totals[$1] ?? 0) }
        let count = keys.reduce(0) { $0 + (snapshot?.counts[$1] ?? 0) }
        let bars = dates.contains { snapshot?.missing.contains($0) == true } ? [] : dates.map { snapshot?.totals[$0] ?? 0 }
        return Entry(date:date,span:span,snapshot:snapshot,values:bars,amount:unavailable ? nil : amount,count:count)
    }
}
struct Tile: View {
    @Environment(\.widgetFamily) var family
    let entry:Entry
    var bars: some View {
        let high = max(entry.values.max() ?? 0,0.001)
        return GeometryReader { geo in
            HStack(alignment:.bottom,spacing:entry.values.count > 14 ? 3 : 6) {
                ForEach(entry.values.indices,id:\.self) { i in
                    Capsule().fill(Color(red:0.16,green:0.49,blue:0.41).opacity(i == entry.values.count-1 ? 1 : 0.45))
                        .frame(maxWidth:26).frame(height:max(3,geo.size.height*CGFloat(entry.values[i]/high)))
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
        }.environment(\.layoutDirection,.leftToRight).privacySensitive()
    }
    var figure:some View {
        HStack(alignment:.firstTextBaseline,spacing:4) {
            Text(entry.number).font(.system(size:family == .accessoryRectangular ? 19 : 36,weight:.semibold,design:.rounded))
            Text(entry.code).font(.caption2.bold())
        }.lineLimit(1).minimumScaleFactor(0.35).privacySensitive().environment(\.layoutDirection,.leftToRight)
    }
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Text(entry.title+" "+entry.number+" "+entry.code).privacySensitive()
            case .accessoryCircular:
                VStack(spacing:0) {
                    Image(systemName:entry.span == .day ? "sun.max" : entry.span == .week ? "calendar.badge.clock" : "calendar")
                    Text(entry.number).font(.headline).lineLimit(1).minimumScaleFactor(0.35).privacySensitive()
                    Text(entry.code).font(.system(size:9))
                }.padding(4).background(AccessoryWidgetBackground())
            case .accessoryRectangular:
                VStack(alignment:.leading,spacing:1) { Text(entry.title).font(.caption.bold()); figure; bars }
            default:
                VStack(alignment:.leading,spacing:6) {
                    Label(entry.title,systemImage:"calendar").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
                    figure
                    Text(entry.caption).font(.caption).foregroundStyle(.secondary).privacySensitive()
                    if family != .systemSmall && !entry.values.isEmpty {
                        Text(entry.span == .day ? (entry.arabic ? "آخر ٧ أيام" : "Last 7 days") : entry.title)
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    bars
                    if family == .systemLarge || family == .systemExtraLarge {
                        HStack {
                            ForEach([Span.day,.week,.month],id:\.self) { span in
                                let item = Provider(span:span).entry(entry.date, using:entry.snapshot)
                                VStack {
                                    Text(item.title).font(.caption2)
                                    Text(item.number).font(.headline).privacySensitive()
                                }.lineLimit(1).minimumScaleFactor(0.4).frame(maxWidth:.infinity)
                            }
                        }.padding(.vertical,12).background(.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:16))
                    }
                }
            }
        }.environment(\.layoutDirection,entry.arabic ? .rightToLeft : .leftToRight)
            .containerBackground(for:.widget) { Color(uiColor:.systemBackground) }
    }
}
struct SpendingWidget {
    let span:Span
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"Sarf."+span.rawValue,provider:Provider(span:span)) { entry in Tile(entry:entry) }
            .configurationDisplayName(Text(span.names[Locale.current.language.languageCode?.identifier == "ar" ? 0 : 1]))
            .description(Text("صرفياتي · Sarf"))
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge,.accessoryInline,.accessoryCircular,.accessoryRectangular])
    }
}
struct TodayWidget: Widget {
    var body: some WidgetConfiguration { SpendingWidget(span: .day).body }
}
struct WeekWidget: Widget {
    var body: some WidgetConfiguration { SpendingWidget(span: .week).body }
}
struct MonthWidget: Widget {
    var body: some WidgetConfiguration { SpendingWidget(span: .month).body }
}
@main struct SarfWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WeekWidget()
        MonthWidget()
    }
}
