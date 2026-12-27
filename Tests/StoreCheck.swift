import Foundation

@main
struct StoreCheck {
    static func main() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let ledger = Ledger(file: path)
        for (name, expected) in [("DB Vertrieb G DE",3),("أدنوك",5),("UBER *EATS",4),("Noon Food AE",4),("Amazon Fresh",2),("Café Nero",1),("Mallory",8),("Netflix",7),("Noon",6)] {
            precondition(MerchantClassifier.index(name) == expected, name)
        }
        try await checkBankAlerts()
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

    static func checkBankAlerts() async throws {
        let training = "خصمAED12.50 من حساب *000 نقطة المقهى متبقي AED30.00"
        guard let template = BankAlert.learn(app:"Example Bank",body:training,amount:"١٢٫٥٠",currency:"aed",merchant:"المقهى")
        else { fatalError("Bank sample did not train") }
        let templateBytes = try JSONEncoder().encode([template])
        let serialized = String(decoding:templateBytes,as:UTF8.self)
        precondition(!serialized.contains("المقهى") && !serialized.contains("12.50") && !serialized.contains("خصم"))
        let templates = try JSONDecoder().decode([BankAlert.Rule].self,from:templateBytes)
        func trained(_ body:String,_ bank:String = "Example Bank",_ title:String = "") -> Expense? {
            BankAlert.parse(app:bank,title:title,body:body,rules:templates)
        }
        let second = "خصمEUR8.22 من حساب *123 نقطة Rail Shop DE متبقي EUR14.40"
        let learned = trained(second,"EXAMPLE BANK","Transaction")
        precondition(learned?.units == 822 && learned?.currency == "EUR" && learned?.merchant == "Rail Shop DE")
        precondition(trained(second,"Other Bank") == nil)
        precondition(trained(second,"Example Bank","Declined") == nil)
        precondition(trained("خصمEUR8.22 من حساب *123 نقطة متبقي EUR14.40") == nil)
        precondition(trained("خصمEUR8.22 من حساب *123 نقطة مجهول متبقي EUR14.40") == nil)
        precondition(trained("إيداعEUR8.22 من حساب *123 نقطة Rail Shop DE متبقي EUR14.40") == nil)
        precondition(BankAlert.learn(app:"Example Bank",body:training,amount:"30",currency:"AED",merchant:"المقهى") == nil)
        precondition(BankAlert.learn(app:"Example Bank",body:training,amount:"12.50",currency:"USD",merchant:"المقهى") == nil)
        precondition(BankAlert.learn(app:"Example Bank",body:"Paid AED12 at Cafe; AED12",amount:"12",currency:"AED",merchant:"Cafe") == nil)
        func alert(_ text:String) -> Expense? {
            BankAlert.parse(app:"ADIB Mobile",title:"",body:text)
        }
        let contexts: [(String,String)] = [
            ("خَصْمAED12.50 من حساب *000 لدى Rail Store G DE متبقي AED7.25", "Rail Store G DE"),
            ("المتبقي AED7.25، تم خصم ١٢٫٥٠AED لدى سوق المدينة الساعة 12:45", "سوق المدينة"),
            ("اسم البائع：مخبز الدار | تم الدفع AED12.50 | المرجع 123456", "مخبز الدار"),
            ("Paid AED12.50 at Cafe; Merchant: CAFE", "CAFE"),
            ("Paid AED12.50 at Rail Shop G DE Ref: 123456", "Rail Shop G DE"),
            ("Card purchase AED12.50 at Bakery at 09:45 on Monday", "Bakery"),
            ("AED7.25 (available balance); Paid AED12.50 at Corner Shop", "Corner Shop"),
            ("تم شراء لدى متجر النور بمبلغ 12.50 AED", "متجر النور"),
            ("Paid AED12.50 at 7-Eleven", "7-Eleven"),
            ("Merchant Name: 7-Eleven\nPaid AED12.50", "7-Eleven")
        ]
        for (text, merchant) in contexts {
            let item = alert(text)
            precondition(item?.merchant == merchant && item?.units == 1250 && item?.currency == "AED", text)
        }
        for text in ["Paid AED12.50 at Cafe; Merchant: Bakery", "Paid AED12.50 at ADIB Mobile",
                     "تم خصم AED12.50 لدى النور لدى المدينة", "تم خصم AED12.50 لدى البنك",
                     "تم خصم AED12.50 لدى المتجر، قيد المعالجة", "Paid AED12.50 at 09:45",
                     "Paid AED12.50 at Bakery USD 7", "Paid AED1 available. AED2 at Bakery", "Card purchase AED7.25 (balance) at Shop"] {
            precondition(alert(text) == nil, text)
        }
        let compact = alert("خصمAED18.32 من حساب 000* لدى Rail Shop G DE متبقي AED24.50")
        precondition(compact?.merchant == "Rail Shop G DE" && compact?.units == 1832 && compact?.currency == "AED")
        precondition(alert("خصمAED18.32 من حساب *000 لدى Rail Shop G\nDE متبقي AED24.50")?.merchant == "Rail Shop G DE")
        let star = alert("خصمAED456.12 من حساب *000 لدى SHOP* AE متبقي AED15.50")
        precondition(star?.merchant == "SHOP* AE" && star?.units == 45612)
        for text in ["تم خصم 24.50AED من حسابك *000 الرصيد هو 350.00AED",
                     "خصمAED18.32 من حساب 000* متبقي AED24.50",
                     "خصمAED18.32 من حساب *000 لدى متبقي AED24.50",
                     "إيداع 600.00AED في حسابك *000 الرصيد هو 15.50AED",
                     "خصمAED18.32 من حساب *000 في دبي متبقي AED24.50", "إيداع 600AED لدى Shop", "Paid AED 5 at Unknown merchant",
                     "Paid AED 5 at N/A", "تم خصم 10AED لدى متجر غير محدد"] {
            precondition(alert(text) == nil, text)
        }
        precondition(alert("الرصيد المتاح ٥٠٠ درهم، تم خصم ٢٥ درهم من حسابك لدى المقهى")?.units == 2500)
        precondition(alert("Your account was debited AED 42.55 at Cafe. Avl Bal: AED 123.00")?.units == 4255)
        precondition(alert("Available balance: SAR 400. Card purchase 20 SAR at Store")?.merchant == "Store")
        precondition(alert("تم الدفع ١٢٫٥٠ ر.س لدى المتجر")?.currency == "SAR")
        precondition(alert("Purchase EUR 1.234,56 at Market")?.units == 123456)
        precondition(alert("Purchase AED 1,25 at Shop")?.units == 125)
        precondition(alert("تم خصم ٤٫٢٥٠ د.ك من حسابك لدى المقهى")?.units == 4250)
        precondition(alert("تم خصم مبلغ من حسابك الرصيد هو 99AED") == nil)
        precondition(alert("تم خصم 12AED و 13AED من حسابك") == nil)
        precondition(alert("سيتم خصم 12AED من حسابك") == nil)
        precondition(alert("Paid EUR 1.000 at Market") == nil)
        precondition(alert("Paid OMR 1.000 at Market")?.units == 1000)
        let localizedAlerts: [(String,String,String)] = [
            ("Kortköp 12 SEK. saldo: SEK 500", "nekades", "SEK"),
            ("Kortkjøp 12 NOK. saldo: NOK 500", "avvist", "NOK"),
            ("Kortkøb 12 DKK. saldo: DKK 500", "afvist", "DKK"),
            ("Korttimaksu 12 €. saldo: EUR 500", "hylätty", "EUR"),
            ("Platba kartou 12 Kč. zůstatek: CZK 500", "zamítnuta", "CZK"),
            ("Platba kartou 12 EUR. zostatok: EUR 500", "zamietnutá", "EUR"),
            ("Kártyás vásárlás 12 Ft. egyenleg: HUF 500", "elutasítva", "HUF"),
            ("Plată cu cardul 12 RON. sold disponibil: RON 500", "respinsă", "RON"),
            ("Πληρωμή με κάρτα 12 €. υπόλοιπο: EUR 500", "απορρίφθηκε", "EUR"),
            ("Оплата карткою 12 ₴. залишок: UAH 500", "відхилено", "UAH"),
            ("Плащане с карта 12 BGN. наличност: BGN 500", "отказано", "BGN"),
            ("Plaćanje karticom 12 EUR. stanje: EUR 500", "odbijeno", "EUR"),
            ("Bayaran berjaya RM 12. baki: MYR 500", "ditolak", "MYR"),
            ("Malipo yamefanikiwa KSh 12. salio: KES 500", "imekataliwa", "KES"),
            ("পেমেন্ট সফল ৳১২. ব্যালেন্স: BDT 500", "বাতিল", "BDT"),
            ("ادائیگی کامیاب 12 PKR. بقایا: PKR 500", "مسترد", "PKR"),
            ("भुक्तानी सफल १२ NPR. मौज्दात: NPR 500", "अस्वीकृत", "NPR"),
            ("Betaling suksesvol 12 ZAR. balans: ZAR 500", "geweier", "ZAR"),
            ("تم الدفع 12 ج.م. الرصيد: EGP 500", "مرفوض", "EGP"),
            ("تم الدفع 12 د.أ. الرصيد: JOD 500", "مرفوض", "JOD"),
            ("تم الدفع 12 د.ع. الرصيد: IQD 500", "مرفوض", "IQD"),
            ("تم الدفع 12 د.م.. الرصيد: MAD 500", "مرفوض", "MAD"),
            ("تم الدفع 12 د.ت. الرصيد: TND 500", "مرفوض", "TND"),
            ("Płatność kartą 12 zł. saldo: PLN 500", "odrzucona", "PLN"),
            ("Paid ₦12. balance: NGN 500", "declined", "NGN"),
            ("Paid GH₵12. balance: GHS 500", "declined", "GHS"),
            ("Paid ₸12. balance: KZT 500", "declined", "KZT"),
            ("Paid ₾12. balance: GEL 500", "declined", "GEL"),
            ("Paid ₼12. balance: AZN 500", "declined", "AZN"),
            ("Paid ֏12. balance: AMD 500", "declined", "AMD"),
            ("Paid NT$12. balance: TWD 500", "declined", "TWD"),
            ("Paid MX$12. balance: MXN 500", "declined", "MXN"),
            ("Paid ₡12. balance: CRC 500", "declined", "CRC"),
            ("Paid ₲12. balance: PYG 500", "declined", "PYG"),
            ("Paid Rp 12. balance: IDR 500", "declined", "IDR"),
        ]
        for (text, rejection, code) in localizedAlerts {
            precondition(alert(text) == nil, text)
            let item = alert(text + "; Merchant: Market")
            precondition(item?.currency == code && item?.units == 12 * Expense.scales[code]!, text)
            precondition(alert(text + "; Merchant: Market " + rejection) == nil, text)
        }
        let international: [(String,String,Int64)] = [
            ("Kartenzahlung 13,50 EUR bei Markt. Kontostand 500 EUR", "EUR", 1350),
            ("Paiement effectué 13,50 € chez Café. Solde disponible 300 €", "EUR", 1350),
            ("Compra realizada US$12.50. Saldo disponible US$200; Merchant: Market", "USD", 1250),
            ("Compra aprovada R$ 1.234,56. Saldo R$ 90; Merchant: Market", "BRL", 123456),
            ("Pagamento effettuato 12,00 EUR presso Bar", "EUR", 1200),
            ("Betaling geslaagd € 15,99; Merchant: Market", "EUR", 1599),
            ("Płatność kartą 20 PLN; Merchant: Market", "PLN", 2000),
            ("Ödeme yapıldı 250 ₺; Merchant: Market", "TRY", 25000),
            ("Списано 100 ₽. Баланс 300 ₽; Merchant: Market", "RUB", 10000),
            ("Pembayaran berhasil IDR 5000; Merchant: Market", "IDR", 500000),
            ("Thanh toán thành công 15000 ₫; Merchant: Market", "VND", 15000),
            ("支付成功 CNY 20.00 余额 CNY 25; Merchant: Market", "CNY", 2000),
            ("カード利用 JPY 1200; Merchant: Market", "JPY", 1200),
            ("결제 완료 ₩12,000; Merchant: Market", "KRW", 12000),
            ("भुगतान सफल ₹१,२३,४५६.७८; Merchant: Market", "INR", 12345678),
            ("ชำระเงินสำเร็จ ฿120; Merchant: Market", "THB", 12000),
            ("Paid CHF 1’200.50; Merchant: Market", "CHF", 120050),
            ("Paid HK$25; Merchant: Market", "HKD", 2500),
            ("Paid CA$25; Merchant: Market", "CAD", 2500),
            ("تم خصم 13.84AED من حسابك *000 الرصيد هو 0.00AED; Merchant: Market", "AED", 1384),
        ]
        for (text, code, units) in international {
            let row = BankAlert.parse(app:"Example Bank", title:"", body:text)
            precondition(row?.currency == code && row?.units == units, text)
        }
        for text in [
            "Kartenzahlung abgelehnt EUR 25",
            "Compra realizada USD 5 rechazada",
            "支付成功 CNY 30 退款",
            "결제 완료 ₩1000 취소",
            "Paiement effectué 50 € refusé",
            "Pagamento effettuato EUR 4 annullato",
            "Paid $50",
            "Paid ¥500",
            "Paid $50 at Store AED 22",
            "Списано 50 ₽ возврат",
            "भुगतान सफल ₹५० रद्द",
            "Compra aprovada R$ 30 cancelada",
            "Betaling geslaagd €25 geweigerd",
            "ชำระเงินสำเร็จ ฿10 คืนเงิน",
            "Pembayaran berhasil IDR 1000 dibatalkan",
            "Płatność kartą 100 PLN odrzucona",
            "Ödeme yapıldı 300 ₺ iptal",
            "Thanh toán thành công 100 ₫ thất bại",
            "カード利用 JPY 1500 取消",
        ] {
            precondition(alert(text + "; Merchant: Market") == nil, text)
        }
        for (code, scale) in Expense.scales {
            for money in [code + " 12", "12 " + code] {
                let row = alert("Paid " + money + " at Market. Available balance " + code + " 500")
                precondition(row?.currency == code && row?.units == 12 * scale && row?.merchant == "Market", code)
                precondition(alert("Purchase declined " + money + " at Market") == nil, code)
            }
        }
        let arabic = alert("تم شراء بمبلغ ١٢٫٥٠ د.إ لدى المقهى، الرصيد ٣٠ درهم")
        precondition(arabic?.units == 1250 && arabic?.merchant == "المقهى")
        precondition(alert("تم خصم مبلغ ٢٥ درهم من بطاقتك لدى إينوك بتاريخ ٢٧/١٢")?.merchant == "إينوك")
        precondition(alert("Purchase at Shop for OMR 2.125")?.units == 2125)
        precondition(alert("Card used for 20 AED at Carrefour using card **1234")?.currency == "AED")
        for text in ["OTP for purchase AED 99 at Shop","رمز التحقق لشراء ٥ درهم لدى متجر",
                     "Purchase declined AED 2 at Shop","Refund for purchase AED 1 at Shop",
                     "Purchase AED 1 USD 2 at Shop","Purchase at Shop. Available balance AED 55",
                     "Purchase AED 22 at card ending 1111","Paid 20 at Shop","Purchase AED 1,2,5 at Shop",
                     "تم رفض عملية شراء ٥ درهم لدى متجر","Purchase AED 99 at Shop 123456"] {
            precondition(alert(text) == nil)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:file) }
        let ledger = Ledger(file:file)
        let now = Date()
        let item = BankAlert.parse(app:"ADIB Mobile",title:"Card purchase",
                                   body:"AED 80.00 at ADNOC. Avail Bal AED 100",now:now)!
        let wallet = try Expense.captured(amount:80,merchant:"Adnoc",code:"AED",now:now)
        try await ledger.capture(item,source:.bank,at:now)
        try await ledger.capture(wallet,source:.wallet,at:now.addingTimeInterval(30))
        let paired = try await ledger.read()
        precondition(paired.count == 1 && paired.first?.captureSource == .both)
        let stored = try String(contentsOf:file,encoding:.utf8)
        precondition(!stored.contains("Avail Bal") && !stored.contains("ADIB Mobile"))
        func another(_ value:Expense) -> Expense {
            var copy = value
            copy.id = UUID().uuidString
            return copy
        }
        try await ledger.capture(another(wallet),source:.wallet,at:now)
        try await ledger.capture(another(item),source:.bank,at:now)
        let matched = try await ledger.read()
        precondition(matched.count == 2 && matched.allSatisfy { $0.captureSource == .both })
        try await ledger.capture(another(wallet),source:.wallet,at:now)
        try await ledger.capture(another(wallet),source:.wallet,at:now)
        try await ledger.capture(another(item),source:.bank,at:now.addingTimeInterval(121))
        let distinct = try await ledger.read()
        precondition(distinct.count == 5)
        let unnamed = try Expense.captured(amount:24.50,merchant:nil,code:"AED",now:now)
        try await ledger.capture(unnamed,source:.bank,at:now)
        let unchanged = try await ledger.read()
        precondition(unchanged.count == distinct.count)
        let named = try Expense.captured(amount:24.50,merchant:"Shop",code:"AED",now:now)
        try await ledger.capture(unnamed,source:.wallet,at:now)
        try await ledger.capture(named,source:.bank,at:now.addingTimeInterval(12))
        let enriched = try await ledger.read()
        precondition(enriched.count == 6 && enriched[0].merchant == "Shop" && enriched[0].captureSource == .both)
        try await ledger.capture(another(unnamed),source:.wallet,at:now)
        try await ledger.capture(another(unnamed),source:.wallet,at:now)
        try await ledger.capture(another(named),source:.bank,at:now)
        let ambiguous = try await ledger.read()
        precondition(ambiguous.count == 9 && ambiguous[0].captureSource == .bank)
    }
}

