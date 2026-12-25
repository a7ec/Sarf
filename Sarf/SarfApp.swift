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
    var body: some View {
        NavigationStack {
            Form {
                TextField("المتجر", text:$entry.merchant)
                TextField("المبلغ", text:$amount).keyboardType(.decimalPad)
                Picker("العملة",selection:$entry.currency) {
                    ForEach(Expense.scales.keys.sorted(),id:\.self) { Text($0).tag($0) }
                }
                Picker("التصنيف",selection:$entry.category) {
                    ForEach(categories.indices,id:\.self) { Text(labels[$0]).tag(categories[$0]) }
                }
                DatePicker("التاريخ والوقت",selection:$date)
                if entry.automatic { Text("المصدر · اختصارات الايفون").foregroundStyle(.secondary) }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
                if !entry.id.isEmpty {
                    Button("حذف الصرفية",role:.destructive) { deleting = true }
                        .confirmationDialog("حذف الصرفية؟",isPresented:$deleting) {
                            Button("حذف",role:.destructive) { submit(true) }
                        }
                }
            }
            .navigationTitle(entry.id.isEmpty ? "اضافة صرفية" : "تفاصيل الصرفية")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("الغاء") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("حفظ") { submit(false) } }
            }
            .disabled(saving).interactiveDismissDisabled(saving)
        }.environment(\.layoutDirection,.rightToLeft)
    }
    func submit(_ remove: Bool) {
        guard !saving else { return }
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                var item = entry
                if !remove {
                    let normalized = amount.trimmingCharacters(in:.whitespacesAndNewlines).map { c in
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
                Text("١. افتح الاختصارات واختر تشغيل تلقائي جديد، ثم المعاملة في المحفظة.")
                Text("٢. اختار بطاقتك وفعّل التشغيل الفوري.")
                Text("٣. اضف «سجل صرفية» من صرفياتي. اربط المبلغ واسم المتجر بتفاصيل المعاملة اذا كانت متاحة.")
                Text("٤. اختار رمز العملة مثل AED وراجع اول عملية بعد الدفع. تقدر تعدلها بالضغط عليها.")
                Button("افتح الاختصارات") { if let url = URL(string:"shortcuts://") { open(url) } }
            }.navigationTitle("ربط Apple Pay").toolbar { Button("تم") { dismiss() } }
        }.environment(\.layoutDirection,.rightToLeft)
    }
}
