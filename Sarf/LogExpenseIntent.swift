import AppIntents
import Foundation

extension Notification.Name {
    static let sarfChanged = Notification.Name("SarfChanged")
}

struct WalletExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "تسجيل مصروف تلقائي"
    static var description = IntentDescription("اربط المبلغ والتاجر من المحفظة، أو التطبيق والعنوان والنص من إشعار البنك. استخدم مصدرًا واحدًا في كل فرع.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "مبلغ المحفظة مع عملته")
    var payment: IntentCurrencyAmount?

    @Parameter(title: "المبلغ بدون رمز العملة")
    var number: Double?

    @Parameter(title: "رمز العملة من المعاملة")
    var iso: String?

    @Parameter(title: "اسم التاجر")
    var merchant: String?

    @Parameter(title: "تطبيق البنك")
    var bankApp: String?

    @Parameter(title: "عنوان الإشعار")
    var alertTitle: String?

    @Parameter(title: "نص الإشعار")
    var alertBody: String?

    static var parameterSummary: some ParameterSummary {
        Summary("تسجيل مصروف من Apple Pay أو إشعار البنك") {
            \.$number
            \.$iso
            \.$merchant
            \.$payment
            \.$bankApp
            \.$alertTitle
            \.$alertBody
        }
    }

    func perform() async throws -> some IntentResult {
        let now = Date()
        if payment != nil || number != nil {
            let value = payment.flatMap { Double(String(describing:$0.amount)) }
            if payment != nil && value == nil { throw LedgerError.amount }
            let item = try Expense.wallet(amount:value,currency:payment?.currencyCode,
                                          number:number,iso:iso,merchant:merchant)
            try await Ledger.shared.capture(item,source:.wallet,at:now)
        } else if let app = bankApp {
            guard let item = BankAlert.parse(app:app,title:alertTitle ?? "",body:alertBody ?? "",now:now)
                else { return .result() }
            try await Ledger.shared.capture(item,source:.bank,at:now)
        } else {
            throw LedgerError.amount
        }
        await MainActor.run {
            NotificationCenter.default.post(name:.sarfChanged, object:nil)
        }
        return .result()
    }
}
