import Charts
import SwiftUI

private struct DailyPoint: Identifiable {
    let day:Int
    let amount:Double
    var id:Int { day }
}
private let jade = Color(red:0.17,green:0.49,blue:0.41)
struct CalendarScreen: View {
    @State private var highlightDay:Int?
    @State private var highlightWeek:Int?
    @State private var focusCategory:Int?
    @State private var colors = UserDefaults.standard.dictionary(forKey:"merchantTints") as? [String:Int] ?? [:]
    @AppStorage("language") private var displayLanguage = "ar"
    private func install(_ fresh:[Expense]) {
        let next = Expense.palette(fresh,saved:colors)
        if next != colors { colors = next }
        data = fresh
    }

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var month = Month(Date())
    @State private var data = [Expense]()
    @AppStorage("currency") private var currency = "AED"
    @AppStorage("grid") private var grid = false
    @State private var rates = Rates.cached
    @AppStorage("sideBinding") private var side = false
    @AppStorage("firstWeekday") private var firstWeekday = 2
    private enum StatsPage: String { case categories, overview, weeks, merchants }
    @State private var section: StatsPage = .categories

    @State private var hue = 0.42
    private func pastel(_ index:Int) -> Color {
        Color(hue:(hue + Double(index)*0.382).truncatingRemainder(dividingBy:1),saturation:0.28,brightness:0.99)
    }
    private func showStatistics() {
        hue = (hue + Double.random(in:0.17...0.83)).truncatingRemainder(dividingBy:1)
        section = .categories
        focusCategory = nil
        highlightDay = nil
        highlightWeek = nil
        overview = true
    }
    @State private var expanded = false
    @State private var choosingMonth = false
    private var paper: Color { parchment }
    @State private var overview = false
    @State private var period: SpendPeriod?
    @State private var pendingDetail: Expense?
    @AppStorage("rollingWeek") private var rollingWeek = false
    @AppStorage("rollingMonth") private var rollingMonth = false
    @State private var sort = 0
    @State private var editor: Expense?
    @State private var guide = false
    @State private var error = ""
    @State private var selected: Int? = Month.calendar.component(.day, from:Date())
    @State private var detail: Expense?
    @State private var old: Month?
    @State private var forward = true
    @State private var progress: CGFloat = 0
    @State private var previousDay = 1
    @State private var oldCurrency = ""
    @State private var queued = 0
    @State private var preview: Month?
    @GestureState private var touching = false
    @State private var tracking = false
    @State private var current = Date()
    private func rows(_ m: Month,_ code: String) -> [Expense] {
        data.filter{$0.date.hasPrefix(m.prefix)}.sorted{$0.date+$0.time > $1.date+$1.time}
    }
    private var list: [Expense] { rows(month,currency) }
    
