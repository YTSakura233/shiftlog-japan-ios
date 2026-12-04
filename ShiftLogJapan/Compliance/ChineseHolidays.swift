import Foundation

/// Public holidays in mainland China, worked out offline.
///
/// Two layers, because the rules come from two places:
///
/// - **Statutory holidays (法定节假日)** follow the 《全国年节及纪念日放假办法》 and are computed:
///   New Year's Day, the Spring Festival (lunar new year's eve and the first three days of the
///   first lunar month from 2025; the first three days before), Qingming (the solar term), Labour
///   Day (1–2 May from 2025; 1 May before), the Dragon Boat and Mid-Autumn festivals, and National
///   Day (1–3 October). Work on these days is paid at least 300% (劳动法 第四十四条).
/// - **The yearly arrangement (调休)** — which days around a festival are taken off and which
///   weekend days are worked instead — is announced by the State Council each November and can't
///   be derived, so the published notices are bundled in `officialSchedules`. Years without a notice
///   still know their statutory holidays and ordinary weekends; `hasOfficialSchedule(for:)` says
///   whether the arrangement is known.
///
/// Every check uses China Standard Time, whatever the device's time zone.
enum ChineseHolidays {
    static let firstSupportedYear = 2020
    static let lastSupportedYear = 2099

    /// When `officialSchedules` was last compared with the State Council notices.
    static let scheduleCheckedAt = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 4).date!

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }()

    private static let lunarCalendar: Calendar = {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }()

    enum Festival: String, CaseIterable, Sendable {
        case newYear, springFestival, qingming, labourDay, dragonBoat, midAutumn, nationalDay

        var localizationKey: String { "holiday.cn.\(rawValue)" }
    }

    enum DayKind: Equatable, Sendable {
        /// A statutory holiday: paid at 300% when worked.
        case statutoryHoliday(Festival)
        /// A day off in the festival break that isn't itself a statutory holiday (a moved weekend
        /// day): a rest day, paid at 200% when worked without time off in lieu.
        case holidayBreak(Festival)
        /// A weekend day worked to make up for the break (调休上班).
        case makeupWorkday(Festival)
        case weekend
        case workday

        var isDayOff: Bool {
            switch self {
            case .statutoryHoliday, .holidayBreak, .weekend: true
            case .makeupWorkday, .workday: false
            }
        }
    }

    typealias MonthDay = JapaneseHolidays.MonthDay

    // MARK: - Lookups

    static func dayKind(_ date: Date) -> DayKind {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return .workday }
        if let kind = table(for: year)[MonthDay(month: month, day: day)] { return kind }
        let weekday = parts.weekday ?? 2
        return weekday == 1 || weekday == 7 ? .weekend : .workday
    }

    static func isStatutoryHoliday(_ date: Date) -> Bool {
        if case .statutoryHoliday = dayKind(date) { return true }
        return false
    }

    static func isDayOff(_ date: Date) -> Bool { dayKind(date).isDayOff }

    static func hasOfficialSchedule(for year: Int) -> Bool { officialSchedules[year] != nil }

    /// Statutory holidays of a year, computed from the rules (no notice needed).
    static func statutoryHolidays(in year: Int) -> [MonthDay: Festival] {
        guard (firstSupportedYear...lastSupportedYear).contains(year) else { return [:] }
        var result: [MonthDay: Festival] = [:]
        func add(_ date: Date?, _ festival: Festival) {
            guard let date else { return }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            // Lunar new year's eve can fall in late January of the same year only; guard anyway.
            guard parts.year == year, let month = parts.month, let day = parts.day else { return }
            result[MonthDay(month: month, day: day)] = festival
        }
        func gregorian(_ month: Int, _ day: Int) -> Date? {
            calendar.date(from: DateComponents(year: year, month: month, day: day))
        }

        add(gregorian(1, 1), .newYear)
        if let newYear = lunarDate(month: 1, day: 1, gregorianYear: year, searchFrom: (1, 15), days: 45) {
            if year >= 2025 { add(calendar.date(byAdding: .day, value: -1, to: newYear), .springFestival) }
            for offset in 0..<3 { add(calendar.date(byAdding: .day, value: offset, to: newYear), .springFestival) }
        }
        add(gregorian(4, qingmingDay(year)), .qingming)
        add(gregorian(5, 1), .labourDay)
        if year >= 2025 { add(gregorian(5, 2), .labourDay) }
        add(lunarDate(month: 5, day: 5, gregorianYear: year, searchFrom: (5, 20), days: 40), .dragonBoat)
        add(lunarDate(month: 8, day: 15, gregorianYear: year, searchFrom: (9, 5), days: 40), .midAutumn)
        for day in 1...3 { add(gregorian(10, day), .nationalDay) }
        return result
    }

    /// Qingming (清明), the solar term at 15° solar longitude: April 4 or 5 this century.
    /// Uses the usual 21st-century approximation; published notices override it where bundled.
    static func qingmingDay(_ year: Int) -> Int {
        let y = Double(year % 100)
        return Int(y * 0.2422 + 4.81) - Int(y / 4)
    }

    // MARK: - Official arrangements (国务院办公厅关于部分节假日安排的通知)

    struct Schedule: Sendable {
        /// Inclusive date ranges taken off, with the festival they belong to.
        let breaks: [(festival: Festival, from: MonthDay, through: MonthDay)]
        /// Weekend days worked instead.
        let makeupWorkdays: [(festival: Festival, day: MonthDay)]
    }

    private static func md(_ month: Int, _ day: Int) -> MonthDay { MonthDay(month: month, day: day) }

    /// Published arrangements. Add each year's notice when it comes out (usually November).
    static let officialSchedules: [Int: Schedule] = [
        // 国办发明电〔2023〕7号
        2024: Schedule(
            breaks: [
                (.newYear, md(1, 1), md(1, 1)),
                (.springFestival, md(2, 10), md(2, 17)),
                (.qingming, md(4, 4), md(4, 6)),
                (.labourDay, md(5, 1), md(5, 5)),
                (.dragonBoat, md(6, 8), md(6, 10)),
                (.midAutumn, md(9, 15), md(9, 17)),
                (.nationalDay, md(10, 1), md(10, 7))
            ],
            makeupWorkdays: [
                (.springFestival, md(2, 4)), (.springFestival, md(2, 18)),
                (.qingming, md(4, 7)),
                (.labourDay, md(4, 28)), (.labourDay, md(5, 11)),
                (.midAutumn, md(9, 14)),
                (.nationalDay, md(9, 29)), (.nationalDay, md(10, 12))
            ]
        ),
        // 国办发明电〔2024〕12号
        2025: Schedule(
            breaks: [
                (.newYear, md(1, 1), md(1, 1)),
                (.springFestival, md(1, 28), md(2, 4)),
                (.qingming, md(4, 4), md(4, 6)),
                (.labourDay, md(5, 1), md(5, 5)),
                (.dragonBoat, md(5, 31), md(6, 2)),
                (.nationalDay, md(10, 1), md(10, 8))
            ],
            makeupWorkdays: [
                (.springFestival, md(1, 26)), (.springFestival, md(2, 8)),
                (.labourDay, md(4, 27)),
                (.nationalDay, md(9, 28)), (.nationalDay, md(10, 11))
            ]
        ),
        // 2026: notice published 2025-11-04
        2026: Schedule(
            breaks: [
                (.newYear, md(1, 1), md(1, 3)),
                (.springFestival, md(2, 15), md(2, 23)),
                (.qingming, md(4, 4), md(4, 6)),
                (.labourDay, md(5, 1), md(5, 5)),
                (.dragonBoat, md(6, 19), md(6, 21)),
                (.midAutumn, md(9, 25), md(9, 27)),
                (.nationalDay, md(10, 1), md(10, 7))
            ],
            makeupWorkdays: [
                (.newYear, md(1, 4)),
                (.springFestival, md(2, 14)), (.springFestival, md(2, 28)),
                (.labourDay, md(5, 9)),
                (.nationalDay, md(9, 20)), (.nationalDay, md(10, 10))
            ]
        ),
        // 国办发明电〔2026〕10号
        2027: Schedule(
            breaks: [
                (.newYear, md(1, 1), md(1, 3)),
                (.springFestival, md(2, 5), md(2, 13)),
                (.qingming, md(4, 3), md(4, 5)),
                (.labourDay, md(5, 1), md(5, 5)),
                (.dragonBoat, md(6, 9), md(6, 9)),
                (.midAutumn, md(9, 15), md(9, 15)),
                (.nationalDay, md(10, 1), md(10, 7))
            ],
            makeupWorkdays: [
                (.springFestival, md(1, 31)), (.springFestival, md(2, 14)),
                (.labourDay, md(5, 8)),
                (.nationalDay, md(9, 26)), (.nationalDay, md(10, 9))
            ]
        )
    ]

    // MARK: - Internals

    private static let cache = ChineseHolidayCache()

    /// Every day of a year that isn't an ordinary weekday or weekend, looked up once per worked
    /// minute by the wage calculation, so it is built once per year.
    private static func table(for year: Int) -> [MonthDay: DayKind] {
        if let cached = cache.value(for: year) { return cached }
        var result: [MonthDay: DayKind] = [:]
        let statutory = statutoryHolidays(in: year)
        if let schedule = officialSchedules[year] {
            for item in schedule.breaks {
                guard let from = calendar.date(from: DateComponents(year: year, month: item.from.month, day: item.from.day)),
                      let through = calendar.date(from: DateComponents(year: year, month: item.through.month, day: item.through.day)) else { continue }
                var day = from
                while day <= through {
                    let parts = calendar.dateComponents([.month, .day], from: day)
                    result[MonthDay(month: parts.month ?? 1, day: parts.day ?? 1)] = .holidayBreak(item.festival)
                    guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                    day = next
                }
            }
            for item in schedule.makeupWorkdays {
                result[item.day] = .makeupWorkday(item.festival)
            }
        }
        // Statutory holidays win over the break they sit in.
        for (day, festival) in statutory { result[day] = .statutoryHoliday(festival) }
        cache.store(result, for: year)
        return result
    }

    /// The Gregorian date in `gregorianYear` of a lunar month and day (not in a leap month),
    /// searching `days` days from `searchFrom` (month, day).
    private static func lunarDate(month: Int, day: Int, gregorianYear: Int, searchFrom: (Int, Int), days: Int) -> Date? {
        guard var date = calendar.date(from: DateComponents(year: gregorianYear, month: searchFrom.0, day: searchFrom.1)) else { return nil }
        for _ in 0..<days {
            let parts = lunarCalendar.dateComponents([.month, .day, .isLeapMonth], from: date)
            if parts.month == month, parts.day == day, parts.isLeapMonth != true { return date }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
            date = next
        }
        return nil
    }
}

private final class ChineseHolidayCache: @unchecked Sendable {
    private var years: [Int: [ChineseHolidays.MonthDay: ChineseHolidays.DayKind]] = [:]
    private let lock = NSLock()

    func value(for year: Int) -> [ChineseHolidays.MonthDay: ChineseHolidays.DayKind]? {
        lock.lock(); defer { lock.unlock() }
        return years[year]
    }

    func store(_ value: [ChineseHolidays.MonthDay: ChineseHolidays.DayKind], for year: Int) {
        lock.lock(); defer { lock.unlock() }
        years[year] = value
    }
}
