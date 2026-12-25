import SwiftUI

struct CalendarScreen: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var month = Month(Date())
    @State private var data = [Expense]()
    @State private var currency = "AED"
    @State private var sort = 0
    @State private var editor: Expense?
    @State private var guide = false
    @State private var error = ""
    @State private var selected: Int?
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
        data.filter{$0.currency == code && $0.date.hasPrefix(m.prefix)}.sorted{$0.date+$0.time > $1.date+$1.time}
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
                    transactions(width)
                }.frame(width:width).frame(maxWidth:.infinity)
            }
            .scrollDisabled(selected != nil)
            .overlayPreferenceValue(DayFrames.self) { frames in
                GeometryReader { proxy in
                    if let day = selected, let anchor = frames[day] {
                        let rect = proxy[anchor]
                        let items = list.filter{$0.date == month.key(day)}
                        Receipt(day:day,month:month,items:items,code:currency,center:CGPoint(x:rect.midX,y:rect.midY),width:width*0.91,screen:proxy.size) { row in
                            withAnimation(motion) { selected = nil }
                            if let row { editor = row }
                        }
                    }
                }
            }
        }
        .background(Color.white.ignoresSafeArea()).foregroundStyle(Color(white:0.066))
        .buttonStyle(.plain)
        .sheet(item:$editor) { item in
            Editor(item) { fresh,row in
                data = fresh
                if let row, let d = Month.stamp.date(from:row.date+" "+row.time) {
                    month = Month(d); currency = row.currency
                }
                chooseCurrency()
            }
        }
        .sheet(isPresented:$guide) { Guide() }
        .task { await reload() }
        .onReceive(NotificationCenter.default.publisher(for:.sarfChanged)) { _ in Task { await reload() } }
        .onChange(of:phase) { _,state in if state == .active { Task { await reload() } } }
        .alert("تعذرت قراءة الصرفيات",isPresented:Binding(get:{!error.isEmpty},set:{_ in error=""})) {
            Button("حاول مرة ثانية") { Task { await reload() } }
        } message: { Text(error) }
    }
    func chooseCurrency() {
        if let code = currencies.first, !currencies.contains(currency) { currency = code }
    }
    @MainActor func reload() async {
        do {
            let fresh = try await Ledger.shared.read()
            let now = Date()
            if Month(current) != Month(now) && month == Month(current) { month = Month(now); selected = nil }
            current = now
            data = fresh
            chooseCurrency()
        } catch { self.error = error.localizedDescription }
    }
    var header: some View {
        HStack {
            Button { add() } label: { Image(systemName:"plus").frame(width:44,height:44) }.accessibilityLabel("اضافة صرفية")
            Spacer()
            Button { guide = true } label: { Image(systemName:"info.circle").frame(width:44,height:44) }.accessibilityLabel("ربط الاختصارات")
        }.foregroundStyle(.secondary).padding(.horizontal,-14)
        .overlay(Text("صرفياتي").font(.system(size:19,weight:.semibold))).disabled(old != nil)
    }
    func add() {
        let d = Month(current) == month ? Date() : month.start
        editor = Expense(id:"",merchant:"",units:0,currency:currency,date:month.key(Month.calendar.component(.day,from:d)),time:String(Month.stamp.string(from:Date()).suffix(5)),category:"",automatic:false)
    }
    func summary(_ width: CGFloat) -> some View {
        let m = old ?? month
        let code = old == nil ? currency : oldCurrency
        let total = rows(m,code).reduce(Int64(0)){$0+$1.units}
        return VStack(spacing:4) {
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Text(Expense.amount(total,code)).font(.system(size:width*0.137,weight:.semibold)).monospacedDigit()
                    .contentTransition(.numericText(value:Double(total)))
                Text(symbol(code)).font(.title2.weight(.semibold))
            }.lineLimit(1).minimumScaleFactor(0.47).animation(reduce ? nil : .easeInOut(duration:0.38),value:total)
            HStack {
                Text("مجموع صرفيات "+m.name).contentTransition(.opacity)
                if currencies.count>1 {
                    Menu(code) { ForEach(currencies,id:\.self) { c in Button(c){ currency=c } } }
                }
            }.font(.system(size:14)).foregroundStyle(.secondary)
        }.padding(.top,width*0.055).padding(.bottom,width*0.14)
    }
    func turn(_ n: Int) {
        if old != nil { queued = n; return }
        let target = month.next(n)
        guard (1900...9999).contains(target.year) else { return }
        if reduce { month = target; chooseCurrency(); return }
        forward = n>0
        oldCurrency = currency
        old = month
        month = target
        chooseCurrency()
        progress = 0
        Task { @MainActor in
            await Task.yield()
            withAnimation(.linear(duration:0.75),completionCriteria:.removed) { progress = 1 } completion: {
                old = nil
                progress = 0
                let pending = queued
                queued = 0
                if pending != 0 { turn(pending) }
            }
        }
    }
    func page(_ m: Month,_ w: CGFloat,_ code: String) -> some View {
        MonthSheet(month:m,width:w,today:String(Month.stamp.string(from:current).prefix(10)),entries:Dictionary(grouping:rows(m,code),by: \.date),turn:turn) { day in
            guard old == nil else { return }
            withAnimation(motion) { selected = day }
        }
    }
    func book(_ w: CGFloat) -> some View {
        let height = MonthSheet.height(month,w)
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
                    .modifier(PaperTurn(t:forward ? progress : 1-progress,height:MonthSheet.height(top,w)))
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
        .animation(reduce ? nil : .easeInOut(duration:0.55),value:height)
        .simultaneousGesture(DragGesture(minimumDistance:25).onEnded { v in
            if abs(v.translation.width)>max(45,abs(v.translation.height)*1.5) { turn(v.translation.width<0 ? 1 : -1) }
        })
    }
    func subtitle(_ e: Expense, single: Bool) -> String {
        let date = String(e.date.suffix(2)) + " " + month.name
        return single ? date + " · " + e.time : date
    }
    func transactions(_ width: CGFloat) -> some View {
        let days = Dictionary(grouping:list,by: \.date)
        let dates = days.keys.sorted{sort == 2 ? $0<$1 : $0>$1}
        let groups = sort == 1 ? list.sorted{$0.units>$1.units}.map{[$0]} : dates.compactMap{days[$0]}
        return VStack(spacing:5) {
            HStack {
                Text("صرفيات الشهر").font(.headline)
                Spacer()
                Menu {
                    Picker("ترتيب",selection:$sort) {
                        Text("الاحدث").tag(0); Text("الاعلى مبلغا").tag(1); Text("الاقدم").tag(2)
                    }
                } label: {
                    HStack { Text(["الاحدث","الاعلى","الاقدم"][sort]); Image(systemName:"chevron.down").font(.caption2) }
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal,12).padding(.vertical,7).background(Color(white:0.965),in:Capsule())
                }
            }.padding(.bottom,5)
            if groups.isEmpty {
                Text("ما عندك صرفيات في هالشهر").foregroundStyle(.secondary).padding(.top)
                Button("ربط Apple Pay بالاختصارات") { guide = true }.foregroundStyle(.blue).padding()
            }
            ForEach(groups.indices,id:\.self) { i in
                let group = groups[i]
                if let first = group.first {
                    Button {
                        if group.count == 1 { editor = first }
                        else { withAnimation(motion) { selected = Int(first.date.suffix(2)) } }
                    } label: {
                        HStack(spacing:14) {
                            ZStack {
                                ForEach(Array(group.prefix(3).indices.reversed()),id:\.self) { j in
                                    Badge(entry:group[j],size:33).offset(x:CGFloat(j)*4,y:CGFloat(j)*(-4))
                                }
                            }
                            VStack(alignment:.leading,spacing:2) {
                                Text(group.count == 1 ? first.merchant : String(group.count)+" صرفيات").font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(subtitle(first,single:group.count == 1)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength:0)
                            Text(Expense.amount(group.reduce(0){$0+$1.units},currency)+" "+symbol(currency)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        }.frame(minHeight:44).contentShape(Rectangle())
                    }
                }
            }
            if month != Month(current) { Button("الرجوع للشهر الحالي"){ month=Month(current);chooseCurrency() }.padding() }
        }.padding(.top,width*0.11).padding(.bottom,22).disabled(old != nil)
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
    static func height(_ m: Month,_ w: CGFloat) -> CGFloat { 74 + w*(0.085+CGFloat(m.weeks)*0.122) }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Text(month.name).font(.headline).padding(.leading,8)
                Text(String(month.year)).foregroundStyle(.secondary).padding(.leading,6)
                Spacer()
                ForEach([-1,1],id:\.self) { n in
                    Button { turn(n) } label: {
                        Image(systemName:n<0 ? "chevron.left":"chevron.right").font(.body).foregroundStyle(.secondary).frame(width:44,height:44)
                    }.accessibilityLabel(n<0 ? "الشهر السابق":"الشهر التالي")
                }
            }.frame(height:44)
            HStack(spacing:0) {
                ForEach(["الاثنين","الثلاثاء","الاربعاء","الخميس","الجمعة","السبت","الاحد"],id:\.self) { name in
                    Text(name).font(.system(size:width*0.032)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity)
                }
            }.frame(height:width*0.085)
            let previous = month.next(-1).count
            ForEach(0..<month.weeks,id:\.self) { week in
                HStack(spacing:0) {
                    ForEach(0..<7,id:\.self) { column in
                        cell(week*7+column+1-month.offset,previous).frame(maxWidth:.infinity)
                    }
                }.frame(height:width*0.122)
            }
        }.padding(.horizontal,width*0.04)
        .frame(width:width,height:Self.height(month,width))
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
            let title = [String(day),month.name,String(group.count),"صرفيات"].joined(separator:" ")
            let label = face(day,group,today == key)
            Button(action: { choose(day) }, label: { label })
                .disabled(group.isEmpty)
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
        let p = min(1,max(0,t/0.67))
        let y = height*(1-p*p*(3-2*p))
        let phase = Double.pi * pow(Double(max(t,0)),1.65)
        let depth = height * 0.53 * CGFloat(pow(max(0.0,sin(phase)),1.45))
        let angle: CGFloat = -4.7*sin(CGFloat.pi*p)
        content.mask(alignment:.top) {
            Rectangle().frame(height:y).rotationEffect(.degrees(Double(angle)),anchor:.bottom)
        }.overlay(alignment:.top) {
            RoundedRectangle(cornerRadius:14).fill(LinearGradient(colors:[Color(white:0.87),.white,.white,Color(white:0.94),Color(white:0.76)],startPoint:.top,endPoint:.bottom))
                .frame(height:depth).shadow(color:.black.opacity(0.18),radius:6,y:5)
                .rotationEffect(.degrees(Double(angle)),anchor:.bottom).offset(y:y-depth)
        }.allowsHitTesting(false)
    }
}

struct Receipt: View {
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
                    Text(String(day)+" "+month.name)
                    Spacer()
                    Text(Expense.amount(items.reduce(0){$0+$1.units},code)+" "+symbol(code))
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
            }.position(x:x,y:y).accessibilityLabel("اغلاق")
        }
    }
}
