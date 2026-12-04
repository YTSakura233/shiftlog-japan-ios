import SwiftUI

/// The country or region whose rules the app follows: public holidays, statutory overtime,
/// minimum wages, yearly income thresholds, payslip deductions, the documents worth reminding about,
/// and the wording of limit warnings. One region applies to the whole app (`UserSettings.regionCode`).
///
/// Adding a region means adding a case here and its tables (holidays, minimum wages, thresholds),
/// plus the region-suffixed strings (`*.jp` / `*.cn` keys).
enum AppRegion: String, CaseIterable, Identifiable, Sendable {
    case japan = "JP"
    case chinaMainland = "CN"

    var id: String { rawValue }

    /// Unknown or empty codes (stores from before regions existed) are Japan, where the app began.
    init(code: String?) {
        self = AppRegion(rawValue: (code ?? "").uppercased()) ?? .japan
    }

    /// Suffix for region-specific localization keys, e.g. `disclaimer.full.cn`.
    var keySuffix: String {
        switch self {
        case .japan: "jp"
        case .chinaMainland: "cn"
        }
    }

    /// The localization key for text that differs by region. Japan, where the app began, keeps the
    /// original key; other regions add their suffix (`disclaimer.full` → `disclaimer.full.cn`).
    func key(_ base: String) -> String { self == .japan ? base : "\(base).\(keySuffix)" }

    func text(_ base: String) -> LocalizedStringKey { LocalizedStringKey(key(base)) }

    func string(_ base: String, defaultValue: String, locale: Locale) -> String {
        AppLocalization.string(key(base), defaultValue: defaultValue, locale: locale)
    }

    func localizedName(locale: Locale) -> String {
        AppLocalization.string("region.\(keySuffix)", defaultValue: rawValue, locale: locale)
    }

    var defaultCurrencyCode: String {
        switch self {
        case .japan: "JPY"
        case .chinaMainland: "CNY"
        }
    }

    var timeZoneIdentifier: String {
        switch self {
        case .japan: "Asia/Tokyo"
        case .chinaMainland: "Asia/Shanghai"
        }
    }

    /// A typical starting hourly wage for the onboarding field, in the region's currency.
    var sampleHourlyWage: Decimal {
        switch self {
        case .japan: 1_200
        case .chinaMainland: 25
        }
    }

    /// The region a new user most likely works in: from the device region, then the language.
    static func preferred(for locale: Locale = .current) -> AppRegion {
        switch locale.region?.identifier.uppercased() {
        case "CN": return .chinaMainland
        case "JP": return .japan
        default: break
        }
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        return identifier.hasPrefix("zh-hans") || identifier == "zh" ? .chinaMainland : .japan
    }

    // MARK: - Calendar

    /// Public holidays as premiums count them: Japan's national holidays, China's statutory ones.
    func isPublicHoliday(_ date: Date) -> Bool {
        switch self {
        case .japan: JapaneseHolidays.isHoliday(date)
        case .chinaMainland: ChineseHolidays.isStatutoryHoliday(date)
        }
    }

    /// Whether the country's standard working calendar has the day off (weekends, holidays and,
    /// in China, the yearly arrangement that moves weekend days).
    func isNationalDayOff(_ date: Date) -> Bool {
        switch self {
        case .japan:
            let weekday = JapaneseHolidays.calendar.component(.weekday, from: date)
            return weekday == 1 || weekday == 7 || JapaneseHolidays.isHoliday(date)
        case .chinaMainland:
            return ChineseHolidays.isDayOff(date)
        }
    }

    /// What the calendar shows for a day, if anything.
    ///
    /// `date` is a day of the app's calendar (its start in `calendar`), not an instant: midnight
    /// in Tokyo is still the previous evening in Beijing, so the day is looked up by its
    /// year, month and day rather than by where that instant falls in the region's time zone.
    func dayNote(for date: Date, locale: Locale, calendar: Calendar = .current) -> RegionDayNote? {
        switch self {
        case .japan:
            let day = Self.sameDay(date, from: calendar, in: JapaneseHolidays.calendar)
            guard let name = JapaneseHolidays.name(for: day) else { return nil }
            return RegionDayNote(title: name, kind: .holiday)
        case .chinaMainland:
            switch ChineseHolidays.dayKind(Self.sameDay(date, from: calendar, in: ChineseHolidays.calendar)) {
            case .statutoryHoliday(let festival):
                return RegionDayNote(title: festivalName(festival, locale: locale), kind: .holiday)
            case .holidayBreak(let festival):
                return RegionDayNote(title: festivalName(festival, locale: locale), kind: .dayOff)
            case .makeupWorkday(let festival):
                return RegionDayNote(title: festivalName(festival, locale: locale), kind: .makeupWorkday)
            case .weekend, .workday:
                return nil
            }
        }
    }

    /// Noon of `date`'s calendar day in `source`, as an instant in `target`'s time zone.
    static func sameDay(_ date: Date, from source: Calendar, in target: Calendar) -> Date {
        var parts = source.dateComponents([.year, .month, .day], from: date)
        parts.hour = 12
        return target.date(from: parts) ?? date
    }

    private func festivalName(_ festival: ChineseHolidays.Festival, locale: Locale) -> String {
        AppLocalization.string(festival.localizationKey, defaultValue: festival.rawValue, locale: locale)
    }

    // MARK: - Statutory overtime

