import SwiftUI

struct CalendarScreen: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var month = Month(Date())
    @State private var data = [Expense]()
    @AppStorage("currency") private var currency = "AED"
    @AppStorage("grid") private var grid = false
    @State private var rates = Rates.cached
    @State private var query = ""
    @State private var filterCode = ""
    @State private var source = 0
    @State private var category = 0
    @State private var search = false
    @State private var sort = 0
    @State private var editor: Expense?
    @State private var guide = false
    @State private var error = ""
    @State private var selected: Int? = Calendar.current.component(.day, from:Date())
    @State private var detail: Expense?
    @State private var old: Month?
    @State private var forward = true
    @State private var progress: CGFloat = 0
    @State private var oldCurrency = ""
    @State private var queued = 0
    @State private var current = Date()
    private var currencies: [String] {
        Array(Set(data.filter{$0.date.hasPrefix(month.prefix)}.map(\.currency))).sorted()
    }
    private func rows(_ m: Month,_ code: String) -> [Expense] {
        data.filter{$0.date.hasPrefix(m.prefix)}.sorted{$0.date+$0.time > $1.date+$1.time}
    }
    private var list: [Expense] { rows(month,currency) }
    private var motion: Animation? { reduce ? nil : .spring(duration:0.4,bounce:0.08) }
    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width*0.88,395)
            ScrollView {
                VStack(spacing:0) {
                    header
                    summary(width)
                    book(width)
                    Button(languageCode == "ar" ? "العودة لليوم" : tr(5)) {
                        let now = Month(current)
                        selected = Calendar.current.component(.day,from:current)
                        if month != now { turn((now.year-month.year)*12+now.number-month.number, keepSelection:true) }
                    }.font(.subheadline.weight(.medium)).padding(.horizontal,22).frame(height:42)
                        .background(Color(white:0.956),in:RoundedRectangle(cornerRadius:13))
                        .opacity(month == Month(current) && selected == Calendar.current.component(.day,from:current) ? 0 : 1)
                        .disabled((month == Month(current) && selected == Calendar.current.component(.day,from:current)) || old != nil)
                        .accessibilityHidden(month == Month(current) && selected == Calendar.current.component(.day,from:current)).padding(.top,22)
                    transactions(width)
                }.frame(width:width).frame(maxWidth:.infinity)
            }

        }
        .background(Color.white.ignoresSafeArea()).foregroundStyle(Color(white:0.066))
        .buttonStyle(.plain)
        .sheet(item:$editor) { item in
            Editor(item) { fresh,row in
                data = fresh
                if let row, let d = Month.stamp.date(from:row.date+" "+row.time) {
                    month = Month(d)
                    selected = Month.calendar.component(.day,from:d)
                }
                chooseCurrency()
            }
        }
        .sheet(item:$detail) { item in
            ExpenseDetails(entry:item) { detail = nil; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { editor = item } }
        }
        .sheet(isPresented:$guide) { Preferences(currency:$currency,rates:rates) }
        .environment(\.merchantColors,Expense.palette(data))
        .task(id:data.contains { $0.currency != currency }) { if data.contains(where:{ $0.currency != currency }) { rates = await Rates.updated() } }
        .task { await reload() }
        .onReceive(NotificationCenter.default.publisher(for:.sarfChanged)) { _ in Task { await reload() } }
        .onChange(of:phase) { _,state in if state == .active { Task { await reload(); if data.contains(where:{ $0.currency != currency }) { rates = await Rates.updated() } } } }
        .alert(tr(39),isPresented:Binding(get:{!error.isEmpty},set:{_ in error=""})) {
            Button(tr(40)) { Task { await reload() } }
        } message: { Text(error) }
    }
    func chooseCurrency() {
        if !currencies.contains(filterCode) { filterCode = "" }
    }
    @MainActor func reload() async {
        do {
            let fresh = try await Ledger.shared.read()
            let now = Date()
            if Month(current) != Month(now) && month == Month(current) { month = Month(now); selected = Calendar.current.component(.day,from:now) }
            current = now
            data = fresh
            chooseCurrency()
        } catch { self.error = error.localizedDescription }
    }
    var header: some View {
        HStack {
            Button { add() } label: { Image(systemName:"plus").frame(width:44,height:44) }.accessibilityLabel(tr(20))
            Spacer()
            Button { guide = true } label: { Image(systemName:"gearshape").frame(width:44,height:44) }.accessibilityLabel(tr(1))
        }.foregroundStyle(.secondary).padding(.horizontal,-14)
        .overlay(Text(tr(0)).font(.system(size:19,weight:.semibold))).disabled(old != nil)
    }
    func add() {
        let day = min(selected ?? 1,month.count)
        let d = Month.calendar.date(byAdding:.day,value:day-1,to:month.start) ?? month.start
        editor = Expense(id:"",merchant:"",units:0,currency:currency,date:month.key(Month.calendar.component(.day,from:d)),time:String(Month.stamp.string(from:Date()).suffix(5)),category:"",automatic:false)
    }
    func summary(_ width: CGFloat) -> some View {
        let total = rates.total(list,currency)
        let estimate = list.contains { $0.currency != currency }
        let caption = languageCode == "ar" ? "مجموع صرفيات " + month.localizedName : tr(6) + " · " + month.localizedName
        let suffix: String = total == nil ? " · " + tr(38) : (estimate ? " · ≈" : "")
        return VStack(spacing:4) {
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Text(total.map { money($0,currency) } ?? "—")
                    .font(.system(size:width*0.137,weight:.semibold)).monospacedDigit()
                    .contentTransition(.numericText(value:total ?? 0))
                Text(symbol(currency)).font(.title2.weight(.semibold))
            }.lineLimit(1).minimumScaleFactor(0.35).animation(reduce ? nil : .easeOut(duration:0.21),value:total)
            Text(caption + suffix)
                .font(.system(size:14)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
        }.padding(.top,width*0.055).padding(.bottom,width*0.14)
    }
    func turn(_ n: Int, keepSelection: Bool = false) {
        if old != nil { queued = n; return }
        let target = month.next(n)
        guard (1900...9999).contains(target.year) else { return }
        if !keepSelection { selected = Month(target.start) == Month(current) ? Calendar.current.component(.day,from:current) : 1 }
        if reduce { month = target; chooseCurrency(); return }
        forward = n>0
        oldCurrency = currency
        old = month
        month = target
        chooseCurrency()
        progress = 0
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(17))
            withAnimation(.linear(duration:0.48),completionCriteria:.removed) { progress = 1 } completion: {
                old = nil
                progress = 0
                let pending = queued
                queued = 0
                if pending != 0 { turn(pending) }
            }
        }
    }
    func page(_ m: Month,_ w: CGFloat,_ code: String) -> some View {
        MonthSheet(month:m,width:w,today:month.key(min(selected ?? 1,month.count)),entries:Dictionary(grouping:rows(m,code),by: \.date),turn:{ turn($0) }) { day in
            guard old == nil else { return }
            withAnimation(reduce ? nil : .easeInOut(duration:0.18)) { selected = day }
        }
    }
    func book(_ w: CGFloat) -> some View {
        let height = MonthSheet.height(w)
        return ZStack(alignment:.top) {
            ForEach([6,3],id:\.self) { y in
                RoundedRectangle(cornerRadius:21).fill(Color(white:0.96))
                    .overlay(RoundedRectangle(cornerRadius:21).stroke(Color.black.opacity(0.08),lineWidth:0.6))
                    .padding(.horizontal,CGFloat(y)/2).offset(y:CGFloat(y))
            }
            if let old {
                let top = forward ? old : month
                page(forward ? month : old,w,forward ? currency : oldCurrency)
                page(top,w,forward ? oldCurrency : currency)
                    .modifier(PaperTurn(t:forward ? progress : 1-progress,height:height))
                    .zIndex(2)
            } else { page(month,w,currency) }
            HStack(spacing:0) {
                ForEach(0..<12,id:\.self) { i in
                    if i>0 { Spacer() }
                    Capsule().fill(LinearGradient(colors:[.gray,.white,Color(white:0.7),Color(white:0.35)],startPoint:.leading,endPoint:.trailing))
                        .frame(width:6,height:20)
                        .background(alignment:.bottom) { Ellipse().fill(.gray).frame(width:10,height:7).offset(y:2) }
                        .shadow(color:.black.opacity(0.18),radius:1,y:1)
                }
            }.padding(.horizontal,w*0.08).offset(y:-9).allowsHitTesting(false).zIndex(1)
        }.frame(width:w,height:height,alignment:.top)
        .shadow(color:.black.opacity(0.09),radius:9,y:8)
        .simultaneousGesture(DragGesture(minimumDistance:25).onEnded { v in
            if abs(v.translation.width)>max(45,abs(v.translation.height)*1.5) { turn(v.translation.width<0 ? 1 : -1) }
        })
    }
    func subtitle(_ e: Expense, single: Bool) -> String {
        let date = String(e.date.suffix(2)) + " " + month.localizedName
        return single ? date + " · " + e.time : date
    }
    private var filtered: [Expense] {
        let items = list.filter { row in
            row.date == month.key(min(selected ?? 1,month.count)) &&
            (source == 0 || row.automatic == (source == 1)) &&
            (filterCode.isEmpty || row.currency == filterCode) &&
            (category == 0 || Badge(entry:row,size:30).index == category) &&
            (query.isEmpty || row.merchant.localizedCaseInsensitiveContains(query))
        }
        return items.sorted { a,b in
            switch sort {
            case 1,3:
                let x = rates.convert(a,to:currency), y = rates.convert(b,to:currency)
                if let x,let y { return sort == 1 ? x > y : x < y }
                return x != nil
            case 2: return a.date+a.time < b.date+b.time
            case 4: return a.merchant.localizedStandardCompare(b.merchant) == .orderedAscending
            default: return a.date+a.time > b.date+b.time
            }
        }
    }
    var filters: some View {
        Menu {
            Picker(tr(8),selection:$sort) {
                ForEach(0..<5,id:\.self) { Text(tr(9+$0)).tag($0) }
            }
            Picker(tr(14),selection:$source) {
                ForEach(0..<3,id:\.self) { Text(tr(15+$0)).tag($0) }
            }
            Picker(tr(2),selection:$filterCode) {
                Text(tr(15)).tag("")
                ForEach(currencies,id:\.self) { Text($0).tag($0) }
            }
            Picker(tr(18),selection:$category) {
                ForEach(categories.indices,id:\.self) { Text($0 == 0 ? tr(15) : tr(29+$0)).tag($0) }
            }
            Button(tr(19)) { source=0; category=0; filterCode=""; query=""; sort=0 }
        } label: {
            Image(systemName:source != 0 || category != 0 || !filterCode.isEmpty ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle").frame(width:40,height:44)
        }
    }
    func transactions(_ width: CGFloat) -> some View {
        let items = filtered
        return VStack(spacing:9) {
            HStack(spacing:2) {
                Text(languageCode == "ar" ? "صرفيات " + String(selected ?? 1) + " " + month.localizedName : tr(6) + " · " + String(selected ?? 1) + " " + month.localizedName).font(.headline).lineLimit(1).minimumScaleFactor(0.65)
                Spacer()
                Button { search.toggle(); if !search { query="" } } label: { Image(systemName:"magnifyingglass").frame(width:38,height:44) }
                filters
                Button { withAnimation(reduce ? nil : .easeInOut(duration:0.18)) { grid.toggle() } } label: {
                    Image(systemName:grid ? "list.bullet" : "square.grid.3x3").frame(width:40,height:44)
                }
            }
            if search { TextField(tr(13),text:$query).textFieldStyle(.roundedBorder) }
            if items.isEmpty { Text(tr(7)).foregroundStyle(.secondary).padding(.top) }
            Button { add() } label: {
                Label(tr(20),systemImage:"plus.circle.fill").font(.subheadline.weight(.medium))
                    .frame(maxWidth:.infinity).padding(.vertical,12)
                    .background(Color(white:0.96),in:RoundedRectangle(cornerRadius:14))
            }.padding(.vertical,4)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:grid ? 3 : 1),spacing:10) {
                ForEach(items) { item in
                    Button { detail=item } label: {
                        let layout = grid ? AnyLayout(VStackLayout(spacing:5)) : AnyLayout(HStackLayout(spacing:12))
                        layout {
                            Badge(entry:item,size:grid ? 40 : 35)
                            VStack(alignment:grid ? .center : .leading,spacing:2) {
                                Text(item.merchant).font(.subheadline.weight(.semibold))
                                Text(subtitle(item,single:!grid)).font(.caption).foregroundStyle(.secondary)
                            }
                            if !grid { Spacer(minLength:0) }
                            Text(item.price).font(.subheadline.weight(.semibold)).minimumScaleFactor(0.6).layoutPriority(1)
                        }.lineLimit(1).padding(grid ? 9 : 3).frame(maxWidth:.infinity,minHeight:grid ? 122 : 48)
                            .background(Color(white:grid ? 0.968 : 1),in:RoundedRectangle(cornerRadius:18)).contentShape(Rectangle())
                    }
                }
            }
        }.padding(.top,10).padding(.bottom,22)
    }

}

