import SwiftUI

private enum Appearance: String {
    case system, light, dark
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@main
struct SarfApp: App {
    @AppStorage("appearance") private var appearance: Appearance = .system
    @AppStorage("language") var language = "ar"
    @AppStorage("firstWeekday") var firstWeekday = 2
    private var displayCalendar: Calendar {
        var c = Month.calendar
        c.firstWeekday = firstWeekday
        return c
    }
    var body: some Scene {
        WindowGroup {
            CalendarScreen().environment(\.locale,Locale(identifier:language))
                .environment(\.layoutDirection, .leftToRight)
                .environment(\.calendar, displayCalendar)
                .preferredColorScheme(appearance.scheme)
        }
    }
}

extension Expense: Identifiable {
    static func amount(_ units: Int64, _ code: String) -> String {
        let scale = scales[code] ?? 100
        let precision = String(scale).count - 1
        return (Decimal(units) / Decimal(scale)).formatted(.number.precision(.fractionLength(precision)).locale(Locale(identifier: "en_US")))
    }
    var price: String { money(value,currency) + " " + symbol(currency) }
}
func symbol(_ code: String) -> String { languageCode == "ar" && code == "AED" ? "د.إ" : code }

let categories = ["", "cup", "cart", "car", "food", "fuel", "shop", "play", "other"]

struct Badge: View {
    static let icons = ["bag","cup.and.saucer.fill","cart.fill","car.fill","fork.knife","fuelpump.fill","bag.fill","play.fill","creditcard.fill"]
    @Environment(\.merchantColors) private var palette
    let entry: Expense
    let size: CGFloat
    var index: Int {
        if let n = categories.firstIndex(of: entry.category), n > 0 { return n }
        return MerchantClassifier.index(entry.merchant)
    }
    var body: some View {
        let i = index
        let color = merchantTint(palette[entry.colorKey] ?? 0)
        Image(systemName: Self.icons[i])
            .font(.system(size:size * 0.51,weight:.semibold)).foregroundStyle(Color.black)
            .frame(width:size,height:size).background(color,in:RoundedRectangle(cornerRadius:size*0.26))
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
    @State private var picking = false
    @FocusState private var field: Input?
    private enum Input { case merchant, amount }
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        HStack(spacing:12) {
                            Menu {
                                Picker(tr(18),selection:$entry.category) {
                                    ForEach(categories.indices,id:\.self) { Text(tr(29+$0)).tag(categories[$0]) }
                                }
                            } label: {
                                Badge(entry:entry,size:38).overlay(alignment:.bottomTrailing) {
                                    Image(systemName:"chevron.down.circle.fill").symbolRenderingMode(.palette)
                                        .foregroundStyle(parchment,ink).font(.caption).offset(x:3,y:3)
                                }
                            }.buttonStyle(.borderless).accessibilityLabel(tr(18))
                            TextField(tr(23),text:$entry.merchant).font(.headline).focused($field,equals:.merchant)
                                .submitLabel(.next).onSubmit { field = .amount }
                        }
                        HStack {
                            Button { field = nil; picking = true } label: {
                                HStack(spacing:4) {
                                    Text(entry.currency).font(.headline)
                                    Image(systemName:"chevron.down").font(.caption2)
                                }
                            }.buttonStyle(.borderless)
                            TextField("0.00",text:$amount).keyboardType(.decimalPad)
                                .font(.system(size:36,weight:.semibold,design:.rounded)).minimumScaleFactor(0.55)
                                .frame(minHeight:60)
                                .multilineTextAlignment(.trailing).focused($field,equals:.amount)
                                .accessibilityLabel(tr(22))
                        }
                    }
                    Section {
                        DatePicker(tr(25),selection:$date,in:Month.calendar.date(from:DateComponents(year:1996,month:1,day:1))!...)
                        Picker(tr(18),selection:$entry.category) {
                            ForEach(categories.indices,id:\.self) { i in
                                Text(i == 0 ? tr(29)+" · "+tr(29+MerchantClassifier.index(entry.merchant)) : tr(29+i)).tag(categories[i])
                            }
                        }
                        if entry.automatic { LabeledContent(tr(14),value:entry.captureLabel) }
                    }
                    if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red) }
                    if !entry.id.isEmpty {
                        Button(tr(26),role:.destructive) { deleting = true }
                            .confirmationDialog(tr(26),isPresented:$deleting) {
                                Button(tr(27),role:.destructive) { submit(true) }
                            }
                    }
                }.sarfRows()
            }.sarfForm()
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(entry.id.isEmpty ? tr(20) : tr(24)).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {
                        Button { dismiss() } label: { Image(systemName:"xmark") }
                    }
                    ToolbarItem(placement:.confirmationAction) {
                        Button { submit(false) } label: { Image(systemName:"checkmark") }
                            .buttonStyle(.borderedProminent).disabled(amount.isEmpty).accessibilityLabel(tr(28))
                    }
                    ToolbarItemGroup(placement:.keyboard) {
                        Spacer()
                        Button(tr(21)) { field = nil }
                    }
                }
        }.disabled(saving).interactiveDismissDisabled(saving).tint(ink)
            .environment(\.layoutDirection,direction(languageCode))
            .sheet(isPresented:$picking) { CurrencyList(code:$entry.currency) }
            .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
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
            } catch { self.error = languageCode == "ar" ? error.localizedDescription : tr(39) + " · " + tr(22) + " (" + entry.currency + ")" }
        }
    }
}

private var automationTitle: String {
    languageCode == "ar" ? "التسجيل التلقائي" : "Apple Pay & bank alerts"
}

private extension Expense {
    var captureLabel: String {
        switch captureSource {
        case .wallet: return "Apple Pay"
        case .bank: return languageCode == "ar" ? "إشعار البنك" : "Bank alert"
        case .both: return languageCode == "ar" ? "Apple Pay وإشعار البنك" : "Apple Pay + bank alert"
        case nil: return automatic ? tr(16) : tr(17)
        }
    }
}