    private var pages: some View {
        NavigationStack {
            GeometryReader { geo in
                let width = min(geo.size.width - 36,420)
                let compact = geo.size.height < MonthSheet.height(width) + width*0.17 + 395
                VStack(spacing:0) {
                    header.frame(width:width).zIndex(5)
                    if compact {
                        ScrollView {
                            summary(width)
                            book(width,compact:true)
                            transactions(width).frame(height:max(340,geo.size.height*0.65))
                        }
                    } else {
                        summary(width)
                        book(width).zIndex(1)
                        transactions(width)
                    }
                }.frame(width:width).frame(maxWidth:.infinity)
                .navigationDestination(isPresented:$overview) {
                    VStack(spacing:0) {
                        header.frame(width:width)
                        dashboard(width)
                    }.background(paper.ignoresSafeArea())
                    .toolbar(.hidden,for:.navigationBar)
                }
            }.background(paper.ignoresSafeArea()).toolbar(.hidden,for:.navigationBar)
        }
        .background(paper.ignoresSafeArea()).foregroundStyle(ink)
    }
    private var presented: some View {
        pages
        .sheet(isPresented:$choosingMonth) {
            MonthJump(month:month) { delta in
                choosingMonth = false
                guard delta != 0 else { return }
                if overview { selectMonth(delta) } else { turn(delta) }
            }
        }
        .sheet(item:$period,onDismiss:{
            if let row = pendingDetail { pendingDetail = nil; detail = row }
        }) { value in breakdown(value) }
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in
            let now = Date()
            if month == Month(current) && selected == Month.calendar.component(.day,from:current) {
                month = Month(now)
                selected = Month.calendar.component(.day,from:now)
            }
            current = now
        }
        .buttonStyle(.plain)
        .sheet(item:$editor) { item in
            Editor(item) { fresh,row in
                install(fresh)
                if let row, let d = Month.stamp.date(from:row.date+" "+row.time) {
                    guard Month(d).year >= 1996 else { return }
                    month = Month(d)
                    selected = Month.calendar.component(.day,from:d)
                }

            }
        }
        .sheet(item:$detail) { item in
            ExpenseDetails(colors:$colors,entry:item) { detail = nil; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { editor = item } }
        }
        .sheet(isPresented:$guide) { Preferences(currency:$currency) }
        .environment(\.merchantColors,colors)
    }
    private var widgetKey:String {
        "\(currency)-\(displayLanguage)-\(rates.time_last_update_unix)-\(firstWeekday)"
    }
    private var needsRates:Bool { data.contains { $0.currency != currency } }
    private func refreshRates() async {
        if needsRates { rates = await Rates.updated() }
    }
    var body: some View {
        presented
        .onChange(of:colors) { _,value in UserDefaults.standard.set(value,forKey:"merchantTints") }
        .onChange(of:month) { _,_ in highlightDay = nil; highlightWeek = nil; focusCategory = nil }
        .onChange(of:firstWeekday) { _,n in
            month = Month(month.start,firstWeekday:n)
            highlightWeek = nil
        }
        .task(id:widgetKey) { await Ledger.shared.refreshWidgets() }
        .task(id:needsRates) { await refreshRates() }
        .task { await reload() }
        .onReceive(NotificationCenter.default.publisher(for:.sarfChanged)) { _ in Task { await reload() } }
        .onChange(of:phase) { _,state in if state == .active { Task { await reload(); await refreshRates() } } }
        .alert(tr(39),isPresented:Binding(get:{!error.isEmpty},set:{_ in error=""})) {
            Button(tr(40)) { Task { await reload() } }
        } message: { Text(error) }
    }
    @MainActor func reload() async {
        do {
            let fresh = try await Ledger.shared.read()
            let now = Date()
            if Month(current) != Month(now) && month == Month(current) { month = Month(now); selected = Month.calendar.component(.day,from:now) }
            current = now
            install(fresh)

        } catch { self.error = error.localizedDescription }
    }
    var header: some View {
        ZStack {
            Text(overview ? statLabel(0) : tr(0)).font(.title3.bold())
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,52)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button { if overview { overview = false } else { guide = true } } label: {
                    toolIcon(overview ? "chevron.left" : "gearshape")
                }.accessibilityLabel(overview ? tr(0) : tr(1))
                Spacer()
                if !overview {
                    Button { showStatistics() } label: { toolIcon("chart.bar.fill") }
                        .accessibilityLabel(statLabel(0))
                }
            }.disabled(old != nil)
        }.frame(height:48).background(paper)
    }
    private func toolIcon(_ name:String) -> some View {
        Image(systemName:name).font(.system(size:17,weight:.medium))
            .foregroundStyle(evergreen)
            .frame(width:38,height:38).background(.white,in:Circle())
            .overlay(Circle().stroke(.black.opacity(0.06),lineWidth:0.6))
            .shadow(color:.black.opacity(0.07),radius:4,y:2)
            .frame(width:44,height:44).contentShape(Rectangle())
    }
    func add() {
        let day = min(selected ?? 1,month.count)
        let d = Month.calendar.date(byAdding:.day,value:day-1,to:month.start) ?? month.start
        editor = Expense(id:"",merchant:"",units:0,currency:currency,date:month.key(Month.calendar.component(.day,from:d)),time:String(Month.stamp.string(from:Date()).suffix(5)),category:"",automatic:false)
    }
    private func spendRows(_ p: SpendPeriod) -> [Expense] {
        let c = Month.calendar
        let now = c.startOfDay(for:current)
        let elapsed = (c.component(.weekday,from:now)+7-firstWeekday)%7
        let days = p == .month ? (rollingMonth ? 29 : c.component(.day,from:now)-1)
            : p == .week ? (rollingWeek ? 6 : elapsed) : 0
        let start = c.date(byAdding:.day,value:-days,to:now) ?? now
        let first = Month(start).key(c.component(.day,from:start))
        let last = Month(now).key(c.component(.day,from:now))
        return data.filter { $0.date >= first && $0.date <= last }
    }
    private func statTab(_ index:StatsPage,_ icon:String,_ title:String) -> some View {
        let active = section == index
        return Button { section = index } label: {
            VStack(spacing:5) {
                Image(systemName:icon).font(.system(size:16,weight:.medium))
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }.frame(maxWidth:.infinity,minHeight:52)
                .foregroundStyle(ink)
                .background(active ? pastel(0) : Color.clear,in:RoundedRectangle(cornerRadius:16))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func dashboard(_ width: CGFloat) -> some View {
        let items = list
        let total = rates.total(items,currency)
        return VStack(spacing:10) {
                HStack {
                    Button { if month.year > 1996 || month.number > 1 { selectMonth(-1) } } label: {
                        Image(systemName:"chevron.left").frame(width:44,height:44)
                    }.accessibilityLabel(month.next(-1).localizedName)
                    Button { choosingMonth = true } label: { MonthTitle(month:month).frame(maxWidth:.infinity) }
                    Button { if month.year < 9999 || month.number < 12 { selectMonth(1) } } label: {
                        Image(systemName:"chevron.right").frame(width:44,height:44)
                    }.accessibilityLabel(month.next(1).localizedName)
                }.environment(\.layoutDirection,.leftToRight)
            HStack(spacing:4) {
                statTab(.categories,"square.grid.2x2",languageCode == "ar" ? "الفئات" : tr(18))
                statTab(.overview,"calendar",languageCode == "ar" ? "نظرة عامة" : tr(15))
                statTab(.weeks,"chart.bar",languageCode == "ar" ? "الأسابيع" : periodText(1))
                statTab(.merchants,"storefront",languageCode == "ar" ? "التجار" : tr(13))
            }.padding(4).background(.white,in:RoundedRectangle(cornerRadius:20))
            ScrollView {
                VStack(spacing:14) {
                    VStack(spacing:12) {
                        SpendFigure(rows:items,rates:rates,code:currency,size:width*0.112)
                        if let total, !items.isEmpty {
                            comparison(items)
                            Divider()
                            HStack {
                                metric(statLabel(1),String(items.count))
                                metric(statLabel(2),String(Set(items.map(\.date)).count))
                                metric(statLabel(3),amountText(total/Double(items.count)))
                            }
                        } else {
                            Text(items.isEmpty ? tr(7) : tr(38)).foregroundStyle(.secondary)
                        }
                    }.statCard()
                    if section == .overview && items.isEmpty {
                        spendingCalendar(items).statCard()
                    } else if let total, total > 0 {
                        switch section {
                        case .weeks:
                            weeklyPanel(PurchaseWeek.report(month,items:items,rates:rates,code:currency))
                        case .merchants:
                            ranking(tr(13),Dictionary(grouping:items,by:\.colorKey))
                        case .categories:
                            distribution(items,total:total)
                            insights(items,total:total)
                        case .overview:
                            spendingCalendar(items).statCard()
                        }
                    }
                    if section == .overview && month == Month(current) {
                        VStack(spacing:12) {
                            ForEach(SpendPeriod.allCases) { p in
                                Button { period = p } label: {
                                    HStack {
                                        statLine(periodTitle(p),spendRows(p))
                                        Image(systemName:"chevron.forward").font(.caption.bold()).foregroundStyle(.secondary)
                                    }.frame(minHeight:44).contentShape(Rectangle())
                                }
                                if p != .day { Divider() }
                            }
                        }.statCard()
                    }
                }.padding(.vertical,8).padding(.bottom,28)
            }.id(month.prefix+"-"+section.rawValue).scrollIndicators(.hidden)
                .scrollClipDisabled()
                .clipShape(Rectangle().inset(by:-6))
        }.frame(width:width).frame(maxWidth:.infinity)
            .environment(\.layoutDirection,direction(languageCode))
            .animation(reduce ? nil : .easeInOut(duration:0.2),value:section)
    }

    @ViewBuilder private func comparison(_ items:[Expense]) -> some View {
        let prior = month.next(-1)
        let limit = month == Month(current) ? Month.calendar.component(.day,from:current) : month.count
        if let change = SpendingChange(month:month,through:limit,items:items,
                    previous:rows(prior,currency),rates:rates,code:currency) {
            Button { selectMonth(-1) } label: {
                HStack(spacing:6) {
                    Image(systemName:change.ratio == 0 ? "equal" : (change.ratio > 0 ? "arrow.up.right" : "arrow.down.right"))
                    Text(abs(change.ratio).formatted(.percent.precision(.fractionLength(1)).locale(appLocale)))
                        .monospacedDigit()
                    Text("1–"+String(change.days)+" "+prior.localizedName+" · "+amountText(change.previous))
                }.font(.caption.weight(.semibold))
                    .foregroundStyle(ink)
                    .padding(.vertical,8).padding(.horizontal,12)
                    .background(ink.opacity(0.045),in:Capsule())
            }
        }
    }

    private func periodTitle(_ p: SpendPeriod) -> String {
        switch p {
        case .month: return periodText(rollingMonth ? 5 : 3)
        case .week: return periodText(rollingWeek ? 6 : 4)
        case .day: return p.title
        }
    }
    private func selectMonth(_ delta: Int) {
        let target = month.next(delta)
        guard target.year >= 1996 else { return }
        highlightDay = nil
        highlightWeek = nil
        focusCategory = nil
        month = target
        selected = defaultDay(target)
    }
    private func amountText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return money(value,currency)+" "+symbol(currency)
    }
    private func metric(_ label: String,_ value: String) -> some View {
        VStack(spacing:4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.headline,design:.rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
        }.frame(maxWidth:.infinity)
    }
    private func heading(_ title: String) -> some View {
        Text(title).font(.headline).frame(maxWidth:.infinity,alignment:.leading)
    }
    private func statLine(_ label: String,_ rows: [Expense]) -> some View {
        HStack(spacing:7) {
            Text(label).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(String(rows.count)).font(.caption.bold()).padding(.horizontal,7).padding(.vertical,3)
                .background(parchment,in:Capsule())
            Spacer(minLength:2)
            Text(amountText(rates.total(rows,currency))).font(.subheadline.bold()).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.55).layoutPriority(1)
        }
    }
    private func spendingCalendar(_ rows:[Expense]) -> some View {
        let groups = Dictionary(grouping:rows,by: \.date)
        let days = (1...month.count).map { day in
            DailyPoint(day:day,amount:rates.total(groups[month.key(day)] ?? [],currency) ?? 0)
        }
        let peak = days.max { $0.amount < $1.amount }?.day ?? 1
        let day = min(max(highlightDay ?? peak,1),month.count)
        return VStack(spacing:10) {
            heading(languageCode == "ar" ? "الإنفاق اليومي" : tr(6))
            Button {
                selected = day
                overview = false
            } label: {
              HStack {
                Text(String(day)+" "+month.localizedName)
                Spacer()
                Text(amountText(days[day-1].amount)).monospacedDigit()
                Image(systemName:"chevron.forward").font(.caption)
              }.font(.subheadline.bold()).foregroundStyle(ink).frame(minHeight:44).contentShape(Rectangle())
            }
            VStack(spacing:4) {
                HStack(spacing:4) {
                    ForEach(0..<7,id:\.self) { i in
                        Text(weekdayNames[i]).font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth:.infinity)
                    }
                }
                ForEach(0..<month.weeks,id:\.self) { week in
                    HStack(spacing:4) {
                        ForEach(0..<7,id:\.self) { col in
                            let i = week*7+col-month.offset
                            if days.indices.contains(i) {
                                heatCell(days[i],peak:days[peak-1].amount,day:day)
                            } else { Color.clear.frame(maxWidth:.infinity).frame(height:38) }
                        }
                    }
                }
            }.environment(\.layoutDirection,.leftToRight)
            HStack(spacing:5) {
                Text(languageCode == "ar" ? "بدون إنفاق" : "No spending")
                ForEach(0..<5,id:\.self) { i in
                    RoundedRectangle(cornerRadius:4).fill(i == 0 ? parchment : pastel(0).opacity(Double(i)/4))
                        .frame(width:17,height:12)
                }
                Text(languageCode == "ar" ? "أعلى إنفاق" : "Highest")
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func heatCell(_ point:DailyPoint, peak:Double, day:Int) -> some View {
        let intensity = 0.18 + 0.82 * sqrt(point.amount/max(peak,0.000001))
        let active = point.day == day
        let box = RoundedRectangle(cornerRadius:10)
        return Button { highlightDay = point.day } label: {
            Text(String(point.day)).font(.system(.subheadline,design:.rounded).weight(.semibold))
                .foregroundStyle(ink)
                .frame(maxWidth:.infinity,minHeight:38)
                .background(point.amount > 0 ? pastel(0).opacity(intensity) : parchment,in:box)
                .overlay(box.stroke(active ? Color.gray : Color.clear,lineWidth:1.6))
        }.buttonStyle(.plain).accessibilityValue(amountText(point.amount))
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func weeklyPanel(_ weeks: [PurchaseWeek]) -> some View {
        let peak = weeks.compactMap(\.average).max() ?? 0
        let active = weeks.first { $0.first == highlightWeek } ?? weeks.last { $0.count > 0 } ?? weeks[0]
        return VStack(spacing:14) {
            heading(statLabel(4))
            HStack(alignment:.bottom,spacing:8) {
                ForEach(weeks,id:\.first) { week in
                    let chosen = active.first == week.first
                    let ratio = peak > 0 ? (week.average ?? 0)/peak : 0
                    Button { highlightWeek = week.first } label: {
                        VStack(spacing:8) {
                            ZStack(alignment:.bottom) {
                                Capsule().fill(parchment).frame(height:86)
                                Capsule().fill(chosen ? pastel(0) : pastel(0).opacity(0.35))
                                    .frame(height:week.count == 0 ? 0 : max(5,CGFloat(ratio)*86))
                            }.frame(width:24)
                            Text(week.first == week.last ? String(week.first) : "\(week.first)–\(week.last)")
                                .font(.system(size:12,weight:chosen ? .bold : .regular,design:.rounded))
                                .lineLimit(1).minimumScaleFactor(0.65)
                        }.frame(maxWidth:.infinity,minHeight:112).contentShape(Rectangle())
                    }.accessibilityValue(amountText(week.average)).accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }.environment(\.layoutDirection,.leftToRight)
            HStack {
                metric(statLabel(3),amountText(active.average))
                metric(statLabel(1),String(active.count))
                metric(tr(6),amountText(active.total))
            }.padding(.vertical,12).background(pastel(0).opacity(0.3),in:RoundedRectangle(cornerRadius:15))
        }.statCard()
    }
    private func distribution(_ items:[Expense],total:Double) -> some View {
        let groups = Dictionary(grouping:items) { Badge(entry:$0,size:30).index }
        let slices = groups.keys.sorted().map { id in
            DailyPoint(day:id,amount:rates.total(groups[id] ?? [],currency) ?? 0)
        }.sorted { $0.amount > $1.amount }
        let focus = slices.first { $0.day == focusCategory } ?? slices.first
        return VStack(spacing:14) {
            heading(languageCode == "ar" ? "وين صرفت أكثر؟" : tr(18))
            if let focus {
                HStack(spacing:16) {
                    Chart(slices) { slice in
                        SectorMark(angle:.value(tr(22),slice.amount),innerRadius:.ratio(0.72),
                                   outerRadius:.ratio(slice.day == focus.day ? 1 : 0.90),angularInset:1)
                            .cornerRadius(4).foregroundStyle(pastel(slice.day))
                            .accessibilityLabel(tr(29+slice.day))
                    }.frame(width:110,height:110).overlay {
                        Text((focus.amount/total).formatted(.percent.precision(.fractionLength(0)).locale(appLocale)))
                            .font(.system(.title3,design:.rounded).bold())
                    }
                    VStack(alignment:.leading,spacing:6) {
                        Text(tr(29+focus.day)).font(.headline)
                        Text(amountText(focus.amount)).font(.title3.bold()).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.55)
                        Text(statLabel(1)+" · "+String(groups[focus.day]?.count ?? 0))
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.padding(.vertical,6)
            }
            ForEach(slices) { slice in
                categoryRow(slice,rows:groups[slice.day] ?? [],total:total,active:slice.day == focus?.day)
            }
        }.statCard()
    }

    private func categoryRow(_ slice:DailyPoint,rows:[Expense],total:Double,active:Bool) -> some View {
        let tint = pastel(slice.day)
        let share = min(1,max(0,slice.amount/total))
        return Button { focusCategory = slice.day } label: {
            HStack(spacing:10) {
                Image(systemName:Badge.icons[slice.day]).frame(width:36,height:36)
                    .background(tint,in:RoundedRectangle(cornerRadius:12))
                VStack(spacing:8) {
                    HStack {
                        Text(tr(29+slice.day)).font(.subheadline.bold())
                        Spacer(minLength:2)
                        Text(amountText(slice.amount)).font(.subheadline.bold()).monospacedDigit()
                    }.lineLimit(1).minimumScaleFactor(0.55)
                    HStack {
                        ProgressView(value:share).tint(tint)
                        Text(share.formatted(.percent.precision(.fractionLength(0)).locale(appLocale)))
                            .font(.caption.weight(.medium)).monospacedDigit()
                    }
                    if active {
                        Text(statLabel(3)+" · "+amountText(slice.amount/Double(max(1,rows.count))))
                            .font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }.padding(11).background(active ? tint.opacity(0.18) : parchment.opacity(0.55),in:RoundedRectangle(cornerRadius:17))
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
    private func insights(_ items:[Expense],total:Double) -> some View {
        let days = Dictionary(grouping:items,by: \.date)
        let peak = days.keys.sorted().max { (rates.total(days[$0] ?? [],currency) ?? 0) < (rates.total(days[$1] ?? [],currency) ?? 0) }
        let frequent = Dictionary(grouping:items,by: \.colorKey).values.max { $0.count < $1.count }
        return VStack(alignment:.leading,spacing:12) {
            if let peak, let day = Int(peak.suffix(2)), let rows = days[peak] {
                Button {
                    selected = day
                    overview = false
                } label: {
                    VStack(alignment:.leading,spacing:6) {
                        heading(languageCode == "ar" ? "أي يوم صرفت أكثر؟" : "Highest spending day")
                        HStack {
                            statLine(String(day)+" "+month.localizedName,rows)
                            Image(systemName:"chevron.forward").font(.caption)
                        }
                    }.padding(12).background(pastel(1).opacity(0.33),in:RoundedRectangle(cornerRadius:16))
                }
            }
            if let frequent, frequent.count > 1, let seller = frequent.first {
                heading(languageCode == "ar" ? "منو أكثر تاجر اشتريت منه؟" : "Most frequent merchant")
                statLine(seller.merchant,frequent)
                Divider()
            }
            HStack {
                Text(languageCode == "ar" ? "متوسط يوم الشراء" : "Average per spending day")
                Spacer()
                Text(amountText(total/Double(max(1,days.count)))).bold()
            }.font(.subheadline)
        }.statCard()
    }
    private func ranking(_ title: String,_ groups: [String:[Expense]]) -> some View {
        let totals = groups.mapValues { rates.total($0,currency) ?? -1 }
        let keys = groups.keys.sorted {
            let lhs = totals[$0] ?? -1, rhs = totals[$1] ?? -1
            return lhs == rhs ? $0 < $1 : lhs > rhs
        }
        let sum = totals.values.reduce(0,+)
        return VStack(spacing:12) {
            heading(title == tr(13) && languageCode == "ar" ? "أعلى التجار حسب الإنفاق" : title)
            ForEach(keys,id:\.self) { key in
                if let rows = groups[key],let first = rows.first {
                    HStack {
                        Badge(entry:first,size:30)
                        VStack(spacing:7) {
                            statLine(first.merchant,rows)
                            ProgressView(value:(totals[key] ?? 0)/max(sum,0.000001))
                                .tint(merchantTint(colors[key] ?? 0))
                        }
                    }
                }
            }
        }.statCard()
    }
    private func breakdown(_ p: SpendPeriod) -> some View {
        let rows = spendRows(p).sorted { $0.date+$0.time > $1.date+$1.time }
        return NavigationStack {
            ScrollView {
                LazyVStack(spacing:10) {
                    SpendFigure(rows:rows,rates:rates,code:currency,size:40).padding(.bottom,10)
                    if rows.isEmpty { Text(tr(7)).foregroundStyle(.secondary) }
                    ForEach(rows) { row in
                        Button { pendingDetail = row; period = nil } label: {
                            HStack {
                                Badge(entry:row,size:36)
                                VStack(alignment:.leading) {
                                    Text(row.merchant).font(.headline)
                                    Text(row.date+" · "+row.time).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(row.price).font(.subheadline.bold()).minimumScaleFactor(0.55)
                            }.lineLimit(1).padding(14).background(.white,in:RoundedRectangle(cornerRadius:16))
                        }
                    }
                }.padding(18)
            }.background(parchment).navigationTitle(periodTitle(p)).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr(21)) { period = nil } }
        }.tint(ink).buttonStyle(.plain).environment(\.layoutDirection,direction(languageCode))
            .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }
    func summary(_ width: CGFloat) -> some View {
        VStack(spacing:7) {
            dayHeader(filtered)
            Button { showStatistics() } label: {
                HStack(spacing:8) {
                    Image(systemName:"chart.bar.fill").font(.caption.bold()).foregroundStyle(evergreen)
                        .frame(width:26,height:26).background(.white.opacity(0.82),in:Circle())
                    Text(languageCode == "ar" ? "إجمالي " + month.localizedName : tr(6)+" · "+month.localizedName)
                        .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
                    Spacer(minLength:2)
                    SpendFigure(rows:list,rates:rates,code:currency,size:21)
                    Image(systemName:"chevron.forward").font(.caption2.bold()).foregroundStyle(.secondary)
                }.padding(.horizontal,14).frame(minHeight:44)
                 .background(mintWash,in:RoundedRectangle(cornerRadius:16,style:.continuous))
                 .environment(\.layoutDirection,direction(languageCode))
            }.buttonStyle(.plain).disabled(old != nil).accessibilityHint(statLabel(0))
        }.padding(7).padding(.top,5)
         .background(.white,in:RoundedRectangle(cornerRadius:23,style:.continuous))
         .overlay(RoundedRectangle(cornerRadius:23,style:.continuous).stroke(ink.opacity(0.055),lineWidth:1))
         .shadow(color:ink.opacity(0.055),radius:10,y:5)
         .padding(.top,6)
         .padding(.bottom,side ? 15 : 23)
    }
    func turn(_ n: Int) {
        if old != nil { queued = n; return }
        let target = month.next(n)
        guard (1996...9999).contains(target.year) else { return }
        if reduce {
            month = target
            selected = defaultDay(target)
            return
        }
        beginTurn(target,forward:n > 0)
        Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(17))
            finishTurn(true)
        }
    }
    private func defaultDay(_ target: Month) -> Int {
        target == Month(current) ? Month.calendar.component(.day,from:current) : 1
    }
    private func beginTurn(_ target: Month,forward direction: Bool) {
        previousDay = selected ?? 1
        old = month
        oldCurrency = currency
        forward = direction
        preview = target
        progress = 0
    }
    private func finishTurn(_ commit: Bool) {
        guard let target = preview else { return }
        tracking = false
        if commit {
            month = target
            selected = defaultDay(target)
        }
        let remaining = Double(commit ? 1-progress : progress)
        let duration = max(0.16,remaining * (side ? 0.72 : 0.64))
        let curve: Animation = progress == 0 ? .easeInOut(duration:duration) : .easeOut(duration:duration)
        withAnimation(curve,completionCriteria:.removed) {
            progress = commit ? 1 : 0
        } completion: {
            old = nil
            preview = nil
            progress = 0
            let pending = queued
            queued = 0
            if pending != 0 { turn(pending) }
        }
    }
    private func pageDrag(_ width: CGFloat,horizontal:Bool) -> some Gesture {
        DragGesture(minimumDistance:12,coordinateSpace:.local)
            .updating($touching) { _,state,_ in state = true }
            .onChanged { v in
                guard !reduce else { return }
                let x = horizontal ? v.translation.width : v.translation.height
                let cross = horizontal ? v.translation.height : v.translation.width
                if !tracking {
                    guard old == nil, abs(x) > max(10,abs(cross)*1.2) else { return }
                    let target = month.next(x < 0 ? 1 : -1)
                    guard (1996...9999).contains(target.year) else { return }
                    beginTurn(target,forward:x < 0)
                    tracking = true
                }
                progress = min(1,max(0,(forward ? -x : x)/max(1,width)))
            }
            .onEnded { v in
                let x = horizontal ? v.translation.width : v.translation.height
                let cross = horizontal ? v.translation.height : v.translation.width
                if tracking {
                    let predicted = horizontal ? v.predictedEndTranslation.width : v.predictedEndTranslation.height
                    let projection: CGFloat = forward ? -predicted : predicted
                    let commit = progress > 0.06 && projection > width*0.15 && (progress >= 0.48 || projection > width*0.5)
                    finishTurn(commit)
                } else if reduce && abs(x) > max(45,abs(cross)*1.2) {
                    turn(x < 0 ? 1 : -1)
                }
            }
    }
    func page(_ m: Month,_ w: CGFloat,_ code: String) -> some View {
        let day = m == old ? previousDay : (m == month ? (selected ?? 1) : defaultDay(m))
        return MonthSheet(side:side,month:m,width:w,today:m.key(min(day,m.count)),entries:Dictionary(grouping:rows(m,code),by: \.date),turn:{ turn($0) },jump:{ if old == nil { choosingMonth = true } },goToday:returnToToday,showToday:m != Month(current) || day != defaultDay(m)) { day in
            guard old == nil else { return }
            withAnimation(reduce ? nil : .easeInOut(duration:0.18)) { selected = day }
        }
    }
    func book(_ w: CGFloat,compact:Bool = false) -> some View {
        let height = MonthSheet.height(w)
        return ZStack(alignment:.top) {
            if !side { ForEach([6,3],id:\.self) { y in
                RoundedRectangle(cornerRadius:21).fill(Color(white:0.96))
                    .overlay(RoundedRectangle(cornerRadius:21).stroke(Color.black.opacity(0.08),lineWidth:0.6))
                    .padding(.horizontal,CGFloat(y)/2).offset(y:CGFloat(y))
            }
            }
            if let old,let preview {
                let top = forward ? old : preview
                page(forward ? preview : old,w,forward ? currency : oldCurrency)
                page(top,w,forward ? oldCurrency : currency)
                    .modifier(PageMotion(side:side,t:forward ? progress : 1-progress,width:w,height:height))
                    .zIndex(2)
            } else { page(month,w,currency) }
            if side {
                SideRings(height:height).allowsHitTesting(false).zIndex(3)
            } else { HStack(spacing:0) {
                ForEach(0..<12,id:\.self) { i in
                    if i>0 { Spacer() }
                    Capsule().fill(LinearGradient(colors:[.gray,.white,Color(white:0.7),Color(white:0.35)],startPoint:.leading,endPoint:.trailing))
                        .frame(width:6,height:20)
                        .background(alignment:.bottom) { Ellipse().fill(.gray).frame(width:10,height:7).offset(y:2) }
                        .shadow(color:.black.opacity(0.18),radius:1,y:1)
                }
            }.padding(.horizontal,w*0.08).offset(y:-9).allowsHitTesting(false).zIndex(3) }
        }.frame(width:w,height:height,alignment:.top)
        .background(RoundedRectangle(cornerRadius:21).fill(.white)
            .shadow(color:.black.opacity(0.095),radius:16,y:11)
            .shadow(color:.black.opacity(0.055),radius:3,y:2))
        .simultaneousGesture(pageDrag(w,horizontal:side || compact))
        .onChange(of:touching) { _,active in
            if !active && tracking { finishTurn(false) }
        }
    }
    private var filtered: [Expense] {
        let key = month.key(min(selected ?? 1,month.count))
        let items = list.filter { $0.date == key }
        if sort == 2 { return Array(items.reversed()) }
        if sort == 1 {
            return items.sorted { (rates.convert($0,to:currency) ?? -1) > (rates.convert($1,to:currency) ?? -1) }
        }
        return items
    }
    private func relativeDay(_ date:Date) -> String {
        if languageCode == "ar" { return Month.calendar.isDateInToday(date) ? "اليوم" : "أمس" }
        let formatter = DateFormatter()
        formatter.locale = appLocale
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .medium
        return formatter.string(from:date)
    }
    private func dayHeader(_ items: [Expense]) -> some View {
        let date = Month.calendar.date(byAdding:.day,value:(selected ?? 1)-1,to:month.start) ?? month.start
        let relative = Month.calendar.isDateInToday(date) || Month.calendar.isDateInYesterday(date)
        let label = relative ? relativeDay(date) : date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(appLocale))
        return VStack(spacing:1) {
            Text(languageCode == "ar" ? "مصروفات " + label : label)
                .font(.subheadline.weight(.semibold)).foregroundStyle(mutedInk).lineLimit(1).minimumScaleFactor(0.7)
            SpendFigure(rows:items,rates:rates,code:currency,size:48).frame(height:58)
        }.foregroundStyle(ink).frame(maxWidth:.infinity).accessibilityElement(children:.combine)
    }
    private func returnToToday() {
        guard old == nil else { return }
        let now = Month(current)
        if month == now { selected = defaultDay(now) }
        else { turn((now.year-month.year)*12+now.number-month.number) }
    }
    private func expenseActions(_ width: CGFloat, count: Int) -> some View {
        ZStack {
        Button { add() } label: {
            Label(tr(20),systemImage:"plus")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.6)
                .environment(\.layoutDirection,direction(languageCode))
                .padding(.horizontal,17).frame(height:38)
                .foregroundStyle(.white).background(evergreen,in:Capsule())
                .shadow(color:evergreen.opacity(0.16),radius:5,y:3)
                .frame(minHeight:44).frame(maxWidth:max(1,width-104),alignment:count == 0 ? .center : .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(old != nil)
        .frame(maxWidth:.infinity,alignment:count == 0 ? .center : .leading)
        .id(count > 0)
        .transition(.asymmetric(insertion:.opacity.animation(reduce ? nil : .easeIn(duration:0.13).delay(0.1)),removal:.opacity.animation(reduce ? nil : .easeOut(duration:0.1))))
        }.animation(reduce ? nil : .linear(duration:0.23),value:count > 0)
        .frame(height:44)
        .overlay(alignment:.trailing) {
            if count > 1 {
                Menu {
                    Picker(tr(8),selection:$sort) {
                        ForEach(0..<3,id:\.self) { Text(tr(9+$0)).tag($0) }
                    }
                } label: {
                    Image(systemName:"arrow.up.arrow.down").font(.subheadline.weight(.medium))
                        .foregroundStyle(evergreen).frame(width:38,height:38).background(.white,in:Circle())
                        .frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel(tr(8)).accessibilityValue(tr(9+sort))
            }
        }
        .environment(\.layoutDirection,.leftToRight)

    }
    func transactions(_ width: CGFloat) -> some View {
        let items = filtered
        return VStack(spacing:6) {
            expenseActions(width,count:items.count)
            ScrollView {
                if items.isEmpty {
                    HStack(spacing:8) {
                        Image(systemName:"list.bullet.rectangle").accessibilityHidden(true)
                        Text(tr(7)).multilineTextAlignment(.center)
                    }.font(.subheadline).foregroundStyle(mutedInk)
                     .environment(\.layoutDirection,direction(languageCode))
                     .padding(.vertical,16).frame(maxWidth:.infinity)
                } else {
                    entries(items).padding(.vertical,7)
                }
            }.scrollIndicators(.hidden)
            .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:0.045),.init(color:.black,location:0.87),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom))
            .id(month.key(selected ?? 1))
            .transition(.opacity)
            .animation(reduce ? nil : .easeOut(duration:0.2),value:month.key(selected ?? 1))
            if items.count > 3 {
                Button { expanded = true } label: {
                    Text(tr(15)+" · "+String(items.count)).font(.footnote.weight(.medium))
                        .padding(.horizontal,14).padding(.vertical,8).background(.black.opacity(0.05),in:Capsule())
                }
            }
        }.padding(.top,22).padding(.bottom,5)
        .sheet(isPresented:$expanded,onDismiss:{
            if let row = pendingDetail { pendingDetail = nil; detail = row }
        }) {
            NavigationStack {
                ScrollView { entries(items).padding() }.navigationTitle(tr(6))
                    .toolbar { Button(tr(21)) { expanded = false } }
            }.presentationDragIndicator(.visible)
        }
    }
    private func entries(_ items:[Expense]) -> some View {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:grid ? 3 : 1),spacing:10) {
                ForEach(items) { item in
                    Button { if expanded { pendingDetail=item; expanded=false } else { detail=item } } label: {
                        let layout = grid ? AnyLayout(VStackLayout(spacing:5)) : AnyLayout(HStackLayout(spacing:12))
                        layout {
                            let badge = Badge(entry:item,size:grid ? 40 : 37)
                            badge
                            VStack(alignment:grid ? .center : .leading,spacing:2) {
                                Text(item.merchant).font(.subheadline.weight(.semibold))
                                HStack(spacing:5) {
                                    if !grid {
                                        Text(tr(29+badge.index))
                                        Circle().frame(width:3,height:3).accessibilityHidden(true)
                                    }
                                    Text(item.time).monospacedDigit().layoutPriority(1)
                                }.font(.caption).foregroundStyle(mutedInk)
                            }
                            if !grid { Spacer(minLength:0) }
                            Text(item.price).font(.subheadline.bold()).monospacedDigit()
                                .minimumScaleFactor(0.6).layoutPriority(1)
                                .environment(\.layoutDirection,.leftToRight)
                        }.lineLimit(1).padding(.horizontal,grid ? 7 : 12).padding(.vertical,9)
                            .frame(maxWidth:.infinity,minHeight:grid ? 122 : 60)
                            .background(.white,in:RoundedRectangle(cornerRadius:18,style:.continuous))
                            .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).stroke(ink.opacity(0.045),lineWidth:1))
                            .environment(\.layoutDirection,direction(languageCode))
                            .contentShape(Rectangle())
                    }
                }
            }
        .buttonStyle(.plain)
    }

}