struct DayFrames: PreferenceKey {
    static var defaultValue: [Int:Anchor<CGRect>] { [:] }
    static func reduce(value: inout [Int:Anchor<CGRect>],nextValue:()->[Int:Anchor<CGRect>]) {
        value.merge(nextValue()){_,new in new}
    }
}
struct MonthSheet: View {
    let month: Month
    let width: CGFloat
    let today: String
    let entries: [String:[Expense]]
    let turn: (Int)->Void
    let choose: (Int)->Void
    static func height(_ w: CGFloat) -> CGFloat { 74 + w*0.085 + Month.gridHeight(w) }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Text(month.localizedName).font(.headline).padding(.leading,8)
                Text(String(month.year)).foregroundStyle(.secondary).padding(.leading,6)
                Spacer()
                ForEach([-1,1],id:\.self) { n in
                    Button { turn(n) } label: {
                        Image(systemName:n<0 ? "chevron.left":"chevron.right").font(.body).foregroundStyle(.secondary).frame(width:44,height:44)
                    }.accessibilityLabel(month.next(n).localizedName)
                }
            }.frame(height:44)
            HStack(spacing:0) {
                ForEach(0..<7,id:\.self) { dayIndex in
                    let name = weekdayNames[dayIndex]
                    Text(name).font(.system(size:width*0.032)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity)
                }
            }.frame(height:width*0.085)
            let previous = month.next(-1).count
            ForEach(0..<month.weeks,id:\.self) { week in
                HStack(spacing:0) {
                    ForEach(0..<7,id:\.self) { column in
                        cell(week*7+column+1-month.offset,previous).frame(maxWidth:.infinity)
                    }
                }.frame(height:month.rowHeight(width))
            }
        }.padding(.horizontal,width*0.04)
        .frame(width:width,height:Self.height(width))
        .background(.white,in:RoundedRectangle(cornerRadius:21))
        .overlay(RoundedRectangle(cornerRadius:21).stroke(Color.black.opacity(0.08),lineWidth:0.6))
    }
    func face(_ day: Int, _ group: [Expense], _ active: Bool) -> some View {
        let stacked: [Int] = Array((0..<min(group.count,3)).reversed())
        return ZStack {
            if group.isEmpty {
                Text(String(day)).font(.system(size:width*0.041,weight:.medium))
                    .foregroundColor(active ? .white : .black)
                    .frame(width:31,height:31).background(Circle().fill(active ? Color.black : Color.clear))
            } else {
                ForEach(stacked,id:\.self) { j in
                    let angle: Double = Double((day*11+j*16)%30-15)
                    Badge(entry:group[j],size:width*0.079).rotationEffect(Angle.degrees(angle)).offset(x:CGFloat(j)*4)
                }
                Text(String(day)).font(.system(size:10,weight:.semibold)).padding(2).background(Color.white,in:Capsule()).offset(x:11,y:12)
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
                .anchorPreference(key:DayFrames.self,value:Anchor<CGRect>.Source.bounds) { anchor in
                    [day:anchor]
                }
        }
    }
}