struct Guide: View {
    var body: some View {
        List {
            Group {
                Section {
                    Link(destination:URL(string:"https://www.icloud.com/shortcuts/38522d3d4eab46599d9db7b09294494b")!) {
                        Label(languageCode == "ar" ? "تحميل اختصار صرفياتي" : "Get the Sarf shortcut", systemImage:"arrow.down.circle.fill")
                    }
                } footer: {
                    Text(languageCode == "ar" ? "أضف الاختصار، ثم افتح «التشغيل التلقائي». اختر بطاقة الدفع أو تطبيق البنك، وحدّد الاختصار واختر «تشغيل فورًا» إذا توفر." : "Add the shortcut. In Automation, choose your payment card or bank app, select the shortcut and choose Run Immediately if available.")
                }
                NavigationLink(languageCode == "ar" ? "قوالب إشعارات البنك" : "Bank templates") {
                    AlertPreview()
                }
            }.sarfRows()
        }.sarfForm().navigationTitle(automationTitle)
    }
}

private struct AlertPreview: View {
    @State private var app = ""
    @State private var sample = ""
    @State private var amount = ""
    @State private var code = ""
    @State private var seller = ""
    @AppStorage(BankAlert.rulesKey) private var data = Data()
    @State private var saved = false
    private var arabic: Bool { languageCode == "ar" }
    private var rules:[BankAlert.Rule] { (try? JSONDecoder().decode([BankAlert.Rule].self,from:data)) ?? [] }
    private func persist(_ list:[BankAlert.Rule]) {
        if let encoded = try? JSONEncoder().encode(list) { data = encoded }
    }
    private func save(_ rule:BankAlert.Rule) {
        var list = rules.filter { $0.bank != rule.bank || $0.fingerprint != rule.fingerprint }
        list.append(rule)
        persist(list)
        sample = ""; seller = ""; amount = ""; code = ""
        saved = true
    }
    @State private var reviewing = false
    private var bankName:String { app.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var hasSample:Bool { !sample.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
    private func resetFields() {
        reviewing = false
        seller = ""; amount = ""; code = ""
    }
    private func reviewSample() {
        let row = BankAlert.parse(app:bankName,title:"",body:sample,rules:rules)
        seller = row?.merchant ?? ""
        code = row?.currency ?? ""
        amount = row.map { Expense.amount($0.units,$0.currency).replacingOccurrences(of:",",with:"") } ?? ""
        reviewing = true
    }
    private var inputs:some View {
        Section {
            Text(arabic ? "القالب يعلّم صرفياتي وين يلقى مبلغ الشراء واسم التاجر في إشعارات بنكك." : "A template tells Sarf where to find the purchase amount and merchant in your bank alerts.")
                .font(.subheadline)
            TextField(arabic ? "اسم تطبيق البنك مثل ما يظهر في الإشعار" : "Bank app name as shown",text:$app)
            TextField(arabic ? "الصق نص إشعار شراء بدون العنوان" : "Paste a purchase alert without the title",text:$sample,axis:.vertical)
                .lineLimit(3...7)
            if !hasSample && bankName.isEmpty {
                Button(arabic ? "جرّب بمثال" : "Try an example") {
                    app = "Example Bank"
                    sample = arabic ? "خصمAED12.50 من حساب *000 لدى المقهى متبقي AED30.00" : "Purchase AED 12.50 at Cafe. Available balance AED 30"
                }
            }
            if hasSample {
                Button(arabic ? "مسح الإشعار" : "Clear alert") {
                    sample = ""
                    if app == "Example Bank" { app = "" }
                }
            }
            if !reviewing {
                Button(arabic ? "استخراج بيانات الشراء" : "Find purchase details") { reviewSample() }
                    .disabled(bankName.isEmpty || !hasSample || sample.utf8.count > 4096)
            }
        } header: { Text(arabic ? "١ · اختر إشعار شراء" : "1 · Choose a purchase alert") }
          footer: {
            Text(arabic ? "بدّل أرقام البطاقة والحساب بأصفار قبل اللصق. المعاينة على جهازك وما تسجّل مصروف." : "Replace card and account digits with zeros before pasting. Preview stays on your device and records no expense.")
            if sample.utf8.count > 4096 {
                Text(arabic ? "النص طويل. الصق إشعار واحد بس." : "Text too long. Paste just one alert.")
            }
        }
    }

    private var guidance:String {
        if seller.isEmpty { return arabic ? "اكتب اسم التاجر مثل ما ورد في الإشعار." : "Enter the merchant exactly as shown in the alert." }
        if amount.isEmpty { return arabic ? "اكتب مبلغ الشراء بدون فواصل الآلاف." : "Enter the purchase amount without thousands separators." }
        if code.count != 3 { return arabic ? "اكتب رمز العملة من ثلاثة أحرف مثل AED." : "Enter a three-letter currency such as AED." }
        return arabic ? "راجع البيانات مع الإشعار. إذا تكرر المبلغ أو اسم التاجر، جرّب إشعار ثاني." : "Check the details against the alert. If the amount or merchant repeats, try another alert."
    }
    @ViewBuilder private var preview:some View {
        let rule = BankAlert.learn(app:bankName,body:sample,amount:amount,currency:code,merchant:seller)
        Section {
            Text(arabic ? "تأكد إن المبلغ هو قيمة الشراء، مب الرصيد المتبقي. عدّل أي خانة تحتاج تصحيح." : "Check the purchase amount against the alert. Avoid using the remaining balance. Edit any field below.")
                .font(.subheadline)
            LabeledContent(tr(13)) {
                TextField(arabic ? "اسم التاجر" : "Merchant name",text:$seller)
            }
            LabeledContent(tr(22)) {
                TextField("12.50",text:$amount).keyboardType(.decimalPad)
            }
            LabeledContent(arabic ? "العملة" : "Currency") {
                TextField("AED",text:$code).textInputAutocapitalization(.characters)
            }
            if let rule, let row = BankAlert.parse(app:bankName,title:"",body:sample,rules:[rule]),
               row.units > 0, row.currency == code.trimmingCharacters(in:.whitespacesAndNewlines).uppercased(),
               BankAlert.bankKey(row.merchant) == BankAlert.bankKey(seller) {
                Label(row.merchant+" · "+row.price,systemImage:"checkmark.circle")
                    .font(.subheadline.weight(.semibold))
                if bankName == "Example Bank" {
                    Button(arabic ? "جرّب إشعار بنكك" : "Use your own alert") { app = ""; sample = "" }
                } else if rules.contains(rule) {
                    Text(arabic ? "هالقالب محفوظ عندك." : "This template is already saved.")
                } else {
                    Button(arabic ? "تأكيد وحفظ القالب" : "Confirm and save template") { save(rule) }
                }
            } else {
                Text(guidance).font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text(arabic ? "٢ · راجع بيانات الشراء" : "2 · Review purchase details") }
          footer: { Text(arabic ? "نحفظ اسم التطبيق وطريقة ترتيب البيانات فقط. جرّب إشعار ثاني من نفس البنك عشان تتأكد." : "Only the app name and field pattern are saved. Try another alert from the same bank to check it.") }
    }

    var body: some View {
        Form {
            Group {
                inputs
                if reviewing && hasSample && !bankName.isEmpty { preview }
                if !rules.isEmpty {
                    Section(arabic ? "القوالب المحفوظة" : "Saved templates") {
                        ForEach(Array(rules.enumerated()),id:\.offset) { index, rule in
                            HStack {
                                Text(rule.bank+" · "+String(index+1))
                                Spacer()
                                Button(role:.destructive) { persist(rules.filter { $0 != rule }) } label: {
                                    Image(systemName:"trash").accessibilityLabel(arabic ? "حذف القالب" : "Delete template")
                                }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }.sarfRows()
        }.sarfForm().navigationTitle(arabic ? "قوالب إشعارات البنك" : "Bank templates")
            .navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .onChange(of:sample) { _,_ in resetFields() }
            .onChange(of:app) { _,_ in resetFields() }
            .alert(arabic ? "تم حفظ القالب" : "Template saved",isPresented:$saved) { Button(tr(21)) {} }
    }
}

private struct MerchantColors: EnvironmentKey {
    static let defaultValue: [String:Int] = [:]
}
extension EnvironmentValues {
    var merchantColors: [String:Int] {
        get { self[MerchantColors.self] }
        set { self[MerchantColors.self] = newValue }
    }
}

extension Rates {
    static var cached: Rates {
        (try? JSONDecoder().decode(Self.self,from:UserDefaults.standard.data(forKey:"exchange") ?? Data())) ?? Rates(time_last_update_unix:0,rates:[:])
    }

    static func updated() async -> Rates {
        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        guard now - defaults.double(forKey:"rateAttempt") > 3600, now - cached.time_last_update_unix >= 86400 else { return cached }
        defaults.set(now,forKey:"rateAttempt")
        do {
            let (data,response) = try await URLSession.shared.data(from:URL(string:"https://open.er-api.com/v6/latest/USD")!)
            let fresh = try JSONDecoder().decode(Self.self,from:data)
            guard (response as? HTTPURLResponse)?.statusCode == 200, fresh.rates["USD"] == 1,
                  fresh.time_last_update_unix > cached.time_last_update_unix else { return cached }
            defaults.set(data,forKey:"exchange")
            return fresh
        } catch { return cached }
    }
}

func money(_ number: Double,_ code: String) -> String {
    number.formatted(.number.precision(.fractionLength(String(Expense.scales[code] ?? 100).count-1)).locale(appLocale))
}
extension Month {
    var localizedName: String { var c = Calendar(identifier:.gregorian); c.locale = appLocale; return c.monthSymbols[number-1] }
}
var weekdayNames: [String] {
    var c = Calendar(identifier:.gregorian)
    c.locale = appLocale
    let names = c.shortWeekdaySymbols
    let shift = Month.firstWeekday - 1
    return Array(names.dropFirst(shift)) + Array(names.prefix(shift))
}

struct CurrencyList: View {
    @Binding var code: String
    @Environment(\.dismiss) var dismiss
    @State private var search = ""
    var body: some View {
        NavigationStack {
            List(Expense.scales.keys.sorted().filter { id in
                search.isEmpty || id.localizedCaseInsensitiveContains(search) || (appLocale.localizedString(forCurrencyCode:id) ?? "").localizedCaseInsensitiveContains(search)
            },id:\.self) { id in
                Button { code=id; dismiss() } label: {
                    HStack {
                        Text(id).font(.headline)
                        Text(appLocale.localizedString(forCurrencyCode:id) ?? "").foregroundStyle(.secondary)
                        Spacer()
                        if code == id { Image(systemName:"checkmark") }
                    }
                }.sarfRows()
            }.sarfForm().searchable(text:$search).navigationTitle(tr(2))
                .toolbar { Button(tr(21)) { dismiss() } }
        }.tint(ink)
    }
}

struct Preferences: View {
    private func settingLabel(_ title:String,_ symbol:String,_ color:Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName:symbol).font(.system(size:15,weight:.medium))
                .foregroundStyle(ink).frame(width:30,height:30)
                .background(color.opacity(0.24),in:RoundedRectangle(cornerRadius:9))
        }
    }
    @AppStorage("appearance") private var appearance: Appearance = .system
    @Binding var currency: String
    @AppStorage("sideBinding") var side = false
    @AppStorage("firstWeekday") var firstWeekday = 2
    private var weekLabel:String {
        let labels = "بداية الأسبوع|Week starts on|每周开始日|सप्ताह की शुरुआत|Inicio de semana|Début de semaine|সপ্তাহের শুরু|Início da semana|Начало недели|ہفتے کا آغاز|Awal minggu|Wochenbeginn|週の開始日|Haftanın ilk günü|한 주의 시작|Inizio settimana|Ngày đầu tuần|வாரத் தொடக்கம்|Mwanzo wa wiki"
        return labels.components(separatedBy:"|")[languageIDs.firstIndex(of:language) ?? 1]
    }
    private var weekdays:[String] {
        var c = Month.calendar
        c.locale = appLocale
        return c.weekdaySymbols
    }
    @AppStorage("grid") var grid = false
    @AppStorage("language") var language = "ar"
    @AppStorage("rollingWeek") var rollingWeek = false
    @AppStorage("rollingMonth") var rollingMonth = false
    @State private var choosing = false
    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Picker(language == "ar" ? "المظهر" : "Appearance",selection:$appearance) {
                            Text(language == "ar" ? "حسب الجهاز" : "System").tag(Appearance.system)
                            Text(language == "ar" ? "عادي" : "Light").tag(Appearance.light)
                            Text(language == "ar" ? "داكن" : "Dark").tag(Appearance.dark)
                        }.pickerStyle(.segmented)
                    } header: {
                        settingLabel(language == "ar" ? "المظهر" : "Appearance","circle.lefthalf.filled",.purple)
                    }
                    Section {
                        Button { choosing = true } label: { LabeledContent { Text(currency) } label: { settingLabel(tr(2),"banknote",.mint) } }
                        Picker(selection:$language) {
                            ForEach(languageIDs,id:\.self) { id in
                                Text(Locale(identifier:id).localizedString(forLanguageCode:id) ?? id).tag(id)
                            }
                        } label: { settingLabel(tr(3),"globe",.blue) }
                        NavigationLink { Guide() } label: { settingLabel(automationTitle,"bolt.fill",.orange) }
                    }
                    DisclosureGroup(languageCode == "ar" ? "العرض والتقويم" : "Display & calendar") {
                        Picker(paperText(0),selection:$side) {
                            Text(paperText(1)).tag(true)
                            Text(paperText(2)).tag(false)
                        }
                        Picker(weekLabel,selection:$firstWeekday) {
                            ForEach(1...7,id:\.self) { i in Text(weekdays[i-1]).tag(i) }
                        }
                        Toggle(paperText(4),isOn:$grid)
                        ForEach(0..<2,id:\.self) { i in
                            VStack(alignment:.leading,spacing:9) {
                                Text(periodText(i)).font(.subheadline.weight(.semibold))
                                Picker(periodText(i),selection:i == 0 ? $rollingMonth : $rollingWeek) {
                                    Text(periodText(i+3)).tag(false)
                                    Text(periodText(i+5)).tag(true)
                                }.pickerStyle(.segmented)
                            }.padding(.vertical,4)
                        }
                    }
                    Section {
                        Link("Rates By ExchangeRate-API",destination:URL(string:"https://www.exchangerate-api.com")!)
                    } footer: {
                        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
                        let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
                        HStack {
                            Text(languageCode == "ar" ? "إصدار التطبيق" : "App version")
                            Spacer()
                            Text(verbatim:version + " (" + build + ")").monospacedDigit()
                                .environment(\.layoutDirection,.leftToRight)
                        }
                    }.font(.footnote).foregroundStyle(.secondary)
                }.sarfRows()
            }.sarfForm().navigationBarTitleDisplayMode(.inline).navigationTitle(tr(1))
                .sheet(isPresented:$choosing) { CurrencyList(code:$currency) }
        }.tint(ink).environment(\.locale,Locale(identifier:language)).environment(\.layoutDirection,direction(language))
            .onAppear { if language == "fa" { language = "ar" } }
    }
}


