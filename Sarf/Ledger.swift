import CryptoKit
import Foundation

enum MerchantClassifier {
    private static func normalized(_ raw:String) -> String {
        let folded = raw.folding(options:[.diacriticInsensitive,.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .replacingOccurrences(of:"[أإآ]",with:"ا",options:.regularExpression)
            .replacingOccurrences(of:"ـ",with:"")
        return " " + folded.split { !$0.isLetter && !$0.isNumber }.joined(separator:" ") + " "
    }

    // Specific brands and services take precedence over their parent companies.
    private static let rules:[(Int,[String])] = [
        (4,"uber eats|ubereats|noon food|careem food|نون فود|كريم فود|طلبات|talabat|deliveroo|zomato|keeta|doordash"),
        (2,"noon minutes|amazon fresh|careem quik|كارفور|لولو هايبر|lulu hypermarket|luluhypermarket|carrefour|spinneys|waitrose|union coop|جمعية الاتحاد|nesto|viva supermarket|aldi|lidl|rewe|edeka|tesco|بقالة|سوبر ماركت|supermarket|groceries|grocery|hypermarket"),
        (1,"starbucks|tim hortons|costa coffee|dunkin|coffee|cafe|cafeteria|espresso|ستاربكس|تيم هورتنز|قهوة|مقهى|كوفي"),
        (5,"adnoc|enoc|eppco|emarat petrol|shell station|petrol|gas station|tankstelle|ادنوك|اينوك|وقود|محطة بترول"),
        (4,"restaurant|restaurants|food|burger|pizza|kfc|mcdonald|mcdonalds|subway restaurant|nandos|shawarma|bakery|مطعم|مطاعم|ماكدونالدز|كنتاكي|برجر|بيتزا|مخبز"),
        (3,"db vertrieb|deutsche bahn|flixbus|uber|careem|rta|salik|dubai taxi|taxi|parking|park in|parkin|railway|bahn|emirates airlines|كريم|تاكسي|اوبر|سالك|مواقف"),
        (7,"netflix|spotify|cinema|cinemas|disney plus|playstation|steam games|xbox|youtube premium|سينما|نتفلكس|سبوتيفاي"),
        (6,"amazon|amzn|noon|mall|zara|ikea|namshi|shein|temu|aliexpress|primark|mediamarkt|امازون|نون|مول|ايكيا|شي ان|نمشي|لولو للتسوق")
    ].map { pair in (pair.0,pair.1.components(separatedBy:"|").map(normalized)) }

    static func index(_ merchant:String) -> Int {
        let key = normalized(merchant)
        if key == " lulu " || key == " لولو " { return 2 }
        return rules.first { rule in rule.1.contains { key.contains($0) } }?.0 ?? 8
    }
}

enum LedgerError: LocalizedError {
    case amount, currency, record, missing
    var errorDescription: String? {
        switch self {
        case .amount: return "تاكد من المبلغ وعدد الخانات العشرية"
        case .currency: return "اكتب رمز العملة مثل AED او EUR"
        case .record: return "بيانات الصرفية غير صالحة"
        case .missing: return "الصرفية غير موجودة"
        }
    }
}

struct Expense: Codable, Sendable {
    var id: String
    var merchant: String
    var units: Int64
    var currency: String
    var date: String
    var time: String
    var category: String
    var automatic: Bool
    var captureSource: CaptureSource? = nil
    var receivedAt: Date? = nil

    static let unknownMerchant = "متجر غير محدد"
    var matchName: String {
        colorKey.filter { $0.isLetter || $0.isNumber }
    }

    static let scales: [String:Int64] = {
        var codes = Set(Locale.commonISOCurrencyCodes)
        // Fallback for older iOS locale databases.
        codes.formUnion("""
        AED AFN ALL AMD AOA ARS AUD AWG AZN BAM BBD BDT BHD BIF BMD BND BOB BRL BSD BTN BWP BYN BZD
        CAD CDF CHF CLP CNY COP CRC CUP CVE CZK DJF DKK DOP DZD EGP ERN ETB EUR FJD FKP GBP GEL GHS
        GIP GMD GNF GTQ GYD HKD HNL HTG HUF IDR INR IQD IRR ISK JMD JOD JPY KES KGS KHR KMF KPW KRW
        KWD KYD KZT LAK LBP LKR LRD LSL LYD MAD MDL MGA MKD MMK MNT MOP MRU MUR MVR MWK MXN MYR MZN
        NAD NGN NIO NOK NPR NZD OMR PAB PEN PGK PHP PKR PLN PYG QAR RON RSD RUB RWF SAR SBD SCR SDG
        SEK SGD SHP SLE SOS SRD SSP STN SVC SYP SZL THB TJS TMT TND TOP TRY TTD TWD TZS UAH UGX USD
        UYU UZS VES VND VUV WST XAF XCD XCG XOF XPF YER ZAR ZMW ZWG
        ANG BGN CUC HRK SLL ZWL BOV CHE CHW COU MXV USN VED
        """.split(whereSeparator:{ $0.isWhitespace }).map(String.init))
        codes.subtract(["ILS","XXX","XTS","XAU","XAG","XPD","XPT"])
        var result = Dictionary(uniqueKeysWithValues:codes.map { ($0,Int64(100)) })
        for code in "BIF CLP DJF GNF ISK JPY KMF KRW PYG RWF UGX VND VUV XAF XOF XPF".split(separator:" ") { result[String(code)] = 1 }
        for code in ["BHD","IQD","JOD","KWD","LYD","OMR","TND"] { result[code] = 1000 }
        return result
    }()
    var value: Double { Double(units) / Double(Self.scales[currency] ?? 100) }
    var colorKey: String {
        merchant.split(whereSeparator: { $0.isWhitespace }).joined(separator:" ").lowercased()
    }
    static func palette(_ rows: [Expense], saved: [String:Int] = [:]) -> [String:Int] {
        var colors = saved
        var used = Set(colors.values)
        var slot = 0
        for row in rows.reversed() {
            let key = row.colorKey
            guard colors[key] == nil else { continue }
            while used.contains(slot) { slot += 1 }
            used.insert(slot)
            colors[key] = slot
        }
        return colors
    }
    static func assign(_ slot:Int, to key:String, in colors:inout [String:Int]) -> Bool {
        guard slot >= 0, colors[key] != nil,
              !colors.contains(where: { $0.key != key && $0.value == slot }) else { return false }
        colors[key] = slot
        return true
    }
    static func captured(amount: Double, merchant: String?, code: String, now: Date = Date()) throws -> Expense {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let scale = scales[c] else { throw LedgerError.currency }
        let scaled = amount * Double(scale)
        guard scaled.isFinite, scaled >= 0.5, amount < 1_000_000_000,
              abs(scaled - scaled.rounded()) < 0.00025 else { throw LedgerError.amount }
        let name = (merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd HH:mm"
        let stamp = f.string(from: now)
        return Expense(id: UUID().uuidString, merchant: name.isEmpty ? Self.unknownMerchant : String(name.prefix(100)),
                       units: Int64(scaled.rounded()), currency: c, date: String(stamp.prefix(10)),
                       time: String(stamp.suffix(5)), category: "", automatic: true)
    }

    func validate() throws {
        guard UUID(uuidString: id) != nil,
              !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              merchant.count <= 100, let scale = Self.scales[currency],
              units > 0, units < scale * 1_000_000_000,
              ["", "cup", "cart", "car", "food", "fuel", "shop", "play", "other"].contains(category)
        else { throw LedgerError.record }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        let input = date + " " + time
        guard let dt = fmt.date(from: input), fmt.string(from: dt) == input, date >= "1900-01-01"
        else { throw LedgerError.record }
    }
}

struct LedgerRequest: Decodable, Sendable {
    let op: String
    let row: Expense?
}

// The intent belongs to the application target. All writes go through the same actor.
actor Ledger {
    static let shared = Ledger()
    private let customFile: URL?
    init(file: URL? = nil) { customFile = file }

    private func path() throws -> URL {
        if let file = customFile { return file }
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
        return dir.appendingPathComponent("expenses-v1.json")
    }

    func read() throws -> [Expense] {
        let file = try path()
        do {
            return try JSONDecoder().decode([Expense].self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    private func store(_ rows: [Expense]) throws {
        let data = try JSONEncoder().encode(rows)
        #if os(iOS)
        try data.write(to: path(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if customFile == nil { WidgetSummary.publish(rows) }
        #else
        try data.write(to: path(), options: .atomic)
        #endif
    }

    #if os(iOS)
    func refreshWidgets() {
        if let rows = try? read() { WidgetSummary.publish(rows) }
    }
    #endif

    // Pair each event at most once, even when two equal purchases arrive close together.
    func capture(_ row: Expense, source: CaptureSource = .wallet, at now: Date = Date()) throws {
        if source == .bank && !BankAlert.hasMerchant(row.merchant) { return }
        var incoming = row
        incoming.captureSource = source
        incoming.receivedAt = now
        try row.validate()
        var rows = try read()
        let opposite: CaptureSource = source == .wallet ? .bank : .wallet
        let name = row.matchName
        let candidates = rows.indices.filter { i in
            let existing = rows[i]
            guard existing.automatic, existing.captureSource == opposite,
                  let stamp = existing.receivedAt, abs(now.timeIntervalSince(stamp)) <= 120,
                  existing.currency == row.currency, existing.units == row.units else { return false }
            return true
        }
        let exact = candidates.first { i in
            !name.isEmpty && row.merchant != Expense.unknownMerchant && rows[i].matchName == name
        }
        // Without a merchant, only pair a unique, near-simultaneous event.
        let close = candidates.filter { i in
            guard let stamp = rows[i].receivedAt else { return false }
            return abs(now.timeIntervalSince(stamp)) <= 30
        }
        var matched = exact
        if matched == nil, close.count == 1, let i = close.first,
           row.merchant == Expense.unknownMerchant || rows[i].merchant == Expense.unknownMerchant {
            matched = i
        }
        if let i = matched {
            if rows[i].merchant == Expense.unknownMerchant { rows[i].merchant = row.merchant }
            rows[i].captureSource = .both
        } else {
            if incoming.category.isEmpty, !name.isEmpty, row.merchant != Expense.unknownMerchant {
                let choices = Set(rows.filter { $0.matchName == name && !$0.category.isEmpty }.map(\.category))
                if choices.count == 1 { incoming.category = choices.first ?? "" }
            }
            rows.insert(incoming, at: 0)
        }
        try store(rows)
    }

    func apply(_ request: LedgerRequest) throws -> [Expense] {
        var rows = try read()
        if request.op == "list" { return rows }
        guard var item = request.row else { throw LedgerError.record }
        if request.op == "save" && item.id.isEmpty {
            item.id = UUID().uuidString
            item.automatic = false
            try item.validate()
            rows.insert(item, at: 0)
        } else {
            guard let index = rows.firstIndex(where: { $0.id == item.id }) else { throw LedgerError.missing }
            switch request.op {
            case "delete": rows.remove(at: index)
            case "save":
                item.automatic = rows[index].automatic
                item.captureSource = rows[index].captureSource
                item.receivedAt = rows[index].receivedAt
                try item.validate()
                rows[index] = item
            default: throw LedgerError.record
            }
        }
        try store(rows)
        return rows
    }
}

struct Month: Equatable {
    static let calendar = Calendar(identifier: .gregorian)
    static var stamp: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.calendar = calendar
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }
    static let names = ["يناير","فبراير","مارس","ابريل","مايو","يونيو","يوليو","اغسطس","سبتمبر","اكتوبر","نوفمبر","ديسمبر"]
    let start: Date
    let year, number, offset, count: Int
    static var firstWeekday: Int {
        let n = UserDefaults.standard.integer(forKey:"firstWeekday")
        return (1...7).contains(n) ? n : 2
    }
    init(_ date: Date, firstWeekday:Int = Month.firstWeekday) {
        let c = Self.calendar
        let first = c.dateInterval(of:.month,for:date)!.start
        start = first
        year = c.component(.year,from:first)
        number = c.component(.month,from:first)
        offset = (c.component(.weekday,from:first)+7-firstWeekday)%7
        count = c.range(of:.day,in:.month,for:first)!.count
    }
    var name: String { Self.names[number-1] }
    var prefix: String { String(format:"%04d-%02d-",year,number) }
    // A turn always has two leaves of exactly the same size.
    static func gridHeight(_ width: CGFloat) -> CGFloat { max(204, width * 0.61) }
    func rowHeight(_ width: CGFloat) -> CGFloat { Self.gridHeight(width) / CGFloat(weeks) }
    var weeks: Int { (offset+count+6)/7 }
    func next(_ n: Int) -> Month { Month(Self.calendar.date(byAdding:.month,value:n,to:start) ?? start) }
    func key(_ day: Int) -> String { prefix+String(format:"%02d",day) }
}

enum AmountPad {
    static func press(_ key: String, on text: String, code: String) -> String {
        if key == "delete" { return String(text.dropLast()) }
        guard let scale = Expense.scales[code] else { return text }
        let digits = String(scale).count - 1
        if key == "." {
            guard digits > 0, !text.contains(".") else { return text }
            return text.isEmpty ? "0." : text + "."
        }
        guard key.count == 1, "0123456789".contains(key) else { return text }
        if let point = text.firstIndex(of: ".") {
            guard text[point...].count <= digits else { return text }
        } else if text.count >= 9 { return text }
        return text == "0" ? key : text + key
    }
}

struct Rates: Codable, Sendable {
    let time_last_update_unix: Double
    let rates: [String:Double]
    func convert(_ item: Expense, to code: String) -> Double? {
        if item.currency == code { return item.value }
        guard let a = rates[item.currency], let b = rates[code], a > 0, b > 0 else { return nil }
        let amount = item.value / a * b
        return amount.isFinite ? amount : nil
    }
    func total(_ items: [Expense], _ code: String) -> Double? {
        var sum = 0.0
        for item in items {
            guard let amount = convert(item,to:code) else { return nil }
            sum += amount
        }
        return sum
    }
}

struct PurchaseWeek {
    let first, last, count: Int
    let total: Double?
    var average: Double? { count == 0 ? nil : total.map { $0 / Double(count) } }

    // Match the visible calendar rows, clipping partial weeks to this month.
    static func report(_ month: Month, items: [Expense], rates: Rates, code: String) -> [PurchaseWeek] {
        let groups = Dictionary(grouping: items.filter { $0.date.hasPrefix(month.prefix) }) {
            (month.offset + (Int($0.date.suffix(2)) ?? 1) - 1) / 7
        }
        return (0..<month.weeks).map { index in
            let start = 1 + index*7 - month.offset
            let rows = groups[index] ?? []
            return PurchaseWeek(first:max(1,start),last:min(month.count,start+6),
                                count:rows.count,total:rates.total(rows,code))
        }
    }
}

struct SpendingChange {
    let days: Int
    let previous: Double
    let ratio: Double

    init?(month: Month, through limit: Int, items: [Expense], previous rows: [Expense], rates: Rates, code: String) {
        let prior = month.next(-1)
        let end = min(limit,month.count,prior.count)
        guard end > 0, prior.year >= 1996 else { return nil }
        let currentRows = items.filter { $0.date >= month.key(1) && $0.date <= month.key(end) }
        let priorRows = rows.filter { $0.date >= prior.key(1) && $0.date <= prior.key(end) }
        guard !currentRows.isEmpty, let now = rates.total(currentRows,code),
              let before = rates.total(priorRows,code), before > 0 else { return nil }
        days = end
        previous = before
        ratio = (now-before)/before
    }
}

extension Expense {
    // WalletAmount can arrive as one typed value or as its two properties.
    static func wallet(amount:Double?, currency:String?, number:Double?, iso:String?, merchant:String?) throws -> Expense {
        if let amount, let currency {
            guard number == nil, iso?.isEmpty != false else { throw LedgerError.record }
            return try captured(amount:amount,merchant:merchant,code:currency)
        }
        guard let number else { throw LedgerError.amount }
        guard let iso else { throw LedgerError.currency }
        return try captured(amount:number,merchant:merchant,code:iso)
    }
}

// Only derived purchase fields reach the ledger. Never persist alert text.
enum CaptureSource: String, Codable, Sendable {
    case wallet, bank, both
}

enum BankAlert {
    private static let blocked = #"(?i)\b(?:otp|pin|decline|will be|requested|preauth|pre-authorized|fee|fees|cash withdrawal|repayment|reminder|do not share|passcode|discount|win|earn|save|promo|promotion|eligible|minimum|approve|confirm|dispute|code|cvv|password|verification|verify|one[ -]?time|declined|rejected|failed|unsuccessful|denied|cancelled|canceled|pending|request|attempt|reversal|reversed|refund\w*|credited|deposit|withdrawal|transfer|cashback|reward\w*|offer\w*|due|scheduled|authori[sz]ation|not|never)\b|سيتم|قيد التنفيذ|طلب دفع|لم ينجح|غير ناجح|غير مصرح|استعادة|تم إضافة|تم اضافة|وارد|رسوم|رمز|كلمة (?:المرور|السر)|تحقق|تأكيد|تأكيدية|تفعيل|مرفوض|رفض|ملغ|إلغاء|الغاء|لم تتم|لم يتم|فشل|استرداد|استرجاع|إرجاع|إيداع|ايداع|تحويل|سحب|معلق|احصل|اربح|خصم يصل|عرض خاص|مكافأة|مستحق|\b(?:declin\w*|refus\w*|rejet\w*|abgelehnt|storniert|erstattung|gutschrift|vorgemerkt|abgebrochen|fehlgeschlagen|annul\w*|rembours\w*|échoué|crédité|en attente|rechaz\w*|deneg\w*|pendiente|reembolso|devolución|cancelad\w*|estorn\w*|negad\w*|recusad\w*|rifiutat\w*|annullat\w*|rimborso|geweigerd|terugbetaling|odrzucon\w*|zwrot|reddedildi|başarısız|iptal|iade|beklemede|gagal|ditolak|dibatalkan|pengembalian|отказ\w*|отклон\w*|возврат|отмена|зачисление|verification|declinado|fraud|suspicious|attempted|unsuccessful|reversal|cash advance|chargeback|nekades|avvist|afvist|hylätty|zamítnuta|zamietnutá|elutasítva|respinsă|απορρίφθηκε|відхилено|отказано|odbijeno|ditolak|imekataliwa|বাতিল|مسترد|अस्वीकृत|geweier|återbetalning|refusjon|tilbagebetaling|palautus|vrácení|vrátenie|visszatérítés|rambursare|επιστροφή|повернення|възстановяване|povrat|bayaran balik|rejesho|ফেরত|واپسی|फिर्ता|terugbetaling|passwort|kennwort|tan|código|codice|şifre|пароль|код|senha|mot de passe|trả lại|thất bại|hoàn tiền)\b|退款|退回|取消|拒绝|拒絕|失败|失敗|認証|验证码|驗證碼|返金|利用不可|취소|거절|실패|환불|인증|असफल|विफल|अस्वीकृत|रद्द|रिफंड|ไม่สำเร็จ|ยกเลิก|คืนเงิน|رمز المرور|لم يكتمل|لا تشارك"#
    private static let purchase = #"(?i)\b(?:purchase|purchased|amount deducted|deducted|debit transaction|card payment|payment made|payment of|spent|paid|debited|charged|pos|payment successful|successful (?:card )?(?:payment|transaction)|card (?:was )?used|used (?:for|at))\b|(?:^|\s)خصم\s+(?=(?:[a-z]{3}\s*)?\d)|شراء|مشتريات|خصم مبلغ|عملية خصم|خصم من|تمت عملية دفع|مدفوعات|تم (?:ال)?(?:دفع|خصم|سداد|استخدام)|دفعت|خصمت|عملية دفع"#
    // Anchor to the individual amount, not the end of the notification.
    private static let balance = #"(?i)(?:\b(?:(?:saldo|zůstatek|zostatok|egyenleg|sold disponibil|υπόλοιπο|залишок|наличност|stanje|baki|salio|ব্যালেন্স|بقایا|मौज्दात|balans|solde disponible|solde|saldo disponible|saldo disponível|saldo restante|saldo disponibile|saldo|kontostand|verfügbar|guthaben|bakiye|kalan bakiye|остаток|баланс|số dư|dostępne środki)|(?:available|remaining|current|new|avail\.?)\s*(?:balance|bal|limit|credit|funds|amount)|balance|bal|remaining limit|credit limit|outstanding|avl\.?\s*bal|available)|余额|餘額|残高|잔액|शेष राशि|ยอดคงเหลือ|(?:ال)?رصيد(?:ك|كم)?(?:\s+(?:المتاح|الحالي|الجديد|المتبقي|المتوفر|المتاح لك))?|(?:ال)?متبقي(?: من الرصيد)?|المبلغ المتاح|الحد المتاح|حد البطاقة|المتاح)(?:\s+(?:هو|الآن|الان|is|of|now|after transaction))?[\s.:：=\-–،]*$"#
    private static let completed = #"(?i)\b(?:debited|deducted|charged|spent|paid|purchase successful|successful purchase|payment successful|successful payment|purchase of|debit transaction|card purchase|card payment|pos purchase)\b|تم(?:ت)?\s+(?:عملية\s+)?(?:ال)?(?:خصم|سداد|شراء|دفع)|خصم مبلغ|عملية خصم|خصمت|دفعت|عملية شراء|\b(?:kortköp|kortkjøp|kortkøb|korttimaksu|platba kartou|kártyás vásárlás|plată cu cardul|πληρωμή με κάρτα|оплата карткою|плащане с карта|plaćanje karticom|bayaran berjaya|malipo yamefanikiwa|পেমেন্ট সফল|ادائیگی کامیاب|भुक्तानी सफल|betaling suksesvol|kartenzahlung|abgebucht|bezahlt|zahlung erfolgt|paiement effectué|paiement par carte|achat par carte|débité|compra realizada|compra aprobada|pago realizado|pago aprobado|pagamento efetuado|compra aprovada|acquisto effettuato|pagamento effettuato|addebitato|betaling geslaagd|betaald|afgeschreven|płatność kartą|zapłacono|ödeme yapıldı|harcama yapıldı|оплата картой|покупка|списано|pembayaran berhasil|transaksi berhasil|thanh toán thành công)\b|消费成功|支付成功|消費成功|決済完了|ご利用金額|カード利用|승인완료|결제 완료|결제되었습니다|भुगतान सफल|डेबिट किया गया|ชำระเงินสำเร็จ"#
    private static let codes = Expense.scales.keys.sorted().joined(separator:"|")
    private static let moneyPattern = #"(?i)(?<![\p{L}\d])(\#(codes)|د\.?\s?[إا]\.?|درهم(?: إماراتي)?|ر\.?\s?س\.?|ريال سعودي|د\.?\s?ك\.?|دينار كويتي|د\.?\s?ب\.?|ر\.?\s?ق\.?|ر\.?\s?ع\.?|ج\.\s?م\.?|د\.\s?[أعمت]\.?|Kč|Ft|zł|RM|KSh|৳|₦|GH₵|₸|₾|₼|֏|NT\$|MX\$|₡|₲|Rp|US\$|CA\$|AU\$|HK\$|NZ\$|SG\$|R\$|₹|₺|₩|₽|₫|฿|₱|₴|€|£)\s*((?:[0-9]{1,2}(?:,[0-9]{2})+,[0-9]{3}(?:\.[0-9]{1,2})?|[0-9]{1,3}(?:[ '’\u00A0\u202F][0-9]{3})+(?:[.,][0-9]{1,3})?|[0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]{1,3})?|[0-9]{1,3}(?:\.[0-9]{3})+,[0-9]{1,2}|[0-9]+(?:\.[0-9]{1,3}|,[0-9]{1,2})?))(?![0-9]|[.,][0-9])|(?<![0-9.,*•xX])((?:[0-9]{1,2}(?:,[0-9]{2})+,[0-9]{3}(?:\.[0-9]{1,2})?|[0-9]{1,3}(?:[ '’\u00A0\u202F][0-9]{3})+(?:[.,][0-9]{1,3})?|[0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]{1,3})?|[0-9]{1,3}(?:\.[0-9]{3})+,[0-9]{1,2}|[0-9]+(?:\.[0-9]{1,3}|,[0-9]{1,2})?))\s*(\#(codes)|د\.?\s?[إا]\.?|درهم(?: إماراتي)?|ر\.?\s?س\.?|ريال سعودي|د\.?\s?ك\.?|دينار كويتي|د\.?\s?ب\.?|ر\.?\s?ق\.?|ر\.?\s?ع\.?|ج\.\s?م\.?|د\.\s?[أعمت]\.?|Kč|Ft|zł|RM|KSh|৳|₦|GH₵|₸|₾|₼|֏|NT\$|MX\$|₡|₲|Rp|US\$|CA\$|AU\$|HK\$|NZ\$|SG\$|R\$|₹|₺|₩|₽|₫|฿|₱|₴|€|£)(?!\p{L})"#
    // A label and a purchase preposition are independent evidence. Keep the
    // spelling from a label when both describe the same merchant.
    private static let shop = #"(?i)(?:^|[\s,،;|])(?:(?:merchant(?: name)?|store|seller|retailer|payee|işyeri|establecimiento|comercio|estabelecimento|comerciante|marchand|geschäft|商户|商家|店舗|가맹점|المتجر|المستفيد|التاجر|البائع|اسم (?:التاجر|المتجر|البائع))\h*[:：=-]\h*|(?:merchant name|اسم (?:التاجر|المتجر|البائع))\h+)([^,،;|:\n]{1,100})(?=[,،;|:\n]|$)"#
    private static let contextualShop = #"(?i)(?:^|[\s,،;|])(?:at|to|bei|chez|presso|عند|لدى|لصالح|من متجر|من محل|from merchant|merchant|işyeri|establecimiento|comercio|estabelecimento|comerciante|marchand|geschäft|商户|商家|店舗|가맹점|المستفيد|التاجر|البائع)(?:\h*[:：=-]\h*|\h+)([^,،;|:\n]{1,100})(?=[,،;|:\n]|$)"#
    private static let metadata = #"(?i)\h+(?:(?:using|via|with card|on|dated|date|ref(?:erence)?|auth|terminal|time|card ending|available balance|remaining balance|بتاريخ|يوم|الساعة|رقم المرجع|المرجع|عبر|باستخدام|بواسطة|من حسابك?|من بطاقتك?|على بطاقتك?|(?:ال)?رصيد|(?:ال)?متبقي|بمبلغ|for|مبلغ العملية|transaction amount|amount)\b|(?:at|في|am|um|le|el|em|il)\h+\d{1,2}(?=[:/]))"#
    private static let uncertain = #"(?i)\b(?:pending|preauth|validation|unsuccessful|reversal|scheduled|declined|refunded|returned|transferred|deposit|credit received|would be|will be|was not|not completed)\b|سيتم|قيد (?:الانتظار|المعالجة)|مرفوض|لم تكتمل|لم تنجح|غير مكتمل|لم يخصم|تم رد|عكس العملية|تمت إعادة|ايداع|إيداع|تحويل|استرداد|كود التحقق|نسبة خصم|خصم حتى"#
    private static let balanceOnly = #"(?i)^\h*(?:\((?:available balance|remaining balance|balance|الرصيد(?: المتاح)?|المتبقي)\)|(?:remaining|available)\b(?:[.,;]|$))"#
    private static let privateData = #"(?i)\d(?:[ -]?\d){3}|[*xX•]{2}|https?://|@|\b(?:konto|karte|tarjeta|carte|cartão|conta|cuenta|compte|saldo|acct|balance|available|bal|card|account|ending|debit|credit|visa|mastercard|iban|apple pay|your|purchase|payment|used)\b|a/c|رصيد|المتاح|بطاق|حساب|المنتهي|عملية"#

    private static let aliases = [
        "جم": "EGP", "دأ": "JOD", "دع": "IQD", "دم": "MAD", "دت": "TND",
        "KČ": "CZK", "FT": "HUF", "ZŁ": "PLN", "RM": "MYR", "KSH": "KES",
        "৳": "BDT", "₦": "NGN", "GH₵": "GHS", "₸": "KZT", "₾": "GEL",
        "₼": "AZN", "֏": "AMD", "NT$": "TWD", "MX$": "MXN", "₡": "CRC",
        "₲": "PYG", "RP": "IDR",
        "US$":"USD","CA$":"CAD","AU$":"AUD","HK$":"HKD","NZ$":"NZD","SG$":"SGD",
        "R$":"BRL","₹":"INR","₺":"TRY","₩":"KRW","₽":"RUB","₫":"VND",
        "฿":"THB","₱":"PHP","₴":"UAH",
        "دإ":"AED","دا":"AED","درهم":"AED","درهمإماراتي":"AED",
        "رس":"SAR","ريالسعودي":"SAR","دك":"KWD","ديناركويتي":"KWD",
        "دب":"BHD","رق":"QAR","رع":"OMR","€":"EUR","£":"GBP"
    ]

    static func hasMerchant(_ raw: String) -> Bool {
        let name = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard name.rangeOfCharacter(from:.letters) != nil,
              name.range(of:privateData,options:.regularExpression) == nil else { return false }
        let placeholder = #"(?i)^(?:bank|bank account|a store|a merchant|an atm|merchant name|store name|اسم التاجر|اسم البائع|غير متوفر|البنك|الفرع|الصراف|نقاط البيع|غير مصنف|متجر غير محدد|unknown(?: (?:merchant|store))?|(?:merchant|store) (?:unknown|unavailable)|غير معروف|الصراف الآلي|online|pos|atm|not (?:available|provided|specified)|n/?a|null|none|merchant|unavailable|(?:التاجر |تاجر |متجر |المتجر )?(?:غير (?:محدد|معروف|متوفر|متاح)|مجهول)|لا يوجد|متبقي|المتبقي|لدى|عند|من|في)$"#
        return name.range(of:placeholder,options:.regularExpression) == nil
    }

    private static let amountMatcher = try? NSRegularExpression(pattern:moneyPattern)
    private static let shopMatchers = [shop, contextualShop].compactMap { try? NSRegularExpression(pattern:$0) }

    private static func merchant(in text: String, app: String) -> String? {
        let source = text as NSString
        let full = NSRange(location:0,length:source.length)
        var merchants = [String:String]()
        func key(_ name:String) -> String {
            name.folding(options:[.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX"))
                .split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
        }
        let bank = key(app)
        var labels = [NSRange]()
        for (index,matcher) in shopMatchers.enumerated() {
            for match in matcher.matches(in:text,range:full) {
                if index == 0 { labels.append(match.range) }
                else if labels.contains(where:{ NSIntersectionRange($0,match.range).length > 0 }) { continue }
                let name = source.substring(with:match.range(at:1))
                    .trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:".-")))
                    .split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
                let identity = key(name)
                guard hasMerchant(name), identity != bank else { continue }
                if merchants[identity] == nil { merchants[identity] = name }
                if merchants.count > 1 { return nil }
            }
        }
        return merchants.values.first
    }

    private static func normalize(_ input:String) -> String {
        var text = input.precomposedStringWithCanonicalMapping
        text = text.map { character -> String in
            if character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first,
               CharacterSet.decimalDigits.contains(scalar), let digit = character.wholeNumberValue {
                return String(digit)
            }
            return String(character)
        }.joined()
        text = text.replacingOccurrences(of:"٫",with:".").replacingOccurrences(of:"٬",with:",")
            .replacingOccurrences(of:#"[\u200E\u200F\u061C\u202A-\u202E\u2066-\u2069]"#,with:"",options:.regularExpression)
        text = text.replacingOccurrences(of:#"[\u0640\u064B-\u065F\u0670\u200B\uFEFF]"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"[\h]+"#,with:" ",options:.regularExpression)
            .replacingOccurrences(of:#"[：]"#,with:":",options:.regularExpression)
        // A bank can concatenate the debit verb and the amount, e.g. خصمAED.
        text = text.replacingOccurrences(of:#"(?i)(?<!\p{L})خصم(?=[a-z]{3}\s*\d|\d)"#,
                                         with:"خصم ",options:.regularExpression)
        // A wrapped country suffix can appear on the next line before the balance.
        text = text.replacingOccurrences(of:#"\R\s*([A-Z]{2})(?=\s+(?:ال)?متبقي)"#,
                                         with:" $1",options:.regularExpression)
        return text
    }

    private static func decode(_ match:NSTextCheckingResult,_ source:NSString) -> (Double,String)? {
            let prefix = match.range(at:1).location != NSNotFound
            let raw = source.substring(with:match.range(at:prefix ? 1 : 4)).uppercased()
            let key: String = raw.filter { !$0.isWhitespace && $0 != "." }
            let code = aliases[key] ?? key
            guard let scale = Expense.scales[code] else { return nil }
            let printed = source.substring(with:match.range(at:prefix ? 2 : 3))
            if printed.range(of:#",[0-9]{2},"#,options:.regularExpression) != nil,
               !["INR","PKR","BDT","NPR","LKR"].contains(code) { return nil }
            var value: String = printed.filter { !$0.isWhitespace && $0 != "'" && $0 != "’" }
            if let comma = value.lastIndex(of:",") {
                let tail = value.distance(from:comma,to:value.endIndex)-1
                if tail <= 2 {
                    value = value.replacingOccurrences(of:".",with:"").replacingOccurrences(of:",",with:".")
                } else {
                    if tail == 3 && scale == 1000 && value.filter({ $0 == "," }).count == 1 { return nil }
                    value = value.replacingOccurrences(of:",",with:"")
                }
            }
            // A single dot followed by three digits may be a grouping separator.
            if scale != 1000, let dot = value.lastIndex(of:"."),
               value.distance(from:dot,to:value.endIndex) == 4 { return nil }
            guard let amount = Double(value) else { return nil }
            return (amount,code)
    }

    static func parse(app:String,title:String,body:String,now:Date = Date(),rules:[Rule] = savedRules) -> Expense? {
        guard !app.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              title.utf8.count + body.utf8.count <= 4096 else { return nil }
        let text = normalize(title + "\n" + body)
        guard text.range(of:blocked,options:.regularExpression) == nil,
              text.range(of:uncertain,options:.regularExpression) == nil else { return nil }

        let applicable = rules.filter { $0.bank == bankKey(app) }
        if !applicable.isEmpty, let fields = Sample(body) {
            var result: Expense?
            for rule in applicable {
                guard let name = fields.candidate(rule) else { continue }
                guard let row = fields.expense(rule,name:name,now:now),
                      name.lowercased() != bankKey(app) else { return nil }
                if let previous = result, previous.merchant != name || previous.units != row.units || previous.currency != row.currency { return nil }
                result = row
            }
            if let result { return result }
        }
        guard text.range(of:purchase,options:.regularExpression) != nil || text.range(of:completed,options:.regularExpression) != nil,
              let amounts = amountMatcher, shopMatchers.count == 2 else { return nil }
        let source = text as NSString
        let full = NSRange(location:0,length:source.length)
        var payment: (Double,String)?
        var masks = [NSRange]()
        for match in amounts.matches(in:text,range:full) {
            let before = source.substring(to:match.range.location)
            if let label = before.range(of:balance,options:.regularExpression) {
                let start = NSRange(label,in:before).location
                if let previous = masks.last, NSMaxRange(previous) > start { return nil }
                masks.append(NSRange(location:start,length:NSMaxRange(match.range)-start))
                continue
            }
            let after = source.substring(from:NSMaxRange(match.range))
            if let suffix = after.range(of:balanceOnly,options:.regularExpression) {
                masks.append(NSRange(location:match.range.location,
                                     length:match.range.length + NSRange(suffix,in:after).length))
                continue
            }
            guard payment == nil else { return nil }
            guard let (amount,code) = decode(match,source) else { return nil }
            payment = (amount,code)
            masks.append(match.range)
        }
        guard let (amount,code) = payment else { return nil }
        let redacted = NSMutableString(string:text)
        for mask in masks.reversed() { redacted.replaceCharacters(in:mask,with:";") }
        // An unqualified dollar or yen sign cannot identify a currency.
        guard redacted.range(of:"$").location == NSNotFound, redacted.range(of:"¥").location == NSNotFound else { return nil }
        // Split fields only after monetary values and their balance labels
        // have been removed. This keeps dates, account tails and references out.
        let fields = (redacted as String)
            .replacingOccurrences(of:metadata,with:";",options:.regularExpression)
            .replacingOccurrences(of:#"(?i)\h+(?=(?:at|لدى|عند)\h+|(?:merchant|اسم التاجر|التاجر)\h*[:：=-])"#,with:";",options:.regularExpression)
        guard let name = merchant(in:fields,app:app) else { return nil }
        return try? Expense.captured(amount:amount,merchant:name,code:code,now:now)
    }
}

extension BankAlert {
    // Match only the selected app and the exact surrounding token structure.
    // The sample, amounts, account digits and merchant are never stored.
    struct Rule: Codable, Equatable, Sendable {
        let bank: String
        let amountIndex: Int
        let leading, trailing: Int
        let fingerprint: Data
    }
    static let rulesKey = "bankTemplates.v1"
    static var savedRules: [Rule] {
        guard let data = UserDefaults.standard.data(forKey:rulesKey) else { return [] }
        return (try? JSONDecoder().decode([Rule].self,from:data)) ?? []
    }
    static func bankKey(_ label:String) -> String {
        label.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ").lowercased()
    }
    private struct Sample {
        let source: NSString
        let amounts: [NSTextCheckingResult]
        let masked: NSString
        let tokens: [NSRange]

        init?(_ body:String) {
            guard body.utf8.count <= 4096, !body.contains("◊"),
                  let matcher = amountMatcher else { return nil }
            let text = normalize(body)
            guard text.range(of:blocked,options:.regularExpression) == nil,
                  text.range(of:uncertain,options:.regularExpression) == nil else { return nil }
            let ns = text as NSString
            let matches = matcher.matches(in:text,range:NSRange(location:0,length:ns.length))
            guard (1...6).contains(matches.count) else { return nil }
            let buffer = NSMutableString(string:text)
            for m in matches.reversed() { buffer.replaceCharacters(in:m.range,with:" ◊ ") }
            let cleaned = (buffer as String).components(separatedBy:CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator:" ")
            guard let lexer = try? NSRegularExpression(pattern:#"[\p{L}\p{M}]+|\d+|[^\s]"#) else { return nil }
            source = ns
            amounts = matches
            masked = cleaned as NSString
            tokens = lexer.matches(in:cleaned,range:NSRange(location:0,length:(cleaned as NSString).length)).map(\.range)
        }

        func fingerprint(_ left:Int,_ right:Int) -> Data {
            let surrounding = (0..<left).map { masked.substring(with:tokens[$0]) }
                + ["\u{1f}"] + tokens.suffix(right).map { masked.substring(with:$0) }
            let pattern = surrounding.joined(separator:" ").lowercased()
                .replacingOccurrences(of:#"\d+"#,with:"#",options:.regularExpression)
            return Data(SHA256.hash(data:Data(pattern.utf8)))
        }
        func candidate(_ rule:Rule) -> String? {
            guard rule.leading >= 0, rule.trailing >= 0, rule.leading < tokens.count,
                  rule.trailing < tokens.count-rule.leading,
                  fingerprint(rule.leading,rule.trailing) == rule.fingerprint else { return nil }
            let start = tokens[rule.leading].location
            let end = NSMaxRange(tokens[tokens.count-rule.trailing-1])
            return masked.substring(with:NSRange(location:start,length:end-start))
        }
        func expense(_ rule:Rule,name:String,now:Date) -> Expense? {
            guard amounts.indices.contains(rule.amountIndex), name.count <= 100,
                  !name.contains("◊"), hasMerchant(name), bankKey(name) != rule.bank,
                  name.range(of:#"(?i)(?:\b(?:at|ref|merchant|time|on)\b|لدى|متبقي|الساعة|المرجع|[;|])"#,options:.regularExpression) == nil else { return nil }
            let m = amounts[rule.amountIndex]
            guard source.substring(to:m.range.location).range(of:balance,options:.regularExpression) == nil,
                  source.substring(from:NSMaxRange(m.range)).range(of:balanceOnly,options:.regularExpression) == nil,
                  let (value,code) = decode(m,source) else { return nil }
            return try? Expense.captured(amount:value,merchant:name,code:code,now:now)
        }
    }

    static func learn(app:String,body:String,amount:String,currency:String,merchant:String) -> Rule? {
        let bank = bankKey(app)
        let code = currency.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
        let input = normalize(amount).trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        let name = normalize(merchant).split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
        guard !bank.isEmpty, bank.count <= 80, bank.rangeOfCharacter(from:.letters) != nil,
              let value = Double(input), let sample = Sample(body),
              !name.isEmpty, !name.contains("◊"),
              let range = (sample.masked as String).range(of:name,options:.caseInsensitive),
              let expected = try? Expense.captured(amount:value,merchant:name,code:code) else { return nil }
        let match = NSRange(range,in:sample.masked as String)
        guard sample.masked.substring(from:NSMaxRange(match)).range(of:name,options:.caseInsensitive) == nil,
              let left = sample.tokens.firstIndex(where:{ $0.location == match.location }),
              let last = sample.tokens.firstIndex(where:{ NSMaxRange($0) == NSMaxRange(match) }) else { return nil }
        let right = sample.tokens.count-last-1
        let context = sample.masked.substring(to:match.location)+" "+sample.masked.substring(from:NSMaxRange(match))
        guard context.filter({$0.isLetter}).count >= 2 else { return nil }
        let signature = sample.fingerprint(left,right)
        var learned: Rule?
        for index in sample.amounts.indices {
            let rule = Rule(bank:bank,amountIndex:index,leading:left,trailing:right,fingerprint:signature)
            guard let row = sample.expense(rule,name:name,now:Date()), row.currency == code, row.units == expected.units else { continue }
            if learned != nil { return nil }
            learned = rule
        }
        return learned
    }
}
