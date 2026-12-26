import SwiftUI

struct CalendarScreen: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var month = Month(Date())
    @State private var data = [Expense]()
    @AppStorage("currency") private var currency = "AED"
    @AppStorage("grid") private var grid = false
    @State private var rates = Rates.cached
    @AppStorage("sideBinding") private var side = true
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
    
    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - 36,420)
            VStack(spacing:0) {
                header.frame(width:width).padding(.bottom,5).background(paper)
                if overview { dashboard(width) } else {
                ScrollView {
                VStack(spacing:0) {
                    summary(width)
                    book(width)
                    transactions(width).padding(.top,16)
                }.frame(width:width).frame(maxWidth:.infinity)
                }
                }
            }
        }
        .safeAreaInset(edge:.bottom,spacing:0) { dock }
        .background(paper.ignoresSafeArea()).foregroundStyle(ink)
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
                data = fresh
                if let row, let d = Month.stamp.date(from:row.date+" "+row.time) {
                    month = Month(d)
                    selected = Month.calendar.component(.day,from:d)
                }

            }
        }
        .sheet(item:$detail) { item in
            ExpenseDetails(entry:item) { detail = nil; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { editor = item } }
        }
        .sheet(isPresented:$guide) { Preferences(currency:$currency) }
        .environment(\.merchantColors,Expense.palette(data))
        .task(id:data.contains { $0.currency != currency }) { if data.contains(where:{ $0.currency != currency }) { rates = await Rates.updated() } }
        .task { await reload() }
        .onReceive(NotificationCenter.default.publisher(for:.sarfChanged)) { _ in Task { await reload() } }
        .onChange(of:phase) { _,state in if state == .active { Task { await reload(); if data.contains(where:{ $0.currency != currency }) { rates = await Rates.updated() } } } }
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
            data = fresh

        } catch { self.error = error.localizedDescription }
    }
    var header: some View {
        HStack {
            Button { add() } label: { Image(systemName:"plus").foregroundStyle(side ? Color.white : Color.gray).frame(width:40,height:40).background(side ? Color.black : Color.clear,in:Circle()).frame(width:44,height:44) }.accessibilityLabel(tr(20))
            Spacer()
            if !overview { returnControl }
        }.foregroundStyle(.secondary).padding(.horizontal,-4)
        .overlay(Text(overview ? tr(6) : tr(0)).font(.system(size:19,weight:side ? .bold : .semibold))).disabled(old != nil)
    }
    func add() {
        let day = min(selected ?? 1,month.count)
        let d = Month.calendar.date(byAdding:.day,value:day-1,to:month.start) ?? month.start
        editor = Expense(id:"",merchant:"",units:0,currency:currency,date:month.key(Month.calendar.component(.day,from:d)),time:String(Month.stamp.string(from:Date()).suffix(5)),category:"",automatic:false)
    }
    private var dock: some View {
        ZStack {
            HStack(spacing:4) {
                ForEach([true,false],id:\.self) { tab in
                    Button {
                        withAnimation(reduce ? nil : .easeInOut(duration:0.22)) { overview = tab }
                    } label: {
                        Image(systemName:tab ? "creditcard.fill" : "calendar")
                            .font(.system(size:19,weight:.medium)).frame(width:68,height:44)
                            .background(overview == tab ? ink.opacity(0.10) : .clear,in:Capsule())
                    }.accessibilityLabel(tab ? tr(6) : paperText(0))
                        .accessibilityAddTraits(overview == tab ? .isSelected : [])
                }
            }.padding(5).background(.ultraThinMaterial,in:Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.8),lineWidth:1))
            HStack {
                Spacer()
                Button { guide = true } label: {
                    Image(systemName:"gearshape.fill").font(.title3).frame(width:52,height:52)
                        .background(.regularMaterial,in:Circle())
                }.accessibilityLabel(tr(1))
            }.padding(.horizontal,22)
        }.shadow(color:ink.opacity(0.11),radius:9,y:4).padding(.vertical,7)
            .background(LinearGradient(colors:[paper.opacity(0),paper.opacity(0.96)],startPoint:.top,endPoint:.bottom))
            .disabled(old != nil)
    }
    private func spendRows(_ p: SpendPeriod) -> [Expense] {
        let c = Month.calendar
        let now = c.startOfDay(for:current)
        let monday = (c.component(.weekday,from:now)+5)%7
        let days = p == .month ? (rollingMonth ? 29 : c.component(.day,from:now)-1)
            : p == .week ? (rollingWeek ? 6 : monday) : 0
        let start = c.date(byAdding:.day,value:-days,to:now) ?? now
        let first = Month(start).key(c.component(.day,from:start))
        let last = Month(now).key(c.component(.day,from:now))
        return data.filter { $0.date >= first && $0.date <= last }
    }
    private func dashboard(_ width: CGFloat) -> some View {
        ScrollView {
            VStack(spacing:0) {
                ForEach(SpendPeriod.allCases) { p in
                    let rows = spendRows(p)
                    Button { period = p } label: {
                        VStack(alignment:.leading,spacing:6) {
                            HStack {
                                Text(p.title).font(.headline)
                                Image(systemName:"chevron.forward").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                Spacer()
                                Text(String(rows.count)).font(.caption.bold()).padding(.horizontal,10).padding(.vertical,5).background(ink.opacity(0.06),in:Capsule())
                            }
                            SpendFigure(rows:rows,rates:rates,code:currency,size:width*0.16)
                        }.padding(.vertical,24).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }
                    if p != .day { Divider() }
                }
            }.frame(width:width).environment(\.layoutDirection,direction(languageCode))
        }.frame(maxWidth:.infinity)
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
            }.background(parchment).navigationTitle(p.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr(21)) { period = nil } }
        }.tint(ink).buttonStyle(.plain).environment(\.layoutDirection,direction(languageCode))
            .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }
    func summary(_ width: CGFloat) -> some View {
        VStack(spacing:1) {
            SpendFigure(rows:list,rates:rates,code:currency,size:width*0.15)
                .frame(height:width*0.185)
            Text(languageCode == "ar" ? "إجمالي مصروفات " + month.localizedName : tr(6) + " · " + month.localizedName)
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity).padding(.top,6).padding(.bottom,side ? 20 : 29)
    }
    func turn(_ n: Int, keepSelection: Bool = false) {
        if old != nil { queued = n; return }
        let target = month.next(n)
        guard (1900...9999).contains(target.year) else { return }
        if reduce {
            month = target
            if !keepSelection { selected = defaultDay(target) }
            return
        }
        beginTurn(target,forward:n > 0)
        Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(17))
            finishTurn(true,keepSelection:keepSelection)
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
    private func finishTurn(_ commit: Bool,keepSelection: Bool = false) {
        guard let target = preview else { return }
        tracking = false
        if commit {
            month = target
            if !keepSelection { selected = defaultDay(target) }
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
    private func pageDrag(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance:12,coordinateSpace:.local)
            .updating($touching) { _,state,_ in state = true }
            .onChanged { v in
                guard !reduce else { return }
                let x = v.translation.width
                if !tracking {
                    guard old == nil, abs(x) > max(10,abs(v.translation.height)*1.5) else { return }
                    let target = month.next(x < 0 ? 1 : -1)
                    guard (1900...9999).contains(target.year) else { return }
                    beginTurn(target,forward:x < 0)
                    tracking = true
                }
                progress = min(1,max(0,(forward ? -x : x)/max(1,width)))
            }
            .onEnded { v in
                let x = v.translation.width
                if tracking {
                    let projection: CGFloat = forward ? -v.predictedEndTranslation.width : v.predictedEndTranslation.width
                    let commit = progress > 0.06 && projection > width*0.15 && (progress >= 0.48 || projection > width*0.5)
                    finishTurn(commit)
                } else if reduce && abs(x) > max(45,abs(v.translation.height)*1.5) {
                    turn(x < 0 ? 1 : -1)
                }
            }
    }
    func page(_ m: Month,_ w: CGFloat,_ code: String) -> some View {
        let day = m == old ? previousDay : (m == month ? (selected ?? 1) : defaultDay(m))
        return MonthSheet(side:side,month:m,width:w,today:m.key(min(day,m.count)),entries:Dictionary(grouping:rows(m,code),by: \.date),turn:{ turn($0) }) { day in
            guard old == nil else { return }
            withAnimation(reduce ? nil : .easeInOut(duration:0.18)) { selected = day }
        }
    }
    func book(_ w: CGFloat) -> some View {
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
            }.padding(.horizontal,w*0.08).offset(y:-9).allowsHitTesting(false).zIndex(1) }
        }.frame(width:w,height:height,alignment:.top)
        .background(RoundedRectangle(cornerRadius:21).fill(.white)
            .shadow(color:.black.opacity(0.095),radius:16,y:11)
            .shadow(color:.black.opacity(0.055),radius:3,y:2))
        .simultaneousGesture(pageDrag(w))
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
    private func dayHeader(_ items: [Expense]) -> some View {
        let total = rates.total(items,currency)
        let prefix = items.contains { $0.currency != currency } ? "≈ " : ""
        let date = Month.calendar.date(byAdding:.day,value:(selected ?? 1)-1,to:month.start) ?? month.start
        let label = date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(appLocale))
        return VStack(spacing:5) {
            Text(languageCode == "ar" ? "مصروفات " + label : label)
                .font(.system(size:16,weight:.semibold)).foregroundStyle(Color(white:0.31))
                .lineLimit(1).minimumScaleFactor(0.65).frame(height:24)
            HStack(alignment:.firstTextBaseline,spacing:5) {
                Text(total.map { prefix + money($0,currency) } ?? tr(38))
                    .font(.system(size:29,weight:.semibold,design:.rounded)).monospacedDigit()
                    .contentTransition(.numericText(value:total ?? 0))
                if total != nil { Text(symbol(currency)).font(.callout.weight(.medium)) }
            }.lineLimit(1).minimumScaleFactor(0.45).frame(height:38)
        }.frame(maxWidth:.infinity).accessibilityElement(children:.combine)
    }
    private var returnControl: some View {
        let now = Month(current)
        let day = Month.calendar.component(.day,from:current)
        let visible = month != now || selected != day
        return Button(paperText(3)) {
            selected = day
            if month != now { turn((now.year-month.year)*12+now.number-month.number, keepSelection:true) }
        }.font(.subheadline.weight(.medium)).padding(.horizontal,12).frame(height:36)
            .background(Color(white:side ? 1 : 0.956),in:RoundedRectangle(cornerRadius:14))
            .shadow(color:.black.opacity(0.045),radius:5,y:2)
            .opacity(visible ? 1 : 0).disabled(!visible || old != nil)
            .accessibilityHidden(!visible)
    }
    func transactions(_ width: CGFloat) -> some View {
        let items = filtered
        return VStack(spacing:9) {
            dayHeader(items)
            Button { add() } label: {
                Text(tr(20)).font(.subheadline.weight(.semibold))
                    .frame(maxWidth:.infinity).frame(height:48)
                    .background(Color(white:side ? 1 : 0.96),in:RoundedRectangle(cornerRadius:16))
                    .shadow(color:.black.opacity(0.045),radius:6,y:3)
            }.disabled(old != nil)
            if items.count > 1 {
                Menu {
                    Picker(tr(8),selection:$sort) {
                        ForEach(0..<3,id:\.self) { Text(tr(9+$0)).tag($0) }
                    }
                } label: {
                    HStack(spacing:5) {
                        Text(tr(9+sort))
                        Image(systemName:"chevron.down").font(.caption2)
                    }.font(.caption.weight(.medium)).padding(.horizontal,12).frame(height:34)
                        .background(Color.black.opacity(0.04),in:Capsule())
                }.frame(maxWidth:.infinity,alignment:.trailing)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:grid ? 3 : 1),spacing:10) {
                ForEach(items) { item in
                    Button { detail=item } label: {
                        let layout = grid ? AnyLayout(VStackLayout(spacing:5)) : AnyLayout(HStackLayout(spacing:12))
                        layout {
                            Badge(entry:item,size:grid ? 40 : 35)
                            VStack(alignment:grid ? .center : .leading,spacing:2) {
                                Text(item.merchant).font(.subheadline.weight(.semibold))
                                Text(item.time).font(.caption).foregroundStyle(.secondary)
                            }
                            if !grid { Spacer(minLength:0) }
                            Text(item.price).font(.subheadline.weight(.semibold)).minimumScaleFactor(0.6).layoutPriority(1)
                        }.lineLimit(1).padding(grid ? 9 : 3).frame(maxWidth:.infinity,minHeight:grid ? 122 : 48)
                            .background(grid ? Color.white : Color.clear,in:RoundedRectangle(cornerRadius:18)).contentShape(Rectangle())
                    }
                }
            }
        }.padding(.top,10).padding(.bottom,22).animation(reduce ? nil : .easeOut(duration:0.17),value:items.map(\.id))
    }

}

