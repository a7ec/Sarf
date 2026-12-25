import SwiftUI

@main
struct SarfApp: App {
    var body: some Scene {
        WindowGroup {
            CalendarScreen()
                .environment(\.layoutDirection, .leftToRight)
                .environment(\.calendar, Calendar(identifier: .gregorian))
                .preferredColorScheme(.light)
        }
    }
}

extension Expense: Identifiable {
    static func amount(_ units: Int64, _ code: String) -> String {
        let scale = scales[code] ?? 100
        let precision = scale == 1 ? 0 : (scale == 100 ? 2 : 3)
        return (Decimal(units) / Decimal(scale)).formatted(.number.precision(.fractionLength(precision)).locale(Locale(identifier: "en_US")))
    }
    var price: String { Self.amount(units, currency) + " " + symbol(currency) }
}
func symbol(_ code: String) -> String { code == "AED" ? "د.إ" : code }

let categories = ["", "cup", "cart", "car", "food", "fuel", "shop", "play", "other"]
let labels = ["تلقائي","قهوة","بقالة","مواصلات","مطاعم","وقود","تسوق","ترفيه","اخرى"]
struct Badge: View {
    let entry: Expense
    let size: CGFloat
    var index: Int {
        if let n = categories.firstIndex(of: entry.category), n > 0 { return n }
        let names = ["coffee|starbucks|cafe|قهوة|ستاربكس","lulu|carrefour|كارفور|لولو|supermarket","uber|careem|كريم|تاكسي|اوبر","food|talabat|مطعم|طلبات|burger|mcdonald","enoc|adnoc|اينوك|ادنوك","amazon|noon|mall|نون|مول","netflix|cinema|سينما|spotify"]
        return (names.firstIndex { entry.merchant.range(of: $0, options: [.regularExpression,.caseInsensitive]) != nil } ?? 7) + 1
    }
    var body: some View {
        let i = index
        let colors: [Color] = [.gray,.green,.blue,.black,.orange,.teal,.purple,.pink,.gray]
        Image(systemName: ["bag","cup.and.saucer.fill","cart.fill","car.fill","fork.knife","fuelpump.fill","bag.fill","play.fill","creditcard.fill"][i])
            .font(.system(size:size * 0.51,weight:.semibold)).foregroundStyle(.white)
            .frame(width:size,height:size).background(colors[i],in:RoundedRectangle(cornerRadius:size*0.26))
    }
}

struct Editor: View {
    @Environment(\.dismiss) var dismiss
    @State var entry: Expense
    @State var amount: String
    @State var date: Date
    @State var error = ""
    @State var deleting = false
    @State var saving = false
    let saved: ([Expense], Expense?) -> Void

