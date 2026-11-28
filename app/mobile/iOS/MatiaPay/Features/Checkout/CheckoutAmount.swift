/// m01 keypad: calculator-style entry in euros with at most 2 decimals.
struct CheckoutAmount: Equatable {
    enum Key: Equatable { case digit(Int), point, backspace, clear }

    /// €9,999.99. The contract has no maximum: the cap bounds the 76 pt text.
    static let maxMinor: Int64 = 999_999

    private var whole = ""      // digits before the point, no leading zero ("" is 0)
    private var fraction = ""   // 0...2 digits after the point
    private var hasPoint = false

    var minor: Int64 {
        (Int64(whole) ?? 0) * 100 + (Int64(fraction.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0)
    }

    /// What was typed: "€0", "€12", "€12.", "€12.5", "€1,250.50". Fixed English format, like the designs;
    /// a partly typed amount cannot go through a currency formatter.
    var display: String {
        var digits = whole.isEmpty ? "0" : whole
        if digits.count > 3 { digits.insert(",", at: digits.index(digits.endIndex, offsetBy: -3)) }
        return "€" + digits + (hasPoint ? "." + fraction : "")
    }

    /// False when the key is refused.
    @discardableResult
    mutating func press(_ key: Key) -> Bool {
        var next = self
        switch key {
        case .digit(let digit):
            guard (0...9).contains(digit) else { return false }
            if hasPoint {
                guard fraction.count < 2 else { return false }
                next.fraction.append(String(digit))
            } else if !(whole.isEmpty && digit == 0) {   // a leading zero changes nothing
                next.whole.append(String(digit))
            }
        case .point:
            guard !hasPoint else { return false }
            next.hasPoint = true
        case .backspace:
            if !fraction.isEmpty {
                next.fraction.removeLast()
            } else if hasPoint {
                next.hasPoint = false
            } else if !whole.isEmpty {
                next.whole.removeLast()
            } else {
                return false
            }
        case .clear:
            next = CheckoutAmount()
        }
        guard next.minor <= Self.maxMinor else { return false }
        self = next
        return true
    }
}