let languageIDs = "ar en zh hi es fr bn pt ru ur id de ja tr ko it vi ta sw".components(separatedBy:" ")
var languageCode: String { UserDefaults.standard.string(forKey:"language") ?? "ar" }
var appLocale: Locale { Locale(identifier:languageCode) }
func direction(_ id: String) -> LayoutDirection { ["ar","ur","fa"].contains(id) ? .rightToLeft : .leftToRight }
func tr(_ index: Int) -> String { (translations[languageCode] ?? translations["en"]!)[index] }
private let translations: [String:[String]] = [
    "ar": "صرفياتي|الإعدادات|عملة العرض|اللغة|إعداد Apple Pay|اليوم|المصروفات|ما سجّلت مصروفات في هالفترة|الترتيب|الأحدث|الأعلى مبلغًا|الأقدم|الأقل مبلغًا|التاجر|المصدر|الكل|اختصارات|يدوي|التصنيف|مسح الفلاتر|إضافة مصروف|تم|المبلغ|اسم التاجر|التفاصيل|التاريخ والوقت|حذف المصروف|حذف|حفظ|تلقائي|قهوة|بقالة|مواصلات|مطاعم|وقود|تسوق|ترفيه|اخرى|سعر الصرف غير متوفر|تعذر اكمال العملية|حاول مرة ثانية|في الاختصارات اختر تشغيل تلقائي ← معاملة ← البطاقة ← تشغيل فورا. اضف اجراء صرفياتي مرة وحدة واربط المبلغ والتاجر بالمعاملة. راجع العملة عقب اول دفعة.".components(separatedBy:"|"),
    "en": "My expenses|Settings|Currency|Language|Connect Apple Pay|Current month|Expenses|No expenses|Sort|Newest|Highest|Oldest|Lowest|Merchant|Source|All|Shortcuts|Manual|Category|Reset filters|New expense|Done|Amount|Merchant name|Details|Date and time|Delete expense|Delete|Save|Auto|Coffee|Groceries|Transport|Dining|Fuel|Shopping|Entertainment|Other|Rate unavailable|Operation failed|Retry|In Shortcuts select Automation → Transaction → card → Run Immediately. Add the Sarf action once and map Amount and Merchant. Check the currency after your first payment.".components(separatedBy:"|"),
    "zh": "我的开支|设置|货币|语言|连接 Apple Pay|本月|支出|暂无支出|排序|最新|金额最高|最早|金额最低|商家|来源|全部|快捷指令|手动|类别|重置筛选|新建支出|完成|金额|商家名称|详情|日期与时间|删除支出|删除|保存|自动|咖啡|食品杂货|交通|餐饮|燃油|购物|娱乐|其他|暂无汇率|操作失败|重试|快捷指令 → 自动化 → 交易 → 银行卡 → 立即运行。添加一次 Sarf 操作，关联金额和商家。首次付款后核对币种。".components(separatedBy:"|"),
    "hi": "मेरे खर्च|सेटिंग्स|मुद्रा|भाषा|Apple Pay जोड़ें|यह महीना|खर्च|कोई खर्च नहीं|क्रम|नए|सबसे अधिक|पुराने|सबसे कम|व्यापारी|स्रोत|सभी|शॉर्टकट|मैनुअल|श्रेणी|फ़िल्टर हटाएं|नया खर्च|हो गया|राशि|व्यापारी का नाम|विवरण|तारीख और समय|खर्च हटाएं|हटाएं|सहेजें|स्वचालित|कॉफ़ी|किराना|यात्रा|भोजन|ईंधन|खरीदारी|मनोरंजन|अन्य|दर उपलब्ध नहीं|असफल|फिर कोशिश करें|शॉर्टकट → ऑटोमेशन → लेनदेन → कार्ड → तुरंत चलाएं। Sarf क्रिया एक बार जोड़ें और राशि व व्यापारी जोड़ें। पहले भुगतान पर मुद्रा जांचें।".components(separatedBy:"|"),
    "es": "Mis gastos|Ajustes|Moneda|Idioma|Conectar Apple Pay|Mes actual|Gastos|Sin gastos|Orden|Más recientes|Mayor importe|Más antiguos|Menor importe|Comercio|Origen|Todos|Atajos|Manual|Categoría|Quitar filtros|Nuevo gasto|Listo|Importe|Nombre del comercio|Detalles|Fecha y hora|Eliminar gasto|Eliminar|Guardar|Automático|Café|Supermercado|Transporte|Restaurantes|Combustible|Compras|Ocio|Otros|Cambio no disponible|Error|Reintentar|Atajos → Automatización → Transacción → tarjeta → Ejecutar de inmediato. Añade la acción de Sarf una vez y vincula importe y comercio. Comprueba la moneda tras el primer pago.".components(separatedBy:"|"),
    "fr": "Mes dépenses|Réglages|Devise|Langue|Lier Apple Pay|Mois actuel|Dépenses|Aucune dépense|Trier|Récentes|Montant décroissant|Anciennes|Montant croissant|Commerçant|Source|Tout|Raccourcis|Manuel|Catégorie|Réinitialiser|Nouvelle dépense|OK|Montant|Nom du commerçant|Détails|Date et heure|Supprimer la dépense|Supprimer|Enregistrer|Auto|Café|Courses|Transport|Restaurants|Carburant|Achats|Loisirs|Autre|Taux indisponible|Échec|Réessayer|Raccourcis → Automatisation → Transaction → carte → Exécuter immédiatement. Ajoutez une seule action Sarf et associez montant et commerçant. Vérifiez la devise au premier paiement.".components(separatedBy:"|"),
    "bn": "আমার খরচ|সেটিংস|মুদ্রা|ভাষা|Apple Pay যুক্ত করুন|চলতি মাস|খরচ|খরচ নেই|সাজান|নতুন|সর্বোচ্চ|পুরোনো|সর্বনিম্ন|বিক্রেতা|উৎস|সব|শর্টকাট|ম্যানুয়াল|বিভাগ|ফিল্টার মুছুন|নতুন খরচ|সম্পন্ন|পরিমাণ|বিক্রেতার নাম|বিবরণ|তারিখ ও সময়|খরচ মুছুন|মুছুন|সংরক্ষণ|স্বয়ংক্রিয়|কফি|মুদি|যাতায়াত|খাবার|জ্বালানি|কেনাকাটা|বিনোদন|অন্যান্য|হার পাওয়া যায়নি|ব্যর্থ|আবার চেষ্টা করুন|শর্টকাট → অটোমেশন → লেনদেন → কার্ড → এখনই চালান। একবার Sarf যোগ করে পরিমাণ ও বিক্রেতা যুক্ত করুন। প্রথম পেমেন্টে মুদ্রা যাচাই করুন।".components(separatedBy:"|"),
    "pt": "Minhas despesas|Ajustes|Moeda|Idioma|Ligar Apple Pay|Mês atual|Despesas|Sem despesas|Ordenar|Recentes|Maior valor|Antigas|Menor valor|Loja|Origem|Tudo|Atalhos|Manual|Categoria|Limpar filtros|Nova despesa|OK|Valor|Nome da loja|Detalhes|Data e hora|Excluir despesa|Excluir|Salvar|Auto|Café|Mercado|Transporte|Restaurantes|Combustível|Compras|Lazer|Outros|Taxa indisponível|Erro|Tentar novamente|Atalhos → Automação → Transação → cartão → Executar imediatamente. Adicione a ação Sarf uma vez e associe valor e loja. Confira a moeda no primeiro pagamento.".components(separatedBy:"|"),
    "ru": "Мои расходы|Настройки|Валюта|Язык|Подключить Apple Pay|Текущий месяц|Расходы|Нет расходов|Порядок|Новые|По убыванию суммы|Старые|По возрастанию суммы|Продавец|Источник|Все|Команды|Вручную|Категория|Сбросить фильтры|Новый расход|Готово|Сумма|Имя продавца|Детали|Дата и время|Удалить расход|Удалить|Сохранить|Авто|Кофе|Продукты|Транспорт|Рестораны|Топливо|Покупки|Развлечения|Другое|Нет курса|Ошибка|Повторить|Команды → Автоматизация → Транзакция → карта → Немедленный запуск. Добавьте действие Sarf один раз, укажите сумму и продавца. Проверьте валюту после первой оплаты.".components(separatedBy:"|"),
    "ur": "میرے اخراجات|ترتیبات|کرنسی|زبان|Apple Pay جوڑیں|موجودہ مہینہ|اخراجات|کوئی خرچ نہیں|ترتیب|تازہ ترین|سب سے زیادہ|پرانے|سب سے کم|تاجر|ذریعہ|سب|شارٹ کٹس|دستی|زمرہ|فلٹر ہٹائیں|نیا خرچ|مکمل|رقم|تاجر کا نام|تفصیلات|تاریخ اور وقت|خرچ حذف کریں|حذف|محفوظ کریں|خودکار|کافی|راشن|سفر|کھانا|ایندھن|خریداری|تفریح|دیگر|شرح دستیاب نہیں|ناکامی|دوبارہ کوشش کریں|شارٹ کٹس میں آٹومیشن، لین دین، کارڈ اور فوری اجرا منتخب کریں۔ Sarf ایک بار شامل کریں اور رقم اور تاجر جوڑیں۔ پہلی ادائیگی پر کرنسی دیکھیں۔".components(separatedBy:"|"),
    "id": "Pengeluaran saya|Pengaturan|Mata uang|Bahasa|Hubungkan Apple Pay|Bulan ini|Pengeluaran|Tidak ada pengeluaran|Urutkan|Terbaru|Terbesar|Terlama|Terkecil|Pedagang|Sumber|Semua|Pintasan|Manual|Kategori|Hapus filter|Pengeluaran baru|Selesai|Jumlah|Nama pedagang|Detail|Tanggal dan waktu|Hapus pengeluaran|Hapus|Simpan|Otomatis|Kopi|Kebutuhan|Transportasi|Makanan|BBM|Belanja|Hiburan|Lainnya|Kurs tidak tersedia|Gagal|Coba lagi|Pintasan → Automasi → Transaksi → kartu → Jalankan segera. Tambahkan tindakan Sarf sekali dan tautkan jumlah serta pedagang. Periksa mata uang setelah pembayaran pertama.".components(separatedBy:"|"),
    "de": "Meine Ausgaben|Einstellungen|Währung|Sprache|Apple Pay verbinden|Aktueller Monat|Ausgaben|Keine Ausgaben|Sortieren|Neueste|Höchste|Älteste|Niedrigste|Händler|Quelle|Alle|Kurzbefehle|Manuell|Kategorie|Filter löschen|Neue Ausgabe|Fertig|Betrag|Händlername|Details|Datum und Uhrzeit|Ausgabe löschen|Löschen|Sichern|Automatisch|Kaffee|Lebensmittel|Verkehr|Essen|Kraftstoff|Einkäufe|Freizeit|Sonstiges|Kurs fehlt|Fehler|Erneut versuchen|Kurzbefehle → Automation → Transaktion → Karte → Sofort ausführen. Sarf einmal hinzufügen und Betrag und Händler verknüpfen. Nach der ersten Zahlung die Währung prüfen.".components(separatedBy:"|"),
    "ja": "私の支出|設定|通貨|言語|Apple Payを連携|今月|支出|支出なし|並べ替え|新しい順|高い順|古い順|安い順|加盟店|入力元|すべて|ショートカット|手動|カテゴリ|絞り込み解除|支出を追加|完了|金額|加盟店名|詳細|日時|支出を削除|削除|保存|自動|コーヒー|食料品|交通|外食|燃料|買い物|娯楽|その他|レートなし|エラー|再試行|ショートカット → オートメーション → 取引 → カード → すぐに実行。Sarfを一度だけ追加し、金額と加盟店を指定。初回の支払い後に通貨を確認してください。".components(separatedBy:"|"),
    "tr": "Harcamalarım|Ayarlar|Para birimi|Dil|Apple Pay bağla|Bu ay|Harcamalar|Harcama yok|Sırala|En yeni|En yüksek|En eski|En düşük|Satıcı|Kaynak|Tümü|Kestirmeler|Manuel|Kategori|Filtreleri temizle|Yeni harcama|Bitti|Tutar|Satıcı adı|Ayrıntılar|Tarih ve saat|Harcamayı sil|Sil|Kaydet|Otomatik|Kahve|Market|Ulaşım|Yemek|Yakıt|Alışveriş|Eğlence|Diğer|Kur yok|Hata|Tekrar dene|Kestirmeler → Otomasyon → İşlem → kart → Hemen çalıştır. Sarf eylemini bir kez ekleyip tutar ve satıcıyı bağlayın. İlk ödemede para birimini kontrol edin.".components(separatedBy:"|"),
    "ko": "내 지출|설정|통화|언어|Apple Pay 연결|이번 달|지출|지출 없음|정렬|최신순|높은 금액순|오래된 순|낮은 금액순|가맹점|출처|전체|단축어|수동|카테고리|필터 초기화|새 지출|완료|금액|가맹점 이름|세부 정보|날짜 및 시간|지출 삭제|삭제|저장|자동|커피|식료품|교통|외식|연료|쇼핑|여가|기타|환율 없음|오류|재시도|단축어 → 자동화 → 거래 → 카드 → 즉시 실행. Sarf 동작을 한 번 추가하고 금액과 가맹점을 연결하세요. 첫 결제 후 통화를 확인하세요.".components(separatedBy:"|"),
    "it": "Le mie spese|Impostazioni|Valuta|Lingua|Collega Apple Pay|Mese corrente|Spese|Nessuna spesa|Ordina|Recenti|Importo maggiore|Meno recenti|Importo minore|Esercente|Origine|Tutte|Comandi rapidi|Manuale|Categoria|Azzera filtri|Nuova spesa|Fine|Importo|Nome esercente|Dettagli|Data e ora|Elimina spesa|Elimina|Salva|Auto|Caffè|Alimentari|Trasporti|Ristoranti|Carburante|Acquisti|Svago|Altro|Cambio assente|Errore|Riprova|Comandi rapidi → Automazione → Transazione → carta → Esegui subito. Aggiungi una sola azione Sarf e collega importo ed esercente. Verifica la valuta al primo pagamento.".components(separatedBy:"|"),
    "vi": "Chi tiêu của tôi|Cài đặt|Tiền tệ|Ngôn ngữ|Kết nối Apple Pay|Tháng này|Chi tiêu|Không có chi tiêu|Sắp xếp|Mới nhất|Cao nhất|Cũ nhất|Thấp nhất|Cửa hàng|Nguồn|Tất cả|Phím tắt|Thủ công|Danh mục|Xóa bộ lọc|Chi tiêu mới|Xong|Số tiền|Tên cửa hàng|Chi tiết|Ngày giờ|Xóa chi tiêu|Xóa|Lưu|Tự động|Cà phê|Tạp hóa|Di chuyển|Ăn uống|Nhiên liệu|Mua sắm|Giải trí|Khác|Thiếu tỷ giá|Lỗi|Thử lại|Phím tắt → Tự động hóa → Giao dịch → thẻ → Chạy ngay. Thêm tác vụ Sarf một lần và liên kết số tiền và cửa hàng. Kiểm tra tiền tệ sau lần thanh toán đầu.".components(separatedBy:"|"),
    "fa": "هزینه‌های من|تنظیمات|واحد پول|زبان|اتصال Apple Pay|ماه جاری|هزینه‌ها|بدون هزینه|ترتیب|جدیدترین|بیشترین|قدیمی‌ترین|کمترین|فروشنده|منبع|همه|میانبرها|دستی|دسته|حذف فیلترها|هزینه جدید|تمام|مبلغ|نام فروشنده|جزئیات|تاریخ و زمان|حذف هزینه|حذف|ذخیره|خودکار|قهوه|خواربار|حمل‌ونقل|رستوران|سوخت|خرید|تفریح|سایر|نرخ موجود نیست|خطا|تلاش مجدد|در میانبرها اتوماسیون، تراکنش، کارت و اجرای فوری را انتخاب کنید. اقدام Sarf را یک بار اضافه کنید و مبلغ و فروشنده را پیوند دهید. پس از اولین پرداخت ارز را بررسی کنید.".components(separatedBy:"|"),
    "ta": "என் செலவுகள்|அமைப்புகள்|நாணயம்|மொழி|Apple Pay இணைப்பு|இந்த மாதம்|செலவுகள்|செலவுகள் இல்லை|வரிசை|புதியவை|அதிகம்|பழையவை|குறைவு|வணிகர்|மூலம்|அனைத்தும்|குறுக்குவழிகள்|கைமுறை|வகை|வடிகட்டிகளை நீக்கு|புதிய செலவு|முடிந்தது|தொகை|வணிகர் பெயர்|விவரம்|தேதி மற்றும் நேரம்|செலவை நீக்கு|நீக்கு|சேமி|தானியங்கி|காபி|மளிகை|போக்குவரத்து|உணவு|எரிபொருள்|கடை|பொழுதுபோக்கு|மற்றவை|விகிதம் இல்லை|பிழை|மீண்டும் முயல்க|குறுக்குவழிகள் → தானியக்கம் → பரிவர்த்தனை → அட்டை → உடனே இயக்கு. Sarf செயலை ஒருமுறை சேர்த்து தொகையையும் வணிகரையும் இணைக்கவும். முதல் கட்டணத்தில் நாணயத்தைச் சரிபார்க்கவும்.".components(separatedBy:"|"),
    "sw": "Matumizi yangu|Mipangilio|Sarafu|Lugha|Unganisha Apple Pay|Mwezi huu|Matumizi|Hakuna matumizi|Panga|Mapya|Kubwa zaidi|Ya zamani|Ndogo zaidi|Muuzaji|Chanzo|Zote|Njia za mkato|Kwa mkono|Aina|Futa vichujio|Matumizi mapya|Tayari|Kiasi|Jina la muuzaji|Maelezo|Tarehe na saa|Futa matumizi|Futa|Hifadhi|Otomatiki|Kahawa|Vyakula|Usafiri|Migahawa|Mafuta|Ununuzi|Burudani|Nyingine|Hakuna kiwango|Hitilafu|Jaribu tena|Shortcuts → Automation → Transaction → kadi → Run Immediately. Ongeza kitendo cha Sarf mara moja na uunganishe kiasi na muuzaji. Hakiki sarafu baada ya malipo ya kwanza.".components(separatedBy:"|"),
]

