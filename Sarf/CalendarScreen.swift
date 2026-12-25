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
    private var paper: Color { Color(white:side ? 0.948 : 1) }
    @State private var sort = 0
    @State private var editor: Expense?
    @State private var guide = false
    @State private var error = ""
    @State private var selected: Int? = Month.calendar.component(.day, from:Date())
    @State private var detail: Expense?
    @State private var old: Month?
    @State private var forward = true
    @State private var progress: CGFloat = 0
    @State private var oldCurrency = ""
    @State private var queued = 0
    @State private var current = Date()
    private func rows(_ m: Month,_ code: String) -> [Expense] {
        data.filter{$0.date.hasPrefix(m.prefix)}.sorted{$0.date+$0.time > $1.date+$1.time}
    }
    private var list: [Expense] { rows(month,currency) }
    
    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width*(side ? 0.89 : 0.88),395)
            VStack(spacing:0) {
                header.frame(width:width).padding(.bottom,5).background(paper)
                ScrollView {
                VStack(spacing:0) {
                    summary(width)
                    book(width)
                    if month != Month(current) || selected != Month.calendar.component(.day,from:current) {
                    Button(languageCode == "ar" ? "العودة لليوم" : paperText(3)) {
                        let now = Month(current)
                        selected = Month.calendar.component(.day,from:current)
                        if month != now { turn((now.year-month.year)*12+now.number-month.number, keepSelection:true) }
                    }.font(.subheadline.weight(.medium)).padding(.horizontal,22).frame(height:42)
                        .background(Color(white:side ? 1 : 0.956),in:RoundedRectangle(cornerRadius:13))
                        .disabled(old != nil).padding(.top,18)
                    }
                    transactions(width).padding(.top,8)
                }.frame(width:width).frame(maxWidth:.infinity)
                }
            }
        }
        .background(paper.ignoresSafeArea()).foregroundStyle(Color(white:0.066))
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
            Button { guide = true } label: { Image(systemName:"gearshape").frame(width:44,height:44) }.accessibilityLabel(tr(1))
        }.foregroundStyle(.secondary).padding(.horizontal,-4)
        .overlay(Text(tr(0)).font(.system(size:19,weight:side ? .bold : .semibold))).disabled(old != nil)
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
        return VStack(alignment:side ? (direction(languageCode) == .rightToLeft ? .trailing : .leading) : .center,spacing:4) {
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Text(total.map { money($0,currency) } ?? "—")
                    .font(.system(size:width*(side ? 0.12 : 0.137),weight:side ? .heavy : .semibold)).monospacedDigit()
                    .contentTransition(.numericText(value:total ?? 0))
                Text(symbol(currency)).font(.title2.weight(.semibold))
            }.lineLimit(1).minimumScaleFactor(0.35).animation(reduce ? nil : .easeOut(duration:0.21),value:total)
            Text(caption + suffix)
                .font(.system(size:14)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,alignment:side ? (direction(languageCode) == .rightToLeft ? .trailing : .leading) : .center).padding(.top,side ? 16 : width*0.055).padding(.bottom,side ? 23 : width*0.14)
    }
    func turn(_ n: Int, keepSelection: Bool = false) {
        if old != nil { queued = n; return }
        let target = month.next(n)
        guard (1900...9999).contains(target.year) else { return }
        if !keepSelection { selected = Month(target.start) == Month(current) ? Month.calendar.component(.day,from:current) : 1 }
        if reduce { month = target; return }
        forward = n>0
        oldCurrency = currency
        old = month
        month = target

        progress = 0
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(17))
            withAnimation(.linear(duration:side ? 0.55 : 0.48),completionCriteria:.removed) { progress = 1 } completion: {
                old = nil
                progress = 0
                let pending = queued
                queued = 0
                if pending != 0 { turn(pending) }
            }
        }
    }
    func page(_ m: Month,_ w: CGFloat,_ code: String) -> some View {
        MonthSheet(side:side,month:m,width:w,today:month.key(min(selected ?? 1,month.count)),entries:Dictionary(grouping:rows(m,code),by: \.date),turn:{ turn($0) }) { day in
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
            if let old {
                let top = forward ? old : month
                page(forward ? month : old,w,forward ? currency : oldCurrency)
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
            .shadow(color:.black.opacity(0.085),radius:12,y:9)
            .shadow(color:.black.opacity(0.04),radius:2,y:2))
        .simultaneousGesture(DragGesture(minimumDistance:25).onEnded { v in
            if abs(v.translation.width)>max(45,abs(v.translation.height)*1.5) { turn(v.translation.width<0 ? 1 : -1) }
        })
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
        return HStack {
            VStack(alignment:.leading,spacing:4) {
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(appLocale)))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Text(total.map { prefix + money($0,currency) + " " + symbol(currency) } ?? tr(38))
                    .font(.system(size:24,weight:.bold)).monospacedDigit()
                    .contentTransition(.numericText(value:total ?? 0))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            Spacer(minLength:4)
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
                }
            }
        }.environment(\.layoutDirection,direction(languageCode))
    }
    func transactions(_ width: CGFloat) -> some View {
        let items = filtered
        return VStack(spacing:9) {
            dayHeader(items)
            if items.isEmpty {
                Button { add() } label: {
                    Text(tr(20)).font(.subheadline.weight(.medium))
                        .frame(maxWidth:.infinity).padding(.vertical,14)
                        .background(Color(white:side ? 1 : 0.96),in:RoundedRectangle(cornerRadius:14))
                }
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
                            .background(Color(white:grid ? (side ? 1 : 0.968) : (side ? 0.948 : 1)),in:RoundedRectangle(cornerRadius:18)).contentShape(Rectangle())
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
                    Badge(entry:group[j],size:width*0.079).rotationEffect(Angle.degrees(angle)).offset(x:CGFloat(j)*4)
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
            let edge = width * (1 - p*p*(3-2*p))
            let fold = max(0,width * 0.23 * sin(CGFloat.pi*p))
            let shade = LinearGradient(colors:[Color(white:0.73),Color(white:0.97),.white,Color(white:0.91),Color(white:0.76)],startPoint:.leading,endPoint:.trailing)
            content.mask(alignment:.leading) { Rectangle().frame(width:edge) }
                .overlay(alignment:.leading) {
                    Rectangle().fill(shade).frame(width:fold,height:height+24)
                        .shadow(color:.black.opacity(0.22),radius:10,x:6,y:1)
                        .rotationEffect(.degrees(4 * Double(sin(CGFloat.pi*p))))
                        .offset(x:edge-fold*0.70)
                        .opacity(Double(min(1,fold/14)))
                }.clipShape(RoundedRectangle(cornerRadius:21)).allowsHitTesting(false)
        } else {
            content.modifier(PaperTurn(t:t,height:height))
        }
    }
}
