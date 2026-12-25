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
        print("Store checks passed")
    }
}