struct ExpenseDetails: View {
    @Binding var colors: [String:Int]
    @State private var choosingColor = false
    let entry: Expense
    let edit: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing:16) {
                Button { choosingColor = true } label: {
                    VStack(spacing:7) {
                        Badge(entry:entry,size:58)
                        Label(colorTitle,systemImage:"paintpalette").font(.subheadline.weight(.medium))
                    }.padding(.top,8)
                }.sheet(isPresented:$choosingColor) { MerchantPicker(entry:entry,colors:$colors) }
                Text(entry.merchant).font(.title2.bold())
                Text(entry.price).font(.system(size:36,weight:.semibold,design:.rounded))
                VStack(spacing:12) {
                    LabeledContent(tr(25),value:entry.date + " · " + entry.time)
                    Divider()
                    LabeledContent(tr(18),value:tr(29 + Badge(entry:entry,size:30).index))
                    Divider()
                    LabeledContent(tr(14),value:entry.captureLabel)
                }.padding(18).sarfGlass(20).modifier(GlassReflection(radius:20,strength:0.12))
            }.padding(.horizontal,20).padding(.vertical,14)
            }
            .safeAreaInset(edge:.bottom,spacing:0) {
                Button(action:edit) {
                    Text(languageCode == "ar" ? "تعديل" : "Edit")
                        .font(.headline).foregroundStyle(parchment)
                        .padding(.vertical,14).frame(maxWidth:.infinity,minHeight:52)
                        .background(ink,in:Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal,24).padding(.top,10).padding(.bottom,16)
                .background(.ultraThinMaterial)
            }
            .navigationTitle(tr(24)).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr(21)) { dismiss() } }
        }.tint(ink).environment(\.layoutDirection,direction(languageCode))
            .presentationDetents([.height(540),.large]).presentationDragIndicator(.visible)
    }
}

