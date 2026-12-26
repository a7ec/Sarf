import AppIntents
import Foundation

extension Notification.Name {
    static let sarfChanged = Notification.Name("SarfChanged")
}

struct WalletExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "سجل صرفية بعملة المعاملة"
    static var description = IntentDescription("اربط التاجر والمبلغ مع العملة. أو اترك المبلغ الأول فارغًا واختر قيمة المبلغ ورمز العملة من متغيّر WalletAmount.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "المبلغ مع العملة")
    var payment: IntentCurrencyAmount?

    @Parameter(title: "قيمة المبلغ المنفصلة")
    var number: Double?

    @Parameter(title: "رمز العملة من المعاملة")
    var iso: String?

    @Parameter(title: "التاجر")
    var merchant: String?

    static var parameterSummary: some ParameterSummary {
        Summary("سجل \(\.$payment) عند \(\.$merchant)") {
            \.$number
            \.$iso
        }
    }

    func perform() async throws -> some IntentResult {
        let value = payment.flatMap { Double(String(describing:$0.amount)) }
        if payment != nil && value == nil { throw LedgerError.amount }
        let item = try Expense.wallet(amount:value,currency:payment?.currencyCode,
                                      number:number,iso:iso,merchant:merchant)
        try await Ledger.shared.capture(item)
        await MainActor.run {
            NotificationCenter.default.post(name:.sarfChanged, object:nil)
        }
        return .result()
    }
}
