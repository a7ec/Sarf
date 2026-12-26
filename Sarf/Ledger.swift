import Foundation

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
        return Expense(id: UUID().uuidString, merchant: name.isEmpty ? "متجر غير محدد" : String(name.prefix(100)),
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

    func capture(_ row: Expense) throws {
        try row.validate()
        var rows = try read()
        rows.insert(row, at: 0)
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
        guard end > 0, prior.year >= 1900 else { return nil }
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
