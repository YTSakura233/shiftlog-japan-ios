import Foundation

/// Public holidays in South Korea (공휴일), worked out offline.
///
/// - **Fixed and lunar holidays** come from 「공휴일에 관한 법률」 and 「관공서의 공휴일에 관한 규정」:
///   New Year's Day, Seollal (the day before, the day of and the day after the lunar new year),
///   Independence Movement Day (3·1절), Labour Day (노동절, 1 May), Children's Day, Buddha's
///   Birthday (lunar 4/8), Memorial Day, Constitution Day (제헌절, again a holiday from 2026),
///   Liberation Day, Chuseok (lunar 8/14–16), National Foundation Day, Hangul Day and Christmas.
///   Lunar dates use the Korean lunar calendar (`Calendar.Identifier.dangi`, iOS 26 and later),
///   which occasionally differs by a day from the Chinese one (Seollal 2027 and 2028, Buddha's
///   Birthday 2023). Earlier systems use the Chinese calendar corrected by `dangiCorrections`.
/// - **Substitute holidays (대체공휴일)** are computed: Seollal and Chuseok when a day of them falls
///   on a Sunday or another holiday; the national days, Children's Day, Buddha's Birthday,
///   Christmas and (from 2026) Labour Day when they fall on a Saturday, Sunday or another holiday.
///   Each kind is covered from the year the law first gave it a substitute.
/// - **Election days and temporary holidays (임시공휴일)** can't be derived, so the known ones are
///   bundled in `designatedDays`; `designatedDaysCheckedAt` says when the list was last checked.
///
/// Labour Day has been a paid holiday for employees under the 근로기준법 for decades and a public
/// holiday for everyone from 2026, so it counts as a holiday in every supported year: the app is
/// about employees' pay. Every check uses Korea Standard Time, whatever the device's time zone.
enum KoreanHolidays {
    static let firstSupportedYear = 2020
    static let lastSupportedYear = 2099

