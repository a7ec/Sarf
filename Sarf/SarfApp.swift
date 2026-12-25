import SwiftUI

@main
struct SarfApp: App {
    @AppStorage("language") var language = "ar"
    var body: some Scene {
        WindowGroup {
            CalendarScreen().environment(\.locale,Locale(identifier:language))
                .environment(\.layoutDirection, .leftToRight)
                .environment(\.calendar, Calendar(identifier: .gregorian))
                .preferredColorScheme(.light)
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
    @Environment(\.merchantColors) private var palette
    let entry: Expense
    let size: CGFloat
    var index: Int {
        if let n = categories.firstIndex(of: entry.category), n > 0 { return n }
        let names = ["coffee|starbucks|cafe|قهوة|ستاربكس","lulu|carrefour|كارفور|لولو|supermarket","uber|careem|كريم|تاكسي|اوبر","food|talabat|مطعم|طلبات|burger|mcdonald","enoc|adnoc|اينوك|ادنوك","amazon|noon|mall|نون|مول","netflix|cinema|سينما|spotify"]
        return (names.firstIndex { entry.merchant.range(of: $0, options: [.regularExpression,.caseInsensitive]) != nil } ?? 7) + 1
    }
    var body: some View {
        let i = index
        let color = Color(hue:palette[entry.colorKey] ?? 0.6,saturation:0.76,brightness:0.76)
        Image(systemName: ["bag","cup.and.saucer.fill","cart.fill","car.fill","fork.knife","fuelpump.fill","bag.fill","play.fill","creditcard.fill"][i])
            .font(.system(size:size * 0.51,weight:.semibold)).foregroundStyle(.white)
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
    @FocusState private var typing: Bool
    @State private var details = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let tint = Color(white:0.956)
    private var top: some View {
        HStack {
            Button { picking = true } label: {
                HStack {
                    Text(entry.currency == "AED" ? "AED (د.إ)" : entry.currency)
                    Image(systemName:"chevron.down").font(.caption).foregroundStyle(.secondary)
                }.font(.subheadline.weight(.medium)).padding(.horizontal,18)
                    .frame(height:44).background(tint,in:Capsule())
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName:"xmark").font(.headline).frame(width:44,height:44).background(tint,in:Circle())
            }.accessibilityLabel(tr(21))
        }.environment(\.layoutDirection,.leftToRight)
    }
    private var keypad: some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:3),spacing:5) {
            ForEach(["1","2","3","4","5","6","7","8","9",".","0","delete"],id:\.self) { key in
                Button {
                    typing = false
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
        DisclosureGroup(tr(24),isExpanded:$details) {
            Picker(tr(18),selection:$entry.category) {
                ForEach(categories.indices,id:\.self) { Text(tr(29+$0)).tag(categories[$0]) }
            }.pickerStyle(.menu)
            DatePicker(tr(25),selection:$date)
            if entry.automatic { Text(tr(16)).foregroundStyle(.secondary) }
            if !entry.id.isEmpty {
                Button(tr(26),role:.destructive) { deleting = true }
                    .foregroundStyle(.red).padding(.vertical,10)
                    .confirmationDialog(tr(26),isPresented:$deleting) {
                        Button(tr(27),role:.destructive) { submit(true) }
                    }
            }
        }.font(.subheadline).padding(.vertical,6)
    }
    private var merchantField: some View {
        HStack {
                    Image(systemName:"storefront").foregroundStyle(.secondary)
                    TextField(tr(23),text:$entry.merchant)
                        .focused($typing).submitLabel(.done).onSubmit { typing = false }
                    if typing {
                        Button(tr(21)) { typing = false }.font(.headline)
                    }
                }.padding(.horizontal,16).frame(height:50)
                    .background(tint,in:RoundedRectangle(cornerRadius:18))
    }
    var body: some View {
        ScrollView {
            VStack(spacing:14) {
                merchantField
                VStack(spacing:4) {
                    Text(tr(22)).foregroundStyle(.secondary)
                    HStack(spacing:6) {
                        Text(symbol(entry.currency))
                        Text(amount.isEmpty ? "0" : amount).monospacedDigit()
                    }.environment(\.layoutDirection,.leftToRight)
                        .font(.system(size:44,weight:.semibold,design:.rounded))
                        .lineLimit(1).minimumScaleFactor(0.35)
                        .accessibilityElement(children:.combine)
                }.onTapGesture { typing = false }
                keypad.fixedSize(horizontal:false,vertical:true)
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red) }
                Button { submit(false) } label: {
                    Text(entry.id.isEmpty ? tr(21) : tr(28)).font(.headline)
                        .foregroundStyle(.white).frame(maxWidth:.infinity).frame(height:54)
                        .background(.black,in:RoundedRectangle(cornerRadius:19))
                }.disabled(amount.isEmpty).opacity(amount.isEmpty ? 0.4 : 1)
                more
            }.padding(.horizontal,20).padding(.vertical,16)
        }.scrollDismissesKeyboard(.immediately)
            .presentationContentInteraction(.scrolls)
            .background(.white).tint(.black).buttonStyle(.plain)
            .disabled(saving).interactiveDismissDisabled(saving)
            .environment(\.layoutDirection,direction(languageCode))
            .sheet(isPresented:$picking) { CurrencyList(code:$entry.currency) }
            .safeAreaInset(edge:.top,spacing:0) {
                top.padding(.horizontal,20).padding(.top,18).padding(.bottom,5).background(.white).buttonStyle(.plain).disabled(saving)
            }
            .presentationDetents([.height(660),.large])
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
            } catch { self.error = languageCode == "ar" ? error.localizedDescription : tr(39) + " · " + tr(22) + " (" + entry.currency + ")" }
        }
    }
}