struct MonthSheet: View {
    let side: Bool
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
                    .foregroundColor(active ? .white : .black)
                    .frame(width:31,height:31).background(Circle().fill(active ? Color.black : Color.clear))
            } else {
                ForEach(stacked,id:\.self) { j in
                    let angle: Double = Double((day*11+j*16)%30-15)
                    Badge(entry:group[j],size:width*0.079).shadow(color:.black.opacity(0.12),radius:2,y:2).rotationEffect(Angle.degrees(angle)).offset(x:CGFloat(j)*4)
                }
                Text(String(day)).font(.system(size:10,weight:.semibold)).padding(2).background(active ? Color.black : Color.white,in:Capsule()).foregroundStyle(active ? Color.white : Color.black).offset(x:11,y:12)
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
        }.frame(height:height-34).offset(x:-6).frame(maxWidth:.infinity,alignment:.leading)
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

let parchment = Color(red:0.932,green:0.925,blue:0.908)
let ink = Color(red:0.205,green:0.184,blue:0.158)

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
        let split = string.range(of:appLocale.decimalSeparator ?? ".",options:.backwards)?.lowerBound ?? string.endIndex
        let estimate = rows.contains { $0.currency != code }
        HStack(alignment:.firstTextBaseline,spacing:2) {
            if estimate && value != nil { Text("≈").font(.headline) }
            Text(symbol(code)).font(.system(size:size*0.43,weight:.semibold)).baselineOffset(size*0.26)
            Text(String(string[..<split])).font(.system(size:size,weight:.semibold))
            Text(String(string[split...])).font(.system(size:size*0.51,weight:.semibold)).foregroundStyle(.secondary)
        }.environment(\.layoutDirection,.leftToRight).monospacedDigit().lineLimit(1).minimumScaleFactor(0.35)
            .contentTransition(.numericText(value:value ?? 0)).animation(reduce ? nil : .easeOut(duration:0.2),value:value)
            .accessibilityElement(children:.ignore).accessibilityLabel(value == nil ? tr(38) : string+" "+code)
    }
}
