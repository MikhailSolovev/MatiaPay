import Testing

@testable import MatiaPay

@Suite struct CheckoutAmountTests {
    /// "<" is backspace.
    private func typed(_ keys: String) -> CheckoutAmount {
        var amount = CheckoutAmount()
        for key in keys {
            switch key {
            case ".": amount.press(.point)
            case "<": amount.press(.backspace)
            default: amount.press(.digit(key.wholeNumberValue ?? -1))
            }
        }
        return amount
    }

    @Test(arguments: [
        ("", "€0", 0),
        ("12", "€12", 1200),
        ("12.", "€12.", 1200),
        ("12.5", "€12.5", 1250),
        ("12.50", "€12.50", 1250),
        ("12.509", "€12.50", 1250),        // a third decimal is refused
        ("0012", "€12", 1200),             // leading zeros change nothing
        (".5", "€0.5", 50),
        ("1..5", "€1.5", 150),             // a second point is refused
        ("0.00", "€0.00", 0),
        ("12.5<", "€12.", 1200),
        ("12.5<<", "€12", 1200),
        ("12.5<<<", "€1", 100),
        ("<", "€0", 0),
        ("1250.5", "€1,250.5", 125_050),
        ("9999.99", "€9,999.99", 999_999),
        ("99999", "€9,999", 999_900),      // a digit over the maximum is refused
    ] as [(String, String, Int64)])
    func keys(_ keys: String, display: String, minor: Int64) {
        let amount = typed(keys)

        #expect(amount.display == display)
        #expect(amount.minor == minor)
    }

    @Test func refusedKeysSayNo() {
        var amount = typed("12.50")
        var empty = CheckoutAmount()

        #expect(amount.press(.digit(1)) == false)
        #expect(amount.press(.point) == false)
        #expect(empty.press(.backspace) == false)
    }

    @Test func clearStartsOver() {
        var amount = typed("12.50")

        amount.press(.clear)

        #expect(amount == CheckoutAmount())
    }
}
