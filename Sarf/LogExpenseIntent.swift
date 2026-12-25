import AppIntents
import Foundation

extension Notification.Name {
    static let sarfChanged = Notification.Name("SarfChanged")
}

struct WalletExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "سجل صرفية بعملة المعاملة"
    static var description = IntentDescription("اربط المبلغ من المعاملة مع عملته واسم التاجر. ما يحتاج تدخل رمز العملة اذا وصل مع المبلغ.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "المبلغ مع العملة")
    var payment: IntentCurrencyAmount

    @Parameter(title: "التاجر")
    var merchant: String?

    static var parameterSummary: some ParameterSummary {
        Summary("سجل \(\.$payment) عند \(\.$merchant)")
    }

    func perform() async throws -> some IntentResult {
        guard let value = Double(String(describing: payment.amount)) else { throw LedgerError.amount }
        let item = try Expense.captured(amount:value, merchant:merchant, code:payment.currencyCode)
        try await Ledger.shared.capture(item)
        await MainActor.run {
            NotificationCenter.default.post(name:.sarfChanged, object:nil)
        }
        return .result()
    }
}