struct MonthSheet: View {
    let side: Bool
    let month: Month
    let width: CGFloat
    let today: String
    let entries: [String:[Expense]]
    let turn: (Int)->Void
    let jump: ()->Void
    let goToday: ()->Void
    let showToday: Bool
    let choose: (Int)->Void
    static func height(_ w: CGFloat) -> CGFloat { 74 + w*0.085 + Month.gridHeight(w) }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Button(action:jump) {
                    MonthTitle(month:month).padding(.leading,6)
                }.buttonStyle(.plain)
                Spacer(minLength:4)
                Button(action:goToday) {
                    Text(paperText(3)).font(.system(size:14,weight:.semibold))
                        .lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal,10)
                        .frame(minWidth:48,maxWidth:width*0.21,minHeight:28)
                        .foregroundStyle(evergreen).background(mintWash,in:Capsule()).frame(height:44).contentShape(Rectangle())
                }.layoutPriority(1).opacity(showToday ? 1 : 0)
                    .disabled(!showToday).accessibilityHidden(!showToday)
                ForEach([-1,1],id:\.self) { n in
                    Button { turn(n) } label: {
                        Image(systemName:n<0 ? "chevron.left":"chevron.right")
                            .font(.system(size:13,weight:.bold)).foregroundStyle(evergreen)
                            .frame(width:30,height:30).background(parchment,in:Circle())
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel(month.next(n).localizedName)
                }
            }.frame(height:44)
            HStack(spacing:0) {
                ForEach(0..<7,id:\.self) { dayIndex in
                    let name = weekdayNames[dayIndex]
                    Text(name).font(.system(size:width*0.032,weight:.semibold)).foregroundStyle(mutedInk).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity)
                }
            }.frame(height:width*0.085).background(parchment,in:RoundedRectangle(cornerRadius:9))
            let previous = month.next(-1).count
            ForEach(0..<month.weeks,id:\.self) { week in
                HStack(spacing:0) {
                    ForEach(0..<7,id:\.self) { column in
                        cell(week*7+column+1-month.offset,previous).frame(maxWidth:.infinity)
                    }
                }.frame(height:month.rowHeight(width))
            }
        }.padding(.leading,width*(side ? 0.078 : 0.04)).padding(.trailing,width*0.04)
        .frame(width:width,height:Self.height(width))
        .background(.white,in:RoundedRectangle(cornerRadius:21))
        .overlay(RoundedRectangle(cornerRadius:21).stroke(Color.black.opacity(0.08),lineWidth:0.6))
    }
    func face(_ day: Int, _ group: [Expense], _ active: Bool) -> some View {
        let stacked: [Int] = Array((0..<min(group.count,3)).reversed())
        return ZStack {
            if group.isEmpty {
                Text(String(day)).font(.system(size:width*(side ? 0.039 : 0.041),weight:side ? .semibold : .medium))
                    .foregroundColor(active ? .white : ink)
                    .frame(width:31,height:31).background(Circle().fill(active ? evergreen : Color.clear))
            } else {
                if active {
                    Circle().fill(mintWash).frame(width:width*0.099,height:width*0.099)
                        .overlay(Circle().stroke(evergreen,lineWidth:1.5))
                }
                ForEach(stacked,id:\.self) { j in
                    let angle: Double = Double((day*11+j*16)%30-15)
                    Badge(entry:group[j],size:width*0.079).shadow(color:.black.opacity(0.12),radius:2,y:2).rotationEffect(Angle.degrees(angle)).offset(x:CGFloat(j)*4)
                }
                Text(String(day)).font(.system(size:10,weight:.semibold)).padding(.horizontal,4).frame(minHeight:16).background(active ? evergreen : Color.white,in:Capsule()).foregroundStyle(active ? Color.white : ink).offset(x:11,y:12)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
    }
    @ViewBuilder func cell(_ day: Int,_ previous: Int) -> some View {
        if day<1 || day>month.count {
            Text(String(day<1 ? previous+day : day-month.count)).font(.system(size:width*0.041)).foregroundStyle(Color(white:0.75))
        } else {
            let key = month.key(day)
            let group = entries[key] ?? []
            let title = [String(day),month.localizedName,String(group.count),tr(6)].joined(separator:" ")
            let label = face(day,group,today == key)
            Button(action: { choose(day) }, label: { label })
                .accessibilityLabel(Text(title))
                .accessibilityAddTraits(today == key ? .isSelected : [])
        }
    }
}

struct PaperTurn: AnimatableModifier {
    var t: CGFloat
    var height: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func body(content: Content) -> some View {
        let p = min(1,max(0,t))
        let y = height*(1-p)
        let phase = Double.pi * Double(p)
        let depth = height * 0.38 * CGFloat(pow(max(0.0,sin(phase)),1.45))
        let angle: CGFloat = -4.7*sin(CGFloat.pi*p)
        content.mask(alignment:.top) {
            Rectangle().frame(height:y).rotationEffect(.degrees(Double(angle)),anchor:.bottom)
        }.overlay(alignment:.top) {
            RoundedRectangle(cornerRadius:14).fill(LinearGradient(colors:[Color(white:0.87),.white,.white,Color(white:0.94),Color(white:0.76)],startPoint:.top,endPoint:.bottom))
                .frame(height:depth).shadow(color:.black.opacity(0.18),radius:9,y:6)
                .rotationEffect(.degrees(Double(angle)),anchor:.bottom).offset(y:y-depth)
        }.clipShape(RoundedRectangle(cornerRadius:21))
        .allowsHitTesting(false)
    }
}

private struct SideRings: View {
    let height: CGFloat
    var body: some View {
        VStack(spacing:0) {
            ForEach(0..<13,id:\.self) { i in
                if i > 0 { Spacer(minLength:0) }
                Capsule().fill(LinearGradient(colors:[Color(white:0.45),Color(white:0.92),Color(white:0.65),Color(white:0.34)],startPoint:.top,endPoint:.bottom))
                    .frame(width:19,height:6)
                    .background(alignment:.trailing) { Circle().fill(Color(white:0.4)).frame(width:8,height:8).offset(x:1) }
                    .shadow(color:.black.opacity(0.18),radius:1,y:1)
            }
        }.frame(height:height-34).frame(height:height,alignment:.center).offset(x:-6).frame(maxWidth:.infinity,alignment:.leading)
            .accessibilityHidden(true)
    }
}

private struct PageMotion: AnimatableModifier {
    let side: Bool
    var t: CGFloat
    let width: CGFloat
    let height: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    @ViewBuilder func body(content: Content) -> some View {
        if side {
            let p = min(1,max(0,t))
            let edge = width * (1 - p)
            let fold = max(0,width * 0.28 * sin(CGFloat.pi*p))
            let shade = LinearGradient(colors:[Color(white:0.84),Color(white:0.98),.white,Color(white:0.95),Color(white:0.81)],startPoint:.leading,endPoint:.trailing)
            content.mask(alignment:.leading) { Rectangle().frame(width:edge) }
                .overlay(alignment:.leading) {
                    Rectangle().fill(shade).frame(width:fold,height:height+24)
                        .shadow(color:.black.opacity(0.22),radius:12,x:7,y:2)
                        .rotationEffect(.degrees(4 * Double(sin(CGFloat.pi*p))))
                        .offset(x:edge-fold*0.70)
                        .opacity(Double(min(1,fold/14)))
                }.clipShape(RoundedRectangle(cornerRadius:21)).allowsHitTesting(false)
        } else {
            content.modifier(PaperTurn(t:t,height:height))
        }
    }
}

let parchment = Color(red:0.957,green:0.969,blue:0.965)
let ink = Color(red:0.085,green:0.156,blue:0.155)
private let evergreen = Color(red:0.027,green:0.376,blue:0.33)
private let mintWash = Color(red:0.865,green:0.953,blue:0.917)
private let mutedInk = Color(red:0.335,green:0.405,blue:0.397)

private enum SpendPeriod: Int, CaseIterable, Identifiable {
    case month, week, day
    var id: Int { rawValue }
    var title: String { periodText(rawValue) }
}

private struct SpendFigure: View {
    let rows: [Expense]
    let rates: Rates
    let code: String
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        let value = rates.total(rows,code)
        let string = value.map { money($0,code) } ?? "—"
        HStack(alignment:.firstTextBaseline,spacing:5) {
            Text(string).font(.system(size:size,weight:.bold,design:.rounded))
            if value != nil { Text(symbol(code)).font(.system(size:max(11,size*0.43),weight:.semibold)).foregroundStyle(mutedInk) }
        }.foregroundStyle(ink).environment(\.layoutDirection,.leftToRight).monospacedDigit().lineLimit(1).minimumScaleFactor(0.35)
            .contentTransition(.numericText(value:value ?? 0)).animation(reduce ? nil : .easeOut(duration:0.2),value:value)
            .accessibilityElement(children:.ignore).accessibilityLabel(value == nil ? tr(38) : string+" "+code)
    }
}