private let paperLabels = [
    "ar": "التقويم|حلقات جانبية|حلقات علوية|اليوم|عرض المصروفات كشبكة",
    "en": "Calendar|Side rings|Top rings|Today|Grid view",
    "zh": "日历|侧装订|顶装订|今天|网格视图",
    "hi": "कैलेंडर|किनारे पर छल्ले|ऊपर छल्ले|आज|ग्रिड दृश्य",
    "es": "Calendario|Anillas laterales|Anillas arriba|Hoy|Vista en cuadrícula",
    "fr": "Calendrier|Anneaux à gauche|Anneaux en haut|Aujourd’hui|Vue en grille",
    "bn": "ক্যালেন্ডার|পাশে রিং|উপরে রিং|আজ|গ্রিড ভিউ",
    "pt": "Calendário|Argolas laterais|Argolas no topo|Hoje|Vista em grade",
    "ru": "Календарь|Кольца сбоку|Кольца сверху|Сегодня|Сетка",
    "ur": "کیلنڈر|سائیڈ کے حلقے|اوپر کے حلقے|آج|گرڈ منظر",
    "id": "Kalender|Cincin samping|Cincin atas|Hari ini|Tampilan kisi",
    "de": "Kalender|Seitliche Ringe|Ringe oben|Heute|Rasteransicht",
    "ja": "カレンダー|横とじ|上とじ|今日|グリッド表示",
    "tr": "Takvim|Yandan ciltli|Üstten ciltli|Bugün|Izgara görünümü",
    "ko": "달력|옆면 제본|상단 제본|오늘|격자 보기",
    "it": "Calendario|Anelli laterali|Anelli in alto|Oggi|Vista a griglia",
    "vi": "Lịch|Gáy bên|Gáy trên|Hôm nay|Dạng lưới",
    "ta": "நாட்காட்டி|பக்க வளையங்கள்|மேல் வளையங்கள்|இன்று|கட்டக் காட்சி",
    "sw": "Kalenda|Pete pembeni|Pete juu|Leo|Mwonekano wa gridi",
]
func paperText(_ index: Int) -> String {
    (paperLabels[languageCode] ?? paperLabels["en"]!).components(separatedBy:"|")[index]
}

