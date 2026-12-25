import AppIntents
import Foundation

struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "سجل صرفية"
    static var description = IntentDescription("يحفظ مبلغ المعاملة واسم التاجر في تقويم صرفياتي على الايفون.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "المبلغ")
    var amount: Double

    @Parameter(title: "التاجر")
    var merchant: String?

    @Parameter(title: "رمز العملة", default: "AED")
    var currency: String

    static var parameterSummary: some ParameterSummary {
        Summary("سجل \(\.$amount) \(\.$currency) في \(\.$merchant)")
    }

    func perform() async throws -> some IntentResult {
        let item = try Expense.captured(amount: amount, merchant: merchant, code: currency)
        try await Ledger.shared.capture(item)
        await MainActor.run {
            NotificationCenter.default.post(name: .sarfChanged, object: nil)
        }
        return .result()
    }
}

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