private extension View {
    func statCard() -> some View {
        padding(16).frame(maxWidth:.infinity).background(.white,in:RoundedRectangle(cornerRadius:21))
            .shadow(color:ink.opacity(0.05),radius:8,y:4)
    }
}
private let statLabels = [
    "ar":"الإحصائيات|العمليات|أيام الشراء|متوسط العملية|متوسط الشراء في كل أسبوع",
    "en":"Statistics|Purchases|Active days|Avg. purchase|Average purchase by week",
    "zh":"统计|交易数|消费天数|平均每笔|每周平均交易金额",
    "hi":"आँकड़े|खरीदारी|खरीद के दिन|औसत खरीद|हर सप्ताह की औसत खरीद",
    "es":"Estadísticas|Compras|Días con compras|Compra media|Compra media por semana",
    "fr":"Statistiques|Achats|Jours d’achat|Achat moyen|Achat moyen par semaine",
    "bn":"পরিসংখ্যান|কেনাকাটা|কেনার দিন|গড় ক্রয়|প্রতি সপ্তাহে গড় ক্রয়",
    "pt":"Estatísticas|Compras|Dias com compras|Compra média|Compra média por semana",
    "ru":"Статистика|Покупки|Дни покупок|Средний чек|Средний чек по неделям",
    "ur":"اعداد و شمار|خریداری|خریداری کے دن|اوسط خریداری|ہر ہفتے کی اوسط خریداری",
    "id":"Statistik|Transaksi|Hari belanja|Rata-rata|Rata-rata transaksi per minggu",
    "de":"Statistik|Käufe|Einkaufstage|Ø Einkauf|Durchschnitt je Kauf nach Woche",
    "ja":"統計|購入回数|購入日数|平均購入額|週別の平均購入額",
    "tr":"İstatistikler|İşlem|Alışveriş günleri|İşlem ortalaması|Haftaya göre ortalama işlem tutarı",
    "ko":"통계|구매 횟수|구매 일수|평균 구매액|주별 평균 구매액",
    "it":"Statistiche|Acquisti|Giorni di acquisto|Acquisto medio|Acquisto medio per settimana",
    "vi":"Thống kê|Giao dịch|Ngày mua|Trung bình|Giá trị trung bình mỗi giao dịch theo tuần",
    "ta":"புள்ளிவிவரம்|கொள்முதல்|வாங்கிய நாட்கள்|சராசரி|வாரவாரியாக சராசரி கொள்முதல்",
    "sw":"Takwimu|Manunuzi|Siku za ununuzi|Wastani|Wastani wa kila ununuzi kwa wiki"
]
private func statLabel(_ i: Int) -> String {
    (statLabels[languageCode] ?? statLabels["en"]!).components(separatedBy:"|")[i]
}