    var statutoryOvertimeRules: StatutoryOvertimeRules {
        switch self {
        case .japan: .japan
        case .chinaMainland: .chinaMainland
        }
    }

    /// Whether new jobs start with the statutory premiums on. In Japan they apply to part-time work
    /// as well; in China most part-time (非全日制) and student work is paid a flat hourly rate, so
    /// full-time shift workers turn them on.
    var statutoryOvertimeOnForNewJobs: Bool { self == .japan }

    /// Japan's late-night premium (深夜割増, 22:00–5:00) is statutory; China has none nationwide.
    var deepNightPremiumOnForNewJobs: Bool { self == .japan }

    // MARK: - Work-hour limits

    /// Hours a week allowed during declared vacation periods, as the new-period default.
    var defaultVacationMinutesPerSevenDays: Int {
        switch self {
        case .japan: 40 * 60
        // 《高等学校国际学生勤工助学管理办法》: up to 16 hours a week in winter and summer breaks.
        case .chinaMainland: 16 * 60
        }
    }

    /// Onboarding choices for what the app is used for, with the weekly limit each suggests.
    var purposes: [WorkPurpose] {
        switch self {
        case .japan:
            [
                WorkPurpose(id: "student", titleKey: "purpose.student", detailKey: "purpose.student.detail", weeklyLimitMinutes: 28 * 60),
                WorkPurpose(id: "family", titleKey: "purpose.family", detailKey: "purpose.family.detail", weeklyLimitMinutes: 28 * 60),
                WorkPurpose(id: "general", titleKey: "purpose.general", detailKey: nil, weeklyLimitMinutes: nil, statutoryOvertime: true),
                WorkPurpose(id: "custom", titleKey: "purpose.custom", detailKey: nil, weeklyLimitMinutes: nil)
            ]
        case .chinaMainland:
            [
                WorkPurpose(id: "cn.shift", titleKey: "purpose.cn.shift", detailKey: "purpose.cn.shift.detail", weeklyLimitMinutes: nil, statutoryOvertime: true),
                WorkPurpose(id: "cn.partTime", titleKey: "purpose.cn.partTime", detailKey: "purpose.cn.partTime.detail", weeklyLimitMinutes: 24 * 60),
                WorkPurpose(id: "cn.student", titleKey: "purpose.cn.student", detailKey: "purpose.cn.student.detail", weeklyLimitMinutes: 8 * 60),
                WorkPurpose(id: "cn.international", titleKey: "purpose.cn.international", detailKey: "purpose.cn.international.detail", weeklyLimitMinutes: 8 * 60),
                WorkPurpose(id: "custom", titleKey: "purpose.custom", detailKey: nil, weeklyLimitMinutes: nil)
            ]
        }
    }

    // MARK: - Pay records

    /// Payslip deductions in the order the payment form lists them.
    var deductionKinds: [PaymentDeduction] {
        switch self {
        case .japan: [.incomeTax, .employmentInsurance, .healthInsurance, .pension, .residentTax, .other]
        case .chinaMainland: [.incomeTax, .pension, .healthInsurance, .employmentInsurance, .housingFund, .other]
        }
    }

    /// Deductions shown before the user adds more: what most part-time payslips have.
    var deductionsShownByDefault: Set<PaymentDeduction> {
        switch self {
        case .japan: [.incomeTax, .employmentInsurance]
        case .chinaMainland: [.incomeTax]
        }
    }

    // MARK: - Documents

    var credentialTypes: [CredentialReminderType] {
        switch self {
        case .japan: [.residencePeriod, .residenceCard, .passport, .workPermissionReview, .myNumberCard]
        case .chinaMainland: [.residencePermit, .workStudyPermit, .passport, .idCard, .healthCertificate]
        }
    }

    var defaultCredentialType: CredentialReminderType { credentialTypes[0] }
}

struct RegionDayNote: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// A public / statutory holiday.
        case holiday
        /// Off as part of a holiday break, without being a statutory holiday itself.
        case dayOff
        /// A weekend day worked to make up for a break.
        case makeupWorkday
    }

    let title: String
    let kind: Kind
}

/// An onboarding answer to "what do you use the app for", and the defaults it suggests.
struct WorkPurpose: Identifiable, Equatable, Sendable {
    let id: String
    let titleKey: String
    let detailKey: String?
    /// The suggested weekly limit, or nil to leave the limit reminder off.
    let weeklyLimitMinutes: Int?
    /// Whether the first job starts with statutory overtime premiums on.
    var statutoryOvertime: Bool? = nil
}

extension UserSettings {
    var region: AppRegion {
        get { AppRegion(code: regionCode) }
        set { regionCode = newValue.rawValue }
    }
}

extension EnvironmentValues {
    /// The region from `UserSettings`, set once at the root.
    @Entry var appRegion: AppRegion = .japan
}

/// Caution and warning thresholds that keep the 24 h / 26 h of a 28 h limit for any limit,
/// rounded to 15 minutes.
enum LimitThresholds {
    static func defaults(forLimit limit: Int) -> (caution: Int, warning: Int) {
        func scaled(_ numerator: Int) -> Int {
            let value = Double(limit) * Double(numerator) / 28
            return max(15, Int((value / 15).rounded()) * 15)
        }
        let warning = min(limit, scaled(26))
        return (min(warning, scaled(24)), warning)
    }
}
