import AppIntents
import Foundation

struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "سجل صرفية"
    static var description = IntentDescription("يحفظ مبلغ المعاملة واسم المتجر في تقويم صرفياتي على الايفون.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "المبلغ")
    var amount: Double

    @Parameter(title: "المتجر")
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