private let periods = [
    "ar": "الشهر|الأسبوع|اليوم|الشهر الحالي|الأسبوع الحالي|آخر 30 يومًا|آخر 7 أيام",
    "en": "Month|Week|Today|This month|This week|Last 30 days|Last 7 days",
    "zh": "月|周|今天|本月|本周|最近30天|最近7天",
    "hi": "महीना|सप्ताह|आज|इस महीने|इस सप्ताह|पिछले 30 दिन|पिछले 7 दिन",
    "es": "Mes|Semana|Hoy|Este mes|Esta semana|Últimos 30 días|Últimos 7 días",
    "fr": "Mois|Semaine|Aujourd’hui|Ce mois|Cette semaine|30 derniers jours|7 derniers jours",
    "bn": "মাস|সপ্তাহ|আজ|এই মাস|এই সপ্তাহ|শেষ ৩০ দিন|শেষ ৭ দিন",
    "pt": "Mês|Semana|Hoje|Este mês|Esta semana|Últimos 30 dias|Últimos 7 dias",
    "ru": "Месяц|Неделя|Сегодня|Этот месяц|Эта неделя|За 30 дней|За 7 дней",
    "ur": "مہینہ|ہفتہ|آج|یہ مہینہ|یہ ہفتہ|گزشتہ 30 دن|گزشتہ 7 دن",
    "id": "Bulan|Minggu|Hari ini|Bulan ini|Minggu ini|30 hari terakhir|7 hari terakhir",
    "de": "Monat|Woche|Heute|Dieser Monat|Diese Woche|Letzte 30 Tage|Letzte 7 Tage",
    "ja": "月|週|今日|今月|今週|過去30日間|過去7日間",
    "tr": "Ay|Hafta|Bugün|Bu ay|Bu hafta|Son 30 gün|Son 7 gün",
    "ko": "월|주|오늘|이번 달|이번 주|최근 30일|최근 7일",
    "it": "Mese|Settimana|Oggi|Questo mese|Questa settimana|Ultimi 30 giorni|Ultimi 7 giorni",
    "vi": "Tháng|Tuần|Hôm nay|Tháng này|Tuần này|30 ngày qua|7 ngày qua",
    "ta": "மாதம்|வாரம்|இன்று|இந்த மாதம்|இந்த வாரம்|கடந்த 30 நாட்கள்|கடந்த 7 நாட்கள்",
    "sw": "Mwezi|Wiki|Leo|Mwezi huu|Wiki hii|Siku 30 zilizopita|Siku 7 zilizopita",
]
func periodText(_ i:Int) -> String { (periods[languageCode] ?? periods["en"]!).components(separatedBy:"|")[i] }