private struct MonthTitle: View {
    let month: Month
    var body: some View {
        HStack(spacing:4) {
            Text(month.localizedName).font(.system(size:18,weight:.semibold))
            Text(String(month.year)).foregroundStyle(.secondary)
            Image(systemName:"chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
        }.lineLimit(1).minimumScaleFactor(0.55).frame(minHeight:44).contentShape(Rectangle())
    }
}

private struct MonthJump: View {
    let month: Month
    let apply: (Int) -> Void
    @State private var year: Int
    @State private var number: Int
    init(month:Month,apply:@escaping (Int)->Void) {
        self.month = month
        self.apply = apply
        _year = State(initialValue:month.year)
        _number = State(initialValue:month.number)
    }
    var body: some View {
        VStack {
            HStack(spacing:0) {
                Picker(periodText(0),selection:$number) {
                    ForEach(1...12,id:\.self) { n in
                        Text(month.next(n-month.number).localizedName).tag(n)
                    }
                }.frame(maxWidth:.infinity).clipped()
                Picker(languageCode == "ar" ? "السنة" : "Year",selection:$year) {
                    ForEach(1996..<10000,id:\.self) { y in Text(String(y)).tag(y) }
                }.frame(maxWidth:.infinity).clipped()
            }.pickerStyle(.wheel).labelsHidden()
            Button(tr(21)) { apply((year-month.year)*12+number-month.number) }
                .buttonStyle(.borderedProminent).tint(jade).controlSize(.large)
        }.padding().environment(\.layoutDirection,direction(languageCode))
            .presentationDetents([.height(330)]).presentationDragIndicator(.visible)
    }
}