struct PaperTurn: AnimatableModifier {
    var t: CGFloat
    var height: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func body(content: Content) -> some View {
        let p = min(1,max(0,t))
        let y = height*(1-p*p*(3-2*p))
        let phase = Double.pi * pow(Double(max(t,0)),1.65)
        let depth = height * 0.32 * CGFloat(pow(max(0.0,sin(phase)),1.45))
        let angle: CGFloat = -4.7*sin(CGFloat.pi*p)
        content.mask(alignment:.top) {
            Rectangle().frame(height:y).rotationEffect(.degrees(Double(angle)),anchor:.bottom)
        }.overlay(alignment:.top) {
            RoundedRectangle(cornerRadius:14).fill(LinearGradient(colors:[Color(white:0.87),.white,.white,Color(white:0.94),Color(white:0.76)],startPoint:.top,endPoint:.bottom))
                .frame(height:depth).shadow(color:.black.opacity(0.18),radius:6,y:5)
                .rotationEffect(.degrees(Double(angle)),anchor:.bottom).offset(y:y-depth)
        }.clipShape(RoundedRectangle(cornerRadius:21))
        .allowsHitTesting(false)
    }
}

struct Receipt: View {
    let rates: Rates
    let day: Int
    let month: Month
    let items: [Expense]
    let code: String
    let center: CGPoint
    let width: CGFloat
    let screen: CGSize
    let close: (Expense?)->Void
    var body: some View {
        let x = min(max(center.x,24),screen.width-24)
        let y = min(max(center.y,28),screen.height-28)
        let below = y < min(CGFloat(items.count)*44+95,screen.height/2)
        let available = (below ? screen.height-y : y)-42
        let h = min(CGFloat(items.count)*44+66,max(105,available))
        ZStack {
            Color.black.opacity(0.154).ignoresSafeArea().onTapGesture { close(nil) }
            VStack(spacing:0) {
                HStack {
                    Text(String(day)+" "+month.localizedName)
                    Spacer()
                    Text(rates.total(items,code).map { (items.contains(where:{$0.currency != code}) ? "≈ " : "") + money($0,code)+" "+symbol(code) } ?? "—")
                }.font(.headline).lineLimit(1).minimumScaleFactor(0.6).frame(height:48)
                Divider()
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(items) { item in
                            Button { close(item) } label: {
                                HStack {
                                    Badge(entry:item,size:30)
                                    Text(item.merchant).lineLimit(1)
                                    Spacer()
                                    Text(item.price).foregroundStyle(Color(white:0.28)).lineLimit(1).minimumScaleFactor(0.6)
                                }.font(.subheadline).frame(height:44).contentShape(Rectangle())
                            }
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize)
            }.padding(.horizontal,16).padding(.bottom,8).frame(width:width,height:h)
            .background(.white,in:RoundedRectangle(cornerRadius:19))
            .shadow(color:.black.opacity(0.14),radius:13,y:5)
            .position(x:screen.width/2,y:y+(below ? 1 : -1)*(h/2+23))
            .transition(.scale(scale:0.04,anchor:UnitPoint(x:x/screen.width,y:y/screen.height)).combined(with:.opacity))
            Button { close(nil) } label: {
                Text(String(day)).font(.subheadline.bold()).foregroundStyle(.white).frame(width:34,height:34).background(.black,in:Circle()).padding(6).background(.white,in:Circle())
            }.position(x:x,y:y).accessibilityLabel(tr(21))
        }
    }
}