private var colorTitle: String {
    languageCode == "ar" ? "لون التاجر" : "Merchant color"
}

// Spread the first 24 merchants around the wheel, then vary lightness and chroma.
func merchantTint(_ slot: Int) -> Color {
    let band = (slot / 24) % 6
    let hue = Double((slot % 24) * 11 % 24) / 24
    let shift = Double((slot / 144) % 12) / 288
    let chroma = [0.31,0.19,0.43,0.26,0.38,0.22][band]
    let light = [0.98,0.96,0.97,0.88,0.90,1.0][band]
    if slot >= 1728 {
        let i = slot - 1728
        // Reserve a separate light RGB cube for exceptionally large ledgers.
        return Color(red:Double(202+i%40)/255,green:Double(202+(i/40)%40)/255,blue:Double(202+(i/1600)%40)/255)
    }
    return Color(hue:hue+shift,saturation:chroma,brightness:light)
}
private struct MerchantPicker: View {
    let entry: Expense
    @Binding var colors: [String:Int]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let occupied = Set(colors.filter { $0.key != entry.colorKey }.values)
        let limit = min(65728,max(144,colors.count+144,(colors[entry.colorKey] ?? 0)+1))
        NavigationStack {
            ScrollView {
                VStack(spacing:8) {
                    Text(entry.merchant).font(.title2.bold())
                    Text(languageCode == "ar" ? "يتغير اللون في كل الشهور. القفل يعني ان اللون محجوز لتاجر ثاني." : "Applies to all months. Locked colors belong to other merchants.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding().sarfGlass().padding(.horizontal,18).padding(.vertical,10)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:44),spacing:10)],spacing:10) {
                    ForEach(0..<limit,id:\.self) { i in
                        let locked = occupied.contains(i)
                        let chosen = colors[entry.colorKey] == i
                        Button {
                            var updated = colors
                            if Expense.assign(i,to:entry.colorKey,in:&updated) {
                                colors = updated
                                dismiss()
                            }
                        } label: {
                            RoundedRectangle(cornerRadius:15).fill(merchantTint(i)).frame(height:46)
                                .overlay {
                                    if locked { Image(systemName:"lock.fill").font(.caption) }
                                    if chosen { Image(systemName:"checkmark").bold() }
                                }
                        }.buttonStyle(.plain).disabled(locked).accessibilityLabel(colorTitle+" "+String(i+1))
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }.padding(12).sarfGlass().padding(.horizontal,18)
            }.navigationTitle(colorTitle).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr(21)) { dismiss() } }
        }.foregroundStyle(ink).tint(ink)
    }
}