    init(_ item: Expense, saved: @escaping ([Expense], Expense?) -> Void) {
        _entry = State(initialValue:item)
        _amount = State(initialValue:item.units == 0 ? "" : Expense.amount(item.units,item.currency).replacingOccurrences(of:",",with:""))
        _date = State(initialValue:Month.stamp.date(from:item.date+" "+item.time) ?? Date())
        self.saved = saved
    }
    @FocusState private var typing: Bool
    @State private var details = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let tint = Color(white:0.956)
    private var top: some View {
        HStack {
            Menu {
                Picker("العملة",selection:$entry.currency) {
                    ForEach(Expense.scales.keys.sorted(),id:\.self) { Text($0).tag($0) }
                }
            } label: {
                HStack {
                    Text(entry.currency == "AED" ? "AED (د.إ)" : entry.currency)
                    Image(systemName:"chevron.down").font(.caption).foregroundStyle(.secondary)
                }.font(.subheadline.weight(.medium)).padding(.horizontal,18)
                    .frame(height:44).background(tint,in:Capsule())
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName:"xmark").font(.headline).frame(width:44,height:44).background(tint,in:Circle())
            }.accessibilityLabel("اغلاق")
        }.environment(\.layoutDirection,.leftToRight)
    }
    private var keypad: some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:3),spacing:5) {
            ForEach(["1","2","3","4","5","6","7","8","9",".","0","delete"],id:\.self) { key in
                Button {
                    amount = AmountPad.press(key,on:amount,code:entry.currency)
                    error = ""
                } label: {
                    Group {
                        if key == "delete" { Image(systemName:"delete.left").font(.title2) }
                        else { Text(key).font(.system(size:27,design:.rounded)) }
                    }.frame(maxWidth:.infinity).frame(height:52)
                        .background(tint,in:RoundedRectangle(cornerRadius:19))
                }.accessibilityLabel(Text(key == "delete" ? "مسح رقم" : key == "." ? "فاصلة عشرية" : key))
                    .disabled(key == "." && Expense.scales[entry.currency] == 1)
            }
        }.environment(\.layoutDirection,.leftToRight)
    }
    private var more: some View {
        DisclosureGroup("تفاصيل الصرفية",isExpanded:$details) {
            Picker("التصنيف",selection:$entry.category) {
                ForEach(categories.indices,id:\.self) { Text(labels[$0]).tag(categories[$0]) }
            }.pickerStyle(.menu)
            DatePicker("التاريخ والوقت",selection:$date)
            if entry.automatic { Text("المصدر · اختصارات الايفون").foregroundStyle(.secondary) }
            if !entry.id.isEmpty {
                Button("حذف الصرفية",role:.destructive) { deleting = true }
                    .foregroundStyle(.red).padding(.vertical,10)
                    .confirmationDialog("حذف الصرفية؟",isPresented:$deleting) {
                        Button("حذف",role:.destructive) { submit(true) }
                    }
            }
        }.font(.subheadline).padding(.vertical,6)
    }
    var body: some View {
        ScrollView {
            VStack(spacing:14) {
                top
                VStack(spacing:4) {
                    Text("المبلغ").foregroundStyle(.secondary)
                    HStack(spacing:6) {
                        Text(symbol(entry.currency))
                        Text(amount.isEmpty ? "0" : amount).monospacedDigit()
                    }.environment(\.layoutDirection,.leftToRight)
                        .font(.system(size:44,weight:.semibold,design:.rounded))
                        .lineLimit(1).minimumScaleFactor(0.35)
                        .accessibilityElement(children:.combine)
                }.onTapGesture { typing = false }
                HStack {
                    Image(systemName:"storefront").foregroundStyle(.secondary)
                    TextField("اسم التاجر",text:$entry.merchant)
                        .focused($typing).submitLabel(.done).onSubmit { typing = false }
                    if typing {
                        Button("تم") { typing = false }.font(.headline)
                    }
                }.padding(.horizontal,16).frame(height:50)
                    .background(tint,in:RoundedRectangle(cornerRadius:18))
                if !typing { keypad }
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red) }
                Button { submit(false) } label: {
                    Text(entry.id.isEmpty ? "تم" : "حفظ").font(.headline)
                        .foregroundStyle(.white).frame(maxWidth:.infinity).frame(height:54)
                        .background(.black,in:RoundedRectangle(cornerRadius:19))
                }.disabled(amount.isEmpty).opacity(amount.isEmpty ? 0.4 : 1)
                more
            }.padding(22).animation(reduce ? nil : .easeInOut(duration:0.2),value:typing)
        }.scrollDismissesKeyboard(.interactively)
            .background(.white).tint(.black).buttonStyle(.plain)
            .disabled(saving).interactiveDismissDisabled(saving)
            .environment(\.layoutDirection,.rightToLeft)
            .presentationDetents([.height(635),.large])
            .presentationBackground(.white).presentationCornerRadius(36)
    }
    func submit(_ remove: Bool) {
        guard !saving else { return }
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                var item = entry
                if !remove {
                    let raw = amount.hasSuffix(".") ? String(amount.dropLast()) : amount
                    let normalized = raw.trimmingCharacters(in:.whitespacesAndNewlines).map { c in
                        c.wholeNumberValue.map { String($0) } ?? ("٫,".contains(c) ? "." : String(c))
                    }.joined()
                    guard normalized.range(of:"^[0-9]+([.][0-9]+)?$",options:.regularExpression) != nil,
                          let value = Double(normalized) else { throw LedgerError.amount }
                    let row = try Expense.captured(amount:value,merchant:item.merchant,code:item.currency,now:date)
                    item.units = row.units
                    item.date = row.date
                    item.time = row.time
                    item.merchant = row.merchant
                }
                let rows = try await Ledger.shared.apply(.init(op:remove ? "delete":"save",row:item))
                saved(rows,remove ? nil:item)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct Guide: View {
    @Environment(\.openURL) var open
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                Text("١. افتح الاختصارات واختر «التشغيل التلقائي»، ثم + واختر «المعاملة».")
                Text("٢. اختار البطاقة و«تشغيل فورا»، ثم انشئ تشغيل تلقائي فارغ.")
                Text("٣. اضف «سجل صرفية بعملة المعاملة» من صرفياتي. اذا عندك الاجراء القديم، استبدله عشان ما تتكرر الصرفية.")
                Text("٤. في «المبلغ مع العملة» اختار متغير المعاملة، واضغط عليه واختار «المبلغ». في «التاجر» اختار نفس المتغير ثم «التاجر».")
                Text("٥. احفظ وراجع المبلغ والعملة عقب اول دفعة. اذا ما وصلت العملة، استخدم «سجل صرفية» وحدد رمز عملة الدفع بنفسك. التطبيق ما يحوّل العملات.")
                Button("افتح الاختصارات") { if let url = URL(string:"shortcuts://") { open(url) } }
            }.navigationTitle("ربط Apple Pay").toolbar { Button("تم") { dismiss() } }
        }.environment(\.layoutDirection,.rightToLeft)
    }
}