struct Guide: View {
    @Environment(\.openURL) var open
    @Environment(\.dismiss) var dismiss
    var body: some View {
        List {
            Text(tr(41))
            Text("Sarf · سجل صرفية بعملة المعاملة").font(.footnote)
            Button(tr(16)) { if let url = URL(string:"shortcuts://") { open(url) } }
        }.navigationTitle(tr(4))
    }
}

private struct MerchantColors: EnvironmentKey {
    static let defaultValue: [String:Double] = [:]
}
extension EnvironmentValues {
    var merchantColors: [String:Double] {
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
    return Array(names.dropFirst()) + [names[0]]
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
                }
            }.searchable(text:$search).navigationTitle(tr(2))
                .toolbar { Button(tr(21)) { dismiss() } }
        }.tint(.black)
    }
}

struct Preferences: View {
    @Binding var currency: String
    @AppStorage("sideBinding") var side = true
    @AppStorage("grid") var grid = false
    @AppStorage("language") var language = "ar"
    @Environment(\.dismiss) var dismiss
    @State private var choosing = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { choosing = true } label: { LabeledContent(tr(2),value:currency) }
                    Picker(tr(3),selection:$language) {
                        ForEach(languageIDs,id:\.self) { id in
                            Text(Locale(identifier:id).localizedString(forLanguageCode:id) ?? id).tag(id)
                        }
                    }
                    NavigationLink(tr(4)) { Guide() }
                }
                Section {
                    Picker(paperText(0),selection:$side) {
                        Text(paperText(1)).tag(true)
                        Text(paperText(2)).tag(false)
                    }
                    Toggle(paperText(4),isOn:$grid)
                }
                Section {
                    Link("Rates By ExchangeRate-API",destination:URL(string:"https://www.exchangerate-api.com")!)
                }.font(.footnote).foregroundStyle(.secondary)
            }.navigationTitle(tr(1)).toolbar { Button(tr(21)) { dismiss() } }
                .sheet(isPresented:$choosing) { CurrencyList(code:$currency) }
        }.tint(.black).environment(\.locale,Locale(identifier:language)).environment(\.layoutDirection,direction(language))
            .onAppear { if language == "fa" { language = "ar" } }
    }
}


let languageIDs = "ar en zh hi es fr bn pt ru ur id de ja tr ko it vi ta sw".components(separatedBy:" ")
var languageCode: String { UserDefaults.standard.string(forKey:"language") ?? "ar" }
var appLocale: Locale { Locale(identifier:languageCode) }
func direction(_ id: String) -> LayoutDirection { ["ar","ur","fa"].contains(id) ? .rightToLeft : .leftToRight }
func tr(_ index: Int) -> String { (translations[languageCode] ?? translations["en"]!)[index] }
private let translations: [String:[String]] = [
    "ar": "صرفياتي|الإعدادات|عملة العرض|اللغة|إعداد Apple Pay|اليوم|المصروفات|ما عندك مصروفات في هاليوم|الترتيب|الأحدث|الأعلى مبلغًا|الأقدم|الأقل مبلغًا|التاجر|المصدر|الكل|اختصارات|يدوي|التصنيف|مسح الفلاتر|إضافة مصروف|تم|المبلغ|اسم التاجر|التفاصيل|التاريخ والوقت|حذف الصرفية|حذف|حفظ|تلقائي|قهوة|بقالة|مواصلات|مطاعم|وقود|تسوق|ترفيه|اخرى|سعر الصرف غير متوفر|تعذر اكمال العملية|حاول مرة ثانية|في الاختصارات اختر تشغيل تلقائي ← معاملة ← البطاقة ← تشغيل فورا. اضف اجراء صرفياتي مرة وحدة واربط المبلغ والتاجر بالمعاملة. راجع العملة عقب اول دفعة.".components(separatedBy:"|"),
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
    let entry: Expense
    let edit: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing:20) {
                Badge(entry:entry,size:64).padding(.top,20)
                Text(entry.merchant).font(.title2.bold())
                Text(entry.price).font(.system(size:36,weight:.semibold,design:.rounded))
                VStack(spacing:12) {
                    LabeledContent(tr(25),value:entry.date + " · " + entry.time)
                    Divider()
                    LabeledContent(tr(18),value:tr(29 + Badge(entry:entry,size:30).index))
                    Divider()
                    LabeledContent(tr(14),value:entry.automatic ? tr(16) : tr(17))
                }.padding(18).background(Color(white:0.96),in:RoundedRectangle(cornerRadius:20))
                Button(action:edit) {
                    Text(languageCode == "ar" ? "تعديل" : "Edit")
                        .font(.headline).foregroundStyle(.white).frame(maxWidth:.infinity)
                        .padding().background(.black,in:RoundedRectangle(cornerRadius:16))
                }
                Spacer()
            }.padding(24).navigationTitle(tr(24)).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr(21)) { dismiss() } }
        }.tint(.black).environment(\.layoutDirection,direction(languageCode))
            .presentationDetents([.medium,.large])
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
