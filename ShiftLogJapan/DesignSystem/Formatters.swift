import Foundation

enum CurrencyFormatter {
    static func string(
        _ amount: Decimal,
        code: String = AppConfiguration.defaultCurrencyCode,
        locale: Locale = .current
    ) -> String {
        let currencyCode = CurrencyCatalog.validated(code)
        if currencyCode == "JPY" { return yen(amount, locale: locale) }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        return formatter.string(from: NSDecimalNumber(decimal: amount))
            ?? "\(currencyCode) \(NSDecimalNumber(decimal: amount).stringValue)"
    }

    /// Yen as people in Japan write it, whatever the interface language: "1,200円" in Japanese and
    /// "¥1,200" elsewhere. The system currency style would show "JP¥1,200" in Chinese, and a
    /// full-width "￥" in Japanese.
    static func yen(_ amount: Decimal, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = 0
        formatter.roundingMode = .halfUp
        let magnitude = formatter.string(from: NSDecimalNumber(decimal: amount < 0 ? -amount : amount))
            ?? NSDecimalNumber(decimal: amount).stringValue
        let sign = amount < 0 ? "-" : ""
        return CurrencyCatalog.prefersYenSuffix(locale) ? "\(sign)\(magnitude)円" : "\(sign)¥\(magnitude)"
    }

    static func fractionDigits(code: String, locale: Locale = .current) -> Int {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = CurrencyCatalog.validated(code)
        return formatter.maximumFractionDigits
    }

    static func inputStep(code: String, wholeUnitStep: Int, locale: Locale = .current) -> Int {
        fractionDigits(code: code, locale: locale) > 0 ? 1 : wholeUnitStep
    }
}

enum CurrencyCatalog {
    private static let preferredCodes = ["JPY", "CNY", "USD", "EUR", "KRW", "TWD", "HKD", "GBP", "CAD", "AUD", "SGD"]
    private static let supportedCodes = Set(Locale.commonISOCurrencyCodes)

    static let allCodes: [String] = {
        let remaining = supportedCodes.subtracting(preferredCodes).sorted()
        return preferredCodes.filter(supportedCodes.contains) + remaining
    }()

    static func validated(_ code: String) -> String {
        let normalized = code.uppercased()
        return supportedCodes.contains(normalized) ? normalized : AppConfiguration.defaultCurrencyCode
    }

    static func prefersYenSuffix(_ locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "ja"
    }

    static func localizedName(for code: String, locale: Locale) -> String {
        locale.localizedString(forCurrencyCode: validated(code)) ?? validated(code)
    }

    static func symbol(for code: String, locale: Locale) -> String {
        if validated(code) == "JPY" { return prefersYenSuffix(locale) ? "円" : "¥" }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = validated(code)
        return formatter.currencySymbol ?? validated(code)
    }
}

enum DurationFormatter {
    static func string(minutes: Int) -> String {
        let hours = minutes / 60, remaining = minutes % 60
        return remaining == 0 ? "\(hours)h" : "\(hours)h \(remaining)m"
    }
}

struct PeriodHeading: Equatable {
    let title: String
    let subtitle: String?
}

enum PeriodHeadingFormatter {
    static func day(_ date: Date, locale: Locale) -> PeriodHeading {
        PeriodHeading(title: date.formatted(.dateTime.year().month().day().locale(locale)), subtitle: nil)
    }

    static func month(_ date: Date, locale: Locale) -> PeriodHeading {
        PeriodHeading(title: date.formatted(.dateTime.year().month(.wide).locale(locale)), subtitle: nil)
    }

    static func year(_ date: Date, locale: Locale) -> PeriodHeading {
        PeriodHeading(title: date.formatted(.dateTime.year().locale(locale)), subtitle: nil)
    }

    static func week(containing date: Date, interval: DateInterval, locale: Locale, calendar: Calendar = .current) -> PeriodHeading {
        let monthTitle = month(date, locale: locale).title
        let weekNumber = max(1, calendar.component(.weekOfMonth, from: date))
        let weekNumberText = localizedWeekNumber(weekNumber, locale: locale)
        let titleFormat = AppLocalization.string("period.week.title", defaultValue: "Week %2$@ of %1$@", locale: locale)
        let title = String(format: titleFormat, locale: locale, arguments: [monthTitle, weekNumberText])
        let subtitle = range(interval, locale: locale, calendar: calendar)
        return PeriodHeading(title: title, subtitle: subtitle)
    }

    static func range(_ interval: DateInterval, locale: Locale, calendar: Calendar = .current) -> String {
        let endDate = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end.addingTimeInterval(-1)
        let startText = interval.start.formatted(.dateTime.year().month().day().locale(locale))
        let endText = endDate.formatted(.dateTime.year().month().day().locale(locale))
        let format = AppLocalization.string("period.range", defaultValue: "%1$@ – %2$@", locale: locale)
        return String(format: format, locale: locale, arguments: [startText, endText])
    }

    private static func localizedWeekNumber(_ number: Int, locale: Locale) -> String {
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        guard identifier.hasPrefix("zh") else { return String(number) }
        let chineseNumerals = ["一", "二", "三", "四", "五", "六"]
        guard chineseNumerals.indices.contains(number - 1) else { return String(number) }
        return chineseNumerals[number - 1]
    }
}

extension Date {
    var startOfMonth: Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: self))!
    }

    var endOfMonth: Date { Calendar.current.date(byAdding: .month, value: 1, to: startOfMonth)! }
}
