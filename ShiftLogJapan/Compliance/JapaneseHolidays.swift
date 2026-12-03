import Foundation

/// Japanese national holidays (国民の祝日), worked out offline from the rules in the
/// 国民の祝日に関する法律 instead of a downloaded list:
///
/// - fixed-date holidays, and the "Happy Monday" holidays on the n-th Monday of a month;
/// - the spring and autumn equinox days from the usual astronomical approximation, which the
///   Cabinet Office confirms each February for the following year;
/// - substitute holidays (振替休日): a holiday on a Sunday moves to the next day that isn't one;
/// - citizens' holidays (国民の休日): a day sandwiched between two holidays.
///
/// Years from 2020 are supported, including the one-off moves for the Tokyo Olympics in 2020
/// and 2021. Earlier years return no holidays rather than guessing at older rules.
enum JapaneseHolidays {
    static let firstSupportedYear = 2020
    static let lastSupportedYear = 2099

    /// The calendar holidays are evaluated in: Japan time, whatever the device's time zone.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return calendar
    }

    static func isHoliday(_ date: Date) -> Bool {
        name(for: date) != nil
    }

    /// The holiday's Japanese name, or nil when the day isn't a national holiday.
    static func name(for date: Date) -> String? {
        let calendar = calendar
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return holidays(in: year)[MonthDay(month: month, day: day)]
    }

    struct MonthDay: Hashable, Comparable {
        let month: Int
        let day: Int
        static func < (lhs: MonthDay, rhs: MonthDay) -> Bool {
            (lhs.month, lhs.day) < (rhs.month, rhs.day)
        }
    }

    private static let cache = HolidayCache()

    static func holidays(in year: Int) -> [MonthDay: String] {
        guard (firstSupportedYear...lastSupportedYear).contains(year) else { return [:] }
        if let cached = cache.value(for: year) { return cached }
        let computed = compute(year)
        cache.store(computed, for: year)
        return computed
    }

    private static func compute(_ year: Int) -> [MonthDay: String] {
        var result: [MonthDay: String] = [:]
        func add(_ month: Int, _ day: Int, _ name: String) { result[MonthDay(month: month, day: day)] = name }

        add(1, 1, "元日")
        add(1, nthMonday(2, month: 1, year: year), "成人の日")
        add(2, 11, "建国記念の日")
        add(2, 23, "天皇誕生日")
        add(3, vernalEquinoxDay(year), "春分の日")
        add(4, 29, "昭和の日")
        add(5, 3, "憲法記念日")
        add(5, 4, "みどりの日")
        add(5, 5, "こどもの日")
        switch year {
        case 2020:
            add(7, 23, "海の日"); add(7, 24, "スポーツの日"); add(8, 10, "山の日")
        case 2021:
            add(7, 22, "海の日"); add(7, 23, "スポーツの日"); add(8, 8, "山の日")
        default:
            add(7, nthMonday(3, month: 7, year: year), "海の日")
            add(8, 11, "山の日")
            add(10, nthMonday(2, month: 10, year: year), "スポーツの日")
        }
        add(9, nthMonday(3, month: 9, year: year), "敬老の日")
        add(9, autumnalEquinoxDay(year), "秋分の日")
        add(11, 3, "文化の日")
        add(11, 23, "勤労感謝の日")

        let calendar = calendar
        let named = result.keys.sorted()

        // Citizens' holiday: a weekday between two holidays (in practice mid-September).
        for (first, second) in zip(named, named.dropFirst()) {
            guard let a = date(year, first, calendar), let b = date(year, second, calendar),
                  calendar.dateComponents([.day], from: a, to: b).day == 2,
                  let between = calendar.date(byAdding: .day, value: 1, to: a),
                  calendar.component(.weekday, from: between) != 1 else { continue }
            let key = monthDay(between, calendar)
            if result[key] == nil { result[key] = "国民の休日" }
        }

        // Substitute holiday: a holiday on a Sunday makes the next non-holiday day a holiday.
        for key in named {
            guard let holiday = date(year, key, calendar), calendar.component(.weekday, from: holiday) == 1 else { continue }
            var next = calendar.date(byAdding: .day, value: 1, to: holiday)
            while let candidate = next, result[monthDay(candidate, calendar)] != nil {
                next = calendar.date(byAdding: .day, value: 1, to: candidate)
            }
            if let next, calendar.component(.year, from: next) == year {
                result[monthDay(next, calendar)] = "振替休日"
            }
        }
        return result
    }

    private static func nthMonday(_ n: Int, month: Int, year: Int) -> Int {
        let calendar = calendar
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return 1 }
        let weekday = calendar.component(.weekday, from: first) // 1 = Sunday, 2 = Monday
        let firstMonday = 1 + (9 - weekday) % 7
        return firstMonday + (n - 1) * 7
    }

    /// Valid for 1980–2099.
    static func vernalEquinoxDay(_ year: Int) -> Int {
        let y = Double(year - 1980)
        return Int(20.8431 + 0.242194 * y) - Int(y / 4)
    }

    /// Valid for 1980–2099.
    static func autumnalEquinoxDay(_ year: Int) -> Int {
        let y = Double(year - 1980)
        return Int(23.2488 + 0.242194 * y) - Int(y / 4)
    }

    private static func date(_ year: Int, _ key: MonthDay, _ calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: key.month, day: key.day))
    }

    private static func monthDay(_ date: Date, _ calendar: Calendar) -> MonthDay {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return MonthDay(month: parts.month ?? 1, day: parts.day ?? 1)
    }
}

/// Holidays are looked up once per worked minute when a holiday premium is set, so each year's
/// table is computed once.
private final class HolidayCache: @unchecked Sendable {
    private var years: [Int: [JapaneseHolidays.MonthDay: String]] = [:]
    private let lock = NSLock()

    func value(for year: Int) -> [JapaneseHolidays.MonthDay: String]? {
        lock.lock(); defer { lock.unlock() }
        return years[year]
    }

    func store(_ value: [JapaneseHolidays.MonthDay: String], for year: Int) {
        lock.lock(); defer { lock.unlock() }
        years[year] = value
    }
}
