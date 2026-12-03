import Foundation

enum WageInputError: Error, Equatable {
    case empty
    case invalid
    case nonPositive
}

enum WageInputParser {
    static func parse(_ input: String, currencyCode: String = AppConfiguration.defaultCurrencyCode) throws -> Decimal {
        let amount = try parseAmount(input, currencyCode: currencyCode)
        guard amount > 0 else { throw WageInputError.nonPositive }
        return amount
    }

    /// Parses a typed money amount where zero is allowed (transport, deductions, received pay).
    /// `decimalSeparator` is the keyboard's separator; when it is a comma, periods are treated as grouping.
    static func parseAmount(
        _ input: String,
        currencyCode: String = AppConfiguration.defaultCurrencyCode,
        decimalSeparator: String = "."
    ) throws -> Decimal {
        var halfWidth = input.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? input
        if decimalSeparator == "," {
            halfWidth = halfWidth
                .replacingOccurrences(of: ".", with: "")
                .replacingOccurrences(of: "'", with: "")
                .replacingOccurrences(of: ",", with: ".")
        }
        let cleaned = halfWidth
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: "'", with: "")
            .filter { !$0.isWhitespace }
        guard !cleaned.isEmpty else { throw WageInputError.empty }
        let pieces = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        let fractionDigits = pieces.count == 2 ? pieces[1].count : 0
        guard pieces.count <= 2,
              pieces.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              fractionDigits <= CurrencyFormatter.fractionDigits(code: currencyCode),
              let amount = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")) else {
            throw WageInputError.invalid
        }
        return amount
    }

    static func format(
        _ amount: Decimal,
        currencyCode: String = AppConfiguration.defaultCurrencyCode,
        locale: Locale = .current
    ) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale)
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? NSDecimalNumber(decimal: amount).stringValue
    }

    // Kept for source compatibility with older tests and call sites.
    static func parseJPY(_ input: String) throws -> Decimal { try parse(input, currencyCode: "JPY") }
    static func formatJPY(_ amount: Decimal, locale: Locale = .current) -> String {
        format(amount, currencyCode: "JPY", locale: locale)
    }
}