    /// When `designatedDays` was last compared with government announcements.
    static let designatedDaysCheckedAt = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 6).date!

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        return calendar
    }()

    private static let lunarCalendar: Calendar = {
        var calendar: Calendar
        if #available(iOS 26, macOS 26, *) {
            calendar = Calendar(identifier: .dangi)
        } else {
            calendar = Calendar(identifier: .chinese)
        }
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        return calendar
    }()

    /// Whether `lunarCalendar` is the Chinese calendar, which needs `dangiCorrections`.
    private static var usesChineseCalendar: Bool { lunarCalendar.identifier == .chinese }

    struct LunarDay: Hashable, Sendable {
        let year: Int, month: Int, day: Int
    }

    /// The holiday dates (lunar 1/1, 4/8 and 8/15) on which the Korean lunar calendar falls a day
    /// after the Chinese one, 2020–2099, worked out from `Calendar.Identifier.dangi`.
    static let dangiCorrections: [LunarDay: MonthDay] = [
        LunarDay(year: 2023, month: 4, day: 8): MonthDay(month: 5, day: 27),
        LunarDay(year: 2027, month: 1, day: 1): MonthDay(month: 2, day: 7),
        LunarDay(year: 2028, month: 1, day: 1): MonthDay(month: 1, day: 27),
        LunarDay(year: 2040, month: 8, day: 15): MonthDay(month: 9, day: 21),
        LunarDay(year: 2061, month: 1, day: 1): MonthDay(month: 1, day: 22),
        LunarDay(year: 2089, month: 1, day: 1): MonthDay(month: 2, day: 11),
        LunarDay(year: 2089, month: 8, day: 15): MonthDay(month: 9, day: 19),
        LunarDay(year: 2092, month: 1, day: 1): MonthDay(month: 2, day: 8),
        LunarDay(year: 2096, month: 8, day: 15): MonthDay(month: 10, day: 1),
        LunarDay(year: 2098, month: 8, day: 15): MonthDay(month: 9, day: 10)
    ]

    enum Holiday: String, CaseIterable, Sendable {
        case newYear, seollal, independenceMovement, labourDay, childrensDay, buddhasBirthday
        case memorialDay, constitutionDay, liberationDay, chuseok, nationalFoundation, hangulDay, christmas
        case substitute, election, temporary

        var localizationKey: String { "holiday.kr.\(rawValue)" }
    }

    typealias MonthDay = JapaneseHolidays.MonthDay

    // MARK: - Lookups

    static func holiday(on date: Date) -> Holiday? {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return table(for: year)[MonthDay(month: month, day: day)]
    }

    static func isHoliday(_ date: Date) -> Bool { holiday(on: date) != nil }

    /// Weekends and holidays: the days off of the usual Monday-to-Friday working week.
    static func isDayOff(_ date: Date) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 || weekday == 7 || isHoliday(date)
    }

    /// Every holiday of a year, substitute days included.
    static func holidays(in year: Int) -> [MonthDay: Holiday] { table(for: year) }

    // MARK: - Rules

    /// When each kind of holiday first had a substitute day: Seollal, Chuseok and Children's Day
    /// from 2014; the national days from 4 August 2021; Buddha's Birthday and Christmas from
    /// 4 May 2023; Labour Day and Constitution Day from 2026, when they became public holidays.
    private static func substituteStart(for holiday: Holiday) -> (year: Int, month: Int, day: Int)? {
        switch holiday {
        case .seollal, .chuseok, .childrensDay: (2014, 1, 1)
        case .independenceMovement, .liberationDay, .nationalFoundation, .hangulDay: (2021, 8, 4)
        case .buddhasBirthday, .christmas: (2023, 5, 4)
        case .labourDay, .constitutionDay: (2026, 1, 1)
        case .newYear, .memorialDay, .substitute, .election, .temporary: nil
        }
    }

    /// Seollal and Chuseok only move for Sundays; the other days for Saturdays too.
    private static func triggersSubstitute(_ holiday: Holiday, weekday: Int) -> Bool {
        switch holiday {
        case .seollal, .chuseok: weekday == 1
        default: weekday == 1 || weekday == 7
        }
    }

    /// The statutory holidays of a year before substitutes, each day with every holiday on it
    /// (Chuseok and National Foundation Day can fall on the same day).
    static func baseHolidays(in year: Int) -> [MonthDay: [Holiday]] {
        guard (firstSupportedYear...lastSupportedYear).contains(year) else { return [:] }
        var result: [MonthDay: [Holiday]] = [:]
        func add(_ date: Date?, _ holiday: Holiday) {
            guard let date else { return }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            guard parts.year == year, let month = parts.month, let day = parts.day else { return }
            result[MonthDay(month: month, day: day), default: []].append(holiday)
        }
        func gregorian(_ month: Int, _ day: Int) -> Date? {
            calendar.date(from: DateComponents(year: year, month: month, day: day))
        }

        add(gregorian(1, 1), .newYear)
        if let newYear = lunarDate(month: 1, day: 1, gregorianYear: year, searchFrom: (1, 15), days: 45) {
            for offset in -1...1 { add(calendar.date(byAdding: .day, value: offset, to: newYear), .seollal) }
        }
        add(gregorian(3, 1), .independenceMovement)
        add(gregorian(5, 1), .labourDay)
        add(gregorian(5, 5), .childrensDay)
        add(lunarDate(month: 4, day: 8, gregorianYear: year, searchFrom: (4, 15), days: 50), .buddhasBirthday)
        add(gregorian(6, 6), .memorialDay)
        if year >= 2026 { add(gregorian(7, 17), .constitutionDay) }
        add(gregorian(8, 15), .liberationDay)
        if let chuseok = lunarDate(month: 8, day: 15, gregorianYear: year, searchFrom: (9, 1), days: 45) {
            for offset in -1...1 { add(calendar.date(byAdding: .day, value: offset, to: chuseok), .chuseok) }
        }
        add(gregorian(10, 3), .nationalFoundation)
        add(gregorian(10, 9), .hangulDay)
        add(gregorian(12, 25), .christmas)
        for item in designatedDays where item.year == year { add(gregorian(item.month, item.day), item.kind) }
        return result
    }

    // MARK: - Election days and temporary holidays

    struct DesignatedDay: Sendable {
        let year: Int, month: Int, day: Int
        let kind: Holiday
    }

    /// Election days (공직선거법 임기만료 선거일 and presidential by-elections) and temporary holidays
    /// designated by the Cabinet, as announced. Election days set by law are listed ahead.
    static let designatedDays: [DesignatedDay] = [
        DesignatedDay(year: 2020, month: 4, day: 15, kind: .election),
        DesignatedDay(year: 2020, month: 8, day: 17, kind: .temporary),
        DesignatedDay(year: 2022, month: 3, day: 9, kind: .election),
        DesignatedDay(year: 2022, month: 6, day: 1, kind: .election),
        DesignatedDay(year: 2023, month: 10, day: 2, kind: .temporary),
        DesignatedDay(year: 2024, month: 4, day: 10, kind: .election),
        DesignatedDay(year: 2024, month: 10, day: 1, kind: .temporary),
        DesignatedDay(year: 2025, month: 1, day: 27, kind: .temporary),
        DesignatedDay(year: 2025, month: 6, day: 3, kind: .election),
        DesignatedDay(year: 2026, month: 6, day: 3, kind: .election),
        DesignatedDay(year: 2028, month: 4, day: 12, kind: .election)
    ]

    // MARK: - Internals

    private static let cache = KoreanHolidayCache()

    private static func table(for year: Int) -> [MonthDay: Holiday] {
        if let cached = cache.value(for: year) { return cached }
        let base = baseHolidays(in: year)
        var result: [MonthDay: Holiday] = [:]
        for (day, holidays) in base { result[day] = holidays[0] }

        // Days that need a substitute, in date order so each takes the next free weekday.
        var pending: [Date] = []
        for (monthDay, holidays) in base {
            guard let date = calendar.date(from: DateComponents(year: year, month: monthDay.month, day: monthDay.day)) else { continue }
            let weekday = calendar.component(.weekday, from: date)
            for holiday in holidays {
                guard let start = substituteStart(for: holiday),
                      let from = calendar.date(from: DateComponents(year: start.year, month: start.month, day: start.day)),
                      date >= from else { continue }
                // Overlapping another holiday: two holidays on one day, or a weekday holiday that is
                // also part of Seollal or Chuseok counts once for each.
                let overlaps = holidays.count > 1 && holiday == holidays.last
                if triggersSubstitute(holiday, weekday: weekday) || overlaps {
                    pending.append(date)
                }
            }
        }
        for date in pending.sorted() {
            var candidate = calendar.date(byAdding: .day, value: 1, to: date) ?? date
            // The next day that is neither a weekend nor already a holiday (Seollal's substitute
            // comes after the whole three days).
            for _ in 0..<14 {
                let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: candidate)
                let key = MonthDay(month: parts.month ?? 1, day: parts.day ?? 1)
                let weekend = parts.weekday == 1 || parts.weekday == 7
                if parts.year == year, !weekend, result[key] == nil {
                    result[key] = .substitute
                    break
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: candidate) else { break }
                candidate = next
            }
        }
        cache.store(result, for: year)
        return result
    }

    /// The Gregorian date in `gregorianYear` of a Korean lunar month and day (not in a leap month),
    /// searching `days` days from `searchFrom` (month, day).
    private static func lunarDate(month: Int, day: Int, gregorianYear: Int, searchFrom: (Int, Int), days: Int) -> Date? {
        if usesChineseCalendar, let corrected = dangiCorrections[LunarDay(year: gregorianYear, month: month, day: day)] {
            return calendar.date(from: DateComponents(year: gregorianYear, month: corrected.month, day: corrected.day, hour: 12))
        }
        return searchLunarDate(month: month, day: day, gregorianYear: gregorianYear, searchFrom: searchFrom, days: days, in: lunarCalendar)
    }

    /// The same search in a given lunar calendar, so tests can compare the Chinese calendar with
    /// its corrections against the Korean one.
    static func searchLunarDate(month: Int, day: Int, gregorianYear: Int, searchFrom: (Int, Int), days: Int, in lunarCalendar: Calendar) -> Date? {
        guard var date = calendar.date(from: DateComponents(year: gregorianYear, month: searchFrom.0, day: searchFrom.1, hour: 12)) else { return nil }
        for _ in 0..<days {
            let parts = lunarCalendar.dateComponents([.month, .day, .isLeapMonth], from: date)
            if parts.month == month, parts.day == day, parts.isLeapMonth != true { return date }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
            date = next
        }
        return nil
    }
}

private final class KoreanHolidayCache: @unchecked Sendable {
    private var years: [Int: [KoreanHolidays.MonthDay: KoreanHolidays.Holiday]] = [:]
    private let lock = NSLock()

    func value(for year: Int) -> [KoreanHolidays.MonthDay: KoreanHolidays.Holiday]? {
        lock.lock(); defer { lock.unlock() }
        return years[year]
    }

    func store(_ value: [KoreanHolidays.MonthDay: KoreanHolidays.Holiday], for year: Int) {
        lock.lock(); defer { lock.unlock() }
        years[year] = value
    }
}
