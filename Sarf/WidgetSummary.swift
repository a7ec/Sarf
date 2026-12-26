import Foundation
import WidgetKit

struct WidgetSummary: Codable {
    static let group = "group.dev.a7med.sarf"
    let currency, language: String
    let firstWeekday:Int?
    let precision:Int
    let totals:[String:Double]
    let missing:Set<String>
    let counts:[String:Int]

    static var location: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)?
            .appendingPathComponent("day-totals.json")
    }

    #if !WIDGET_EXTENSION
    // Called on the ledger actor after successful writes, including Wallet shortcuts.
    static func publish(_ rows:[Expense]) {
        guard let url = location else { return }
        let defaults = UserDefaults.standard
        let code = defaults.string(forKey:"currency") ?? "AED"
        let rates = Rates.cached
        let calendar = Month.calendar
        let now = Date()
        let first = Month(calendar.date(byAdding:.month,value:-1,to:now) ?? now).key(1)
        let end = Month(now).next(2).key(1)
        let groups = Dictionary(grouping:rows.filter { $0.date >= first && $0.date < end },by:\.date)
        let totals = groups.compactMapValues { rates.total($0,code) }
        let snapshot = Self(currency:code,language:languageCode,firstWeekday:Month.firstWeekday,
                            precision:String(Expense.scales[code] ?? 100).count-1,
                            totals:totals,missing:Set(groups.keys).subtracting(totals.keys),
                            counts:groups.mapValues { $0.count })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        do {
            let bytes = try encoder.encode(snapshot)
            if (try? Data(contentsOf:url)) == bytes { return }
            try bytes.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            WidgetCenter.shared.reloadAllTimelines()
        } catch { NSLog("Sarf widget refresh unavailable") }
    }
    #endif
}
