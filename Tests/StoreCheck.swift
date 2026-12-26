import Foundation

@main
struct StoreCheck {
    static func main() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let ledger = Ledger(file: path)
        let empty = try await ledger.read()
        precondition(empty.isEmpty)
        let payment = try Expense.captured(amount: 19.95, merchant: " Café ", code: "eur")
        precondition(payment.units == 1995 && payment.merchant == "Café" && payment.currency == "EUR")
        let omr = try Expense.captured(amount: 0.125, merchant: nil, code: "OMR")
        precondition(omr.units == 125 && !omr.merchant.isEmpty)
        for value in [Double.nan, Double.infinity, -1.0, 0.0, 12.345] {
            let item = try? Expense.captured(amount: value, merchant: nil, code: "AED")
            precondition(item == nil)
        }
        try await ledger.capture(payment)
        try await ledger.capture(omr)
        var updated = payment
        updated.units = 125
        updated.automatic = false
        let rows = try await ledger.apply(.init(op: "save", row: updated))
        precondition(rows.count == 2 && rows[1].units == 125 && rows[1].automatic)
        let second = Ledger(file: path)
        let persisted = try await second.read()
        precondition(persisted.count == 2)
        let remaining = try await ledger.apply(.init(op: "delete", row: updated))
        precondition(remaining.count == 1 && remaining[0].currency == "OMR")
        let bad = Data("invalid".utf8)
        try bad.write(to: path)
        do {
            try await ledger.capture(payment)
            fatalError("Corrupt file was overwritten")
        } catch is DecodingError {}
        let after = try Data(contentsOf: path)
        precondition(after == bad)
        let feb = Month(Month.stamp.date(from:"2028-02-01 12:00")!)
        precondition(feb.count == 29 && feb.offset == 1 && feb.weeks == 5)
        precondition(feb.next(-2).key(31) == "2027-12-31")
        precondition(feb.next(-1).weeks == 6)
        let start = Month(Month.stamp.date(from:"2027-02-01 12:00")!)
        for (delta, count) in [(0,4),(1,5),(3,6)] {
            let m = start.next(delta)
            precondition(m.weeks == count)
            for w: CGFloat in [280,330,387,395] {
                precondition(abs(m.rowHeight(w)*CGFloat(count)-Month.gridHeight(w)) < 0.001)
            }
        }
        func enter(_ keys: String, _ code: String) -> String {
            keys.reduce("") { AmountPad.press(String($1), on:$0, code:code) }
        }
        precondition(enter("..125","AED") == "0.12")
        precondition(enter("0001.2345","OMR") == "1.234")
        precondition(enter("12.","JPY") == "12")
        precondition(AmountPad.press("delete",on:"1.2",code:"EUR") == "1.")
        precondition(Expense.scales.count >= 150 && Expense.scales["ILS"] == nil)
        let fx = Rates(time_last_update_unix:0,rates:["EUR":1,"AED":4,"OMR":0.5])
        precondition(abs((fx.total([payment,omr],"AED") ?? 0) - 80.8) < 0.00001)
        precondition(fx.total([payment],"JPY") == nil)
        precondition(fx.total([payment],"EUR") == 19.95)
        let direct = try Expense.wallet(amount:19.95,currency:"EUR",number:nil,iso:nil,merchant:"Shop")
        let split = try Expense.wallet(amount:nil,currency:nil,number:19.95,iso:" eur ",merchant:"Shop")
        precondition(direct.currency == split.currency && direct.units == split.units)
        precondition((try? Expense.wallet(amount:nil,currency:nil,number:1,iso:nil,merchant:nil)) == nil)
        precondition((try? Expense.wallet(amount:2,currency:"USD",number:3,iso:"AED",merchant:nil)) == nil)
        var a = payment, b = payment, c = payment
        a.date = feb.key(8)
        b.date = feb.next(-1).key(8)
        c.date = feb.next(-1).key(30)
        a.units *= 2
        let delta = SpendingChange(month:feb,through:31,items:[a],previous:[b,c],rates:fx,code:"EUR")
        precondition(delta?.days == 29 && delta?.ratio == 1)
        precondition(SpendingChange(month:feb,through:7,items:[a],previous:[b],rates:fx,code:"EUR") == nil)
        precondition(SpendingChange(month:feb,through:9,items:[a],previous:[b],rates:fx,code:"JPY") == nil)
        var another = payment
        another.merchant = "Other"
        let colors = Expense.palette([another,payment,payment])
        precondition(colors.count == 2 && colors[another.colorKey] != colors[payment.colorKey])
        var later = payment
        later.date = "2029-01-03"
        later.merchant = "  CAFÉ "
        var saved = Expense.palette([later,another],saved:colors)
        precondition(later.colorKey == payment.colorKey && saved == colors)
        precondition(!Expense.assign(colors[another.colorKey]!,to:later.colorKey,in:&saved))
        precondition(Expense.assign(91,to:later.colorKey,in:&saved))
        precondition(Expense.palette([payment],saved:saved)[payment.colorKey] == 91)
        let many = (0..<500).map { i -> Expense in
            var item = payment
            item.merchant = "Shop " + String(i)
            return item
        }
        precondition(Set(Expense.palette(many,saved:saved).values).count == 502)
        var first = payment, sunday = omr, monday = payment, outside = payment
        first.date = feb.key(1)
        sunday.date = feb.key(6)
        monday.date = feb.key(7)
        outside.date = feb.next(-1).key(31)
        for day in 1...7 {
            let m = Month(feb.start,firstWeekday:day)
            let parts = PurchaseWeek.report(m,items:[first,sunday,monday,outside],rates:fx,code:"AED")
            precondition(parts.flatMap { Array($0.first...$0.last) } == Array(1...29))
            precondition(parts.reduce(0) { $0 + $1.count } == 3)
            for part in parts.dropFirst() {
                let startDate = Month.calendar.date(byAdding:.day,value:part.first-1,to:m.start)!
                precondition(Month.calendar.component(.weekday,from:startDate) == day)
            }
        }
        let weeks = PurchaseWeek.report(feb,items:[first,sunday,monday,outside],rates:fx,code:"AED")
        precondition(weeks.count == 5 && weeks[0].first == 1 && weeks[0].last == 6)
        precondition(weeks[0].count == 2 && abs((weeks[0].average ?? 0) - 40.4) < 0.00001)
        precondition(weeks[1].first == 7 && weeks[1].count == 1)
        precondition(weeks[4].last == 29 && weeks[4].average == nil)
        precondition(PurchaseWeek.report(feb,items:[first],rates:fx,code:"JPY")[0].average == nil)
        print("Store checks passed")
    }
}
