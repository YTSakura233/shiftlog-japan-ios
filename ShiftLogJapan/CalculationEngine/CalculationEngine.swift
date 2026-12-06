import Foundation

struct BreakInterval: Codable, Equatable, Sendable {
    let start: Date
    let end: Date
}

struct PremiumSpec: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let startMinutesFromMidnight: Int
    let endMinutesFromMidnight: Int
    let weekdays: Set<Int>
    let specificDate: Date?
    let percentage: Decimal
    let fixedHourlyAmount: Decimal
    let fixedShiftAmount: Decimal
    let stackable: Bool
    let priority: Int
    /// Applies only on the region's public holidays (`AppRegion.isPublicHoliday`): Japan's
    /// national holidays, China's statutory holidays.
    let holidaysOnly: Bool

    init(
        id: UUID = UUID(), name: String, startMinutesFromMidnight: Int = 0,
        endMinutesFromMidnight: Int = 1_440, weekdays: Set<Int> = [],
        specificDate: Date? = nil, percentage: Decimal = 0,
        fixedHourlyAmount: Decimal = 0, fixedShiftAmount: Decimal = 0,
        stackable: Bool = true, priority: Int = 0, holidaysOnly: Bool = false
    ) {
        self.id = id; self.name = name; self.holidaysOnly = holidaysOnly
        self.startMinutesFromMidnight = startMinutesFromMidnight
        self.endMinutesFromMidnight = endMinutesFromMidnight
        self.weekdays = weekdays; self.specificDate = specificDate
        self.percentage = percentage; self.fixedHourlyAmount = fixedHourlyAmount
        self.fixedShiftAmount = fixedShiftAmount; self.stackable = stackable; self.priority = priority
    }
}

struct WageCalculation: Equatable, Sendable {
    let rawMinutes: Int
    let effectiveMinutes: Int
    let baseWage: Decimal
    let premiumWage: Decimal
    let transport: Decimal
    let total: Decimal
    let premiumMinutes: [String: Int]
    let appliedRuleNames: [String]
    /// Minutes paid at the statutory overtime rate (over 8 hours a day or 40 hours a week).
    var overtimeMinutes = 0
    /// Minutes worked on the job's statutory rest day.
    var restDayMinutes = 0
    /// Minutes worked on a statutory holiday where the region pays a holiday rate (China: 300%).
    var holidayMinutes = 0
    /// Minutes this shift added to its workday's total, for the 8-hour daily limit.
    var countedDayMinutes = 0
    /// Minutes this shift added to its week's total, for the 40-hour weekly limit.
    var countedWeekMinutes = 0

    /// The same calculation with a different transport amount (after monthly transport rules).
    func replacingTransport(_ newTransport: Decimal) -> WageCalculation {
        var copy = WageCalculation(
            rawMinutes: rawMinutes, effectiveMinutes: effectiveMinutes, baseWage: baseWage,
            premiumWage: premiumWage, transport: newTransport, total: total - transport + newTransport,
            premiumMinutes: premiumMinutes, appliedRuleNames: appliedRuleNames
        )
        copy.overtimeMinutes = overtimeMinutes
        copy.restDayMinutes = restDayMinutes
        copy.holidayMinutes = holidayMinutes
        copy.countedDayMinutes = countedDayMinutes
        copy.countedWeekMinutes = countedWeekMinutes
        return copy
    }
}

/// A region's statutory pay premiums, as extra pay on top of the base hourly wage.
///
/// - Japan (労働基準法 第37条): 25% for time over 8 hours in a workday or 40 hours in a week, 35%
///   on the statutory weekly rest day (法定休日).
/// - Mainland China (劳动法 第四十四条): at least 150% of pay for extended hours (over 8 hours a
///   day or 40 a week under the standard hours system), 200% on rest days when no time off in lieu
///   is given, 300% on statutory holidays. As premiums: 50%, 100% and 200%.
/// - South Korea (근로기준법 제56조, workplaces with five or more employees): 50% for extended
///   work (over 8 hours a day or 40 a week), 50% for holiday work up to 8 hours a day and 100%
///   beyond, both on the weekly paid holiday (주휴일) and on public holidays.
struct StatutoryOvertimeRules: Equatable, Sendable {
    let region: AppRegion
    let dailyLimitMinutes: Int
    let weeklyLimitMinutes: Int
    let overtimeRate: Decimal
    let restDayRate: Decimal
    /// Extra pay for work on a statutory holiday, or nil where the law sets none.
    let holidayRate: Decimal?
    /// Rest-day and holiday work beyond this many minutes in a day is paid at
    /// `longHolidayWorkRate` instead (Korea: 8 hours). Nil where the rate doesn't change.
    var longHolidayWorkAfterMinutes: Int? = nil
    var longHolidayWorkRate: Decimal? = nil

    static let japan = StatutoryOvertimeRules(
        region: .japan, dailyLimitMinutes: 8 * 60, weeklyLimitMinutes: 40 * 60,
        overtimeRate: Decimal(string: "0.25")!, restDayRate: Decimal(string: "0.35")!, holidayRate: nil
    )
    static let chinaMainland = StatutoryOvertimeRules(
        region: .chinaMainland, dailyLimitMinutes: 8 * 60, weeklyLimitMinutes: 40 * 60,
        overtimeRate: Decimal(string: "0.5")!, restDayRate: 1, holidayRate: 2
    )
    static let korea = StatutoryOvertimeRules(
        region: .korea, dailyLimitMinutes: 8 * 60, weeklyLimitMinutes: 40 * 60,
        overtimeRate: Decimal(string: "0.5")!, restDayRate: Decimal(string: "0.5")!, holidayRate: Decimal(string: "0.5")!,
        longHolidayWorkAfterMinutes: 8 * 60, longHolidayWorkRate: 1
    )

    /// The rate for one minute of rest-day or holiday work, after `priorMinutes` of such work
    /// earlier the same day.
    func holidayWorkRate(_ base: Decimal, priorMinutes: Int) -> Decimal {
        if let after = longHolidayWorkAfterMinutes, let long = longHolidayWorkRate, priorMinutes >= after { return long }
        return base
    }
}

/// Values of `Job.statutoryRestWeekday` beyond the weekdays 1–7.
enum StatutoryRestDay {
    static let none = 0
    /// Rest days follow the country's working calendar: weekends, and in China the yearly
    /// arrangement that moves weekend days around festivals.
    static let nationalCalendar = 8
}

/// The statutory premiums that depend on other shifts. Rest-day and holiday hours don't count
/// towards the daily or weekly limit. The caller supplies what earlier shifts for the same employer
/// already used up (see `WageBatch`).
struct StatutoryOvertimeContext: Equatable, Sendable {
    static let dailyLimitMinutes = 8 * 60
    static let weeklyLimitMinutes = 40 * 60
    static let overtimeRate = Decimal(string: "0.25")!
    static let restDayRate = Decimal(string: "0.35")!

    /// Minutes already counted on this shift's workday (the day it starts).
    var priorDayMinutes = 0
    /// Minutes already counted in this shift's week.
    var priorWeekMinutes = 0
    /// Rest-day and holiday minutes already worked on this shift's workday, for rates that rise
    /// after 8 hours of holiday work (Korea).
    var priorHolidayWorkMinutes = 0
    /// Rest-day weekday, 1 (Sunday) to 7, or nil when none is set.
    var restWeekday: Int?
    var overtimeName = "Overtime"
    var restDayName = "Statutory rest day"
    var rules: StatutoryOvertimeRules = .japan
    /// Rest days are the country's days off (`AppRegion.isNationalDayOff`) instead of, or as well
    /// as, `restWeekday`.
    var followsNationalCalendar = false
    var holidayName = "Statutory holiday"

    func isRestDay(_ date: Date, calendar: Calendar) -> Bool {
        if let restWeekday, calendar.component(.weekday, from: date) == restWeekday { return true }
        return followsNationalCalendar && rules.region.isNationalDayOff(date)
    }
}

enum CalculationError: LocalizedError, Equatable {
    case endNotAfterStart
    case shiftTooLong
    case breakOutsideShift
    case overlappingBreaks

    var errorDescription: String? {
        switch self {
        case .endNotAfterStart: return AppLocalization.string("error.shift.end")
        case .shiftTooLong: return AppLocalization.string("error.shift.tooLong")
        case .breakOutsideShift: return AppLocalization.string("error.break.outside")
        case .overlappingBreaks: return AppLocalization.string("error.break.overlap")
        }
    }
}

enum CalculationEngine {
    static func validate(start: Date, end: Date, breaks: [BreakInterval], maximumHours: Int = 24) throws {
        guard end > start else { throw CalculationError.endNotAfterStart }
        guard end.timeIntervalSince(start) <= Double(maximumHours * 3_600) else { throw CalculationError.shiftTooLong }
        let sorted = breaks.sorted { $0.start < $1.start }
        for item in sorted {
            guard item.start >= start, item.end <= end, item.end > item.start else { throw CalculationError.breakOutsideShift }
        }
        for pair in zip(sorted, sorted.dropFirst()) where pair.0.end > pair.1.start {
            throw CalculationError.overlappingBreaks
        }
    }

    static func effectiveMinutes(start: Date, end: Date, breaks: [BreakInterval]) throws -> Int {
        try validate(start: start, end: end, breaks: breaks)
        let total = Int(end.timeIntervalSince(start) / 60)
        let breakMinutes = breaks.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) }
        return max(0, total - breakMinutes)
    }

    static func calculate(
        start: Date, end: Date, breaks: [BreakInterval], hourlyRate: Decimal,
        premiums: [PremiumSpec], transport: Decimal = 0, bonus: Decimal = 0,
        deduction: Decimal = 0, roundingInterval: Int = 1,
        roundingDirection: RoundingDirection = .nearest, wageRoundingUnit: Int = 1,
        currencyFractionDigits: Int = 0,
        overtime: StatutoryOvertimeContext? = nil,
        region: AppRegion = .japan,
        calendar: Calendar = .current
    ) throws -> WageCalculation {
        try validate(start: start, end: end, breaks: breaks)
        let rawMinutes = try effectiveMinutes(start: start, end: end, breaks: breaks)
        let roundedMinutes = round(minutes: rawMinutes, interval: roundingInterval, direction: roundingDirection)
        let minuteRate = hourlyRate / 60
        let base = minuteRate * Decimal(roundedMinutes)
        var premium = Decimal.zero
        var counts: [String: Int] = [:]
        var rulesApplied = Set<String>()
        var fixedShiftApplied = Set<UUID>()
        var overtimeMinutes = 0
        var restDayMinutes = 0
        var holidayMinutes = 0
        var countedDay = 0
        var countedWeek = 0

        // Premiums are counted over the same paid minutes as the base wage: when rounding removes
        // minutes they come off the end of the shift, and minutes added by rounding up are treated
        // as worked straight after the end. Previously the base used rounded minutes while premiums
        // used every worked minute, so the two parts of the same shift disagreed.
        var paidMinutesLeft = roundedMinutes
        var cursor = start
        let lastCursor = end.addingTimeInterval(Double(max(0, roundedMinutes - rawMinutes) + 1) * 60)
        while paidMinutesLeft > 0, cursor < lastCursor {
            let isPaidMinute: Bool
            if cursor < end {
                let next = min(cursor.addingTimeInterval(60), end)
                isPaidMinute = next.timeIntervalSince(cursor) >= 59.9 && !isBreakMinute(cursor, breaks: breaks)
            } else {
                isPaidMinute = true
            }
            if isPaidMinute {
                paidMinutesLeft -= 1
                if let overtime {
                    let rules = overtime.rules
                    let holidayWorkSoFar = overtime.priorHolidayWorkMinutes + holidayMinutes + restDayMinutes
                    if let holidayRate = rules.holidayRate, rules.region.isPublicHoliday(cursor) {
                        premium += minuteRate * rules.holidayWorkRate(holidayRate, priorMinutes: holidayWorkSoFar)
                        holidayMinutes += 1
                        counts[overtime.holidayName, default: 0] += 1
                        rulesApplied.insert(overtime.holidayName)
                    } else if overtime.isRestDay(cursor, calendar: calendar) {
                        premium += minuteRate * rules.holidayWorkRate(rules.restDayRate, priorMinutes: holidayWorkSoFar)
                        restDayMinutes += 1
                        counts[overtime.restDayName, default: 0] += 1
                        rulesApplied.insert(overtime.restDayName)
                    } else {
                        let dayTotal = overtime.priorDayMinutes + countedDay
                        let weekTotal = overtime.priorWeekMinutes + countedWeek
                        countedDay += 1
                        if dayTotal >= rules.dailyLimitMinutes || weekTotal >= rules.weeklyLimitMinutes {
                            // Daily overtime isn't also counted towards the week, so the same
                            // hour is never paid as overtime twice.
                            premium += minuteRate * rules.overtimeRate
                            overtimeMinutes += 1
                            counts[overtime.overtimeName, default: 0] += 1
                            rulesApplied.insert(overtime.overtimeName)
                        } else {
                            countedWeek += 1
                        }
                    }
                }
                let matchingRules = premiums.filter { Self.matches($0, at: cursor, region: region, calendar: calendar) }
                let stackable = matchingRules.filter { $0.stackable }
                let exclusive = matchingRules.filter { !$0.stackable }.max { $0.priority < $1.priority }
                let applied = stackable + (exclusive.map { [$0] } ?? [])
                for rule in applied {
                    premium += minuteRate * rule.percentage
                    premium += rule.fixedHourlyAmount / 60
                    counts[rule.name, default: 0] += 1
                    rulesApplied.insert(rule.name)
                    if rule.fixedShiftAmount != 0, fixedShiftApplied.insert(rule.id).inserted {
                        premium += rule.fixedShiftAmount
                    }
                }
            }
            cursor = cursor.addingTimeInterval(60)
        }

        let roundedBase = roundMoney(base, unit: wageRoundingUnit, fractionDigits: currencyFractionDigits)
        let roundedPremium = roundMoney(premium, unit: wageRoundingUnit, fractionDigits: currencyFractionDigits)
        let total = roundMoney(roundedBase + roundedPremium + bonus - deduction + transport, unit: wageRoundingUnit, fractionDigits: currencyFractionDigits)
        return WageCalculation(
            rawMinutes: rawMinutes, effectiveMinutes: roundedMinutes,
            baseWage: roundedBase, premiumWage: roundedPremium,
            transport: transport, total: total,
            premiumMinutes: counts, appliedRuleNames: rulesApplied.sorted(),
            overtimeMinutes: overtimeMinutes, restDayMinutes: restDayMinutes, holidayMinutes: holidayMinutes,
            countedDayMinutes: countedDay, countedWeekMinutes: countedWeek
        )
    }

    static func round(minutes: Int, interval: Int, direction: RoundingDirection) -> Int {
        guard interval > 1 else { return minutes }
        let value = Decimal(minutes) / Decimal(interval)
        let mode: Decimal.RoundingMode = switch direction {
        case .down: .down
        case .nearest: .plain
        case .up: .up
        }
        var rounded = Decimal.zero
        var source = value
        NSDecimalRound(&rounded, &source, 0, mode)
        return NSDecimalNumber(decimal: rounded * Decimal(interval)).intValue
    }

    static func roundMoney(_ amount: Decimal, unit: Int, fractionDigits: Int = 0) -> Decimal {
        guard unit > 1 else {
            var rounded = Decimal.zero, source = amount
            NSDecimalRound(&rounded, &source, max(0, fractionDigits), .plain)
            return rounded
        }
        var quotient = amount / Decimal(unit)
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &quotient, 0, .plain)
        return rounded * Decimal(unit)
    }

    private static func isBreakMinute(_ date: Date, breaks: [BreakInterval]) -> Bool {
        breaks.contains { date >= $0.start && date < $0.end }
    }

    private static func matches(_ rule: PremiumSpec, at date: Date, region: AppRegion, calendar: Calendar) -> Bool {
        if let specific = rule.specificDate, !calendar.isDate(date, inSameDayAs: specific) { return false }
        if rule.holidaysOnly, !region.isPublicHoliday(date) { return false }
        let weekday = calendar.component(.weekday, from: date)
        if !rule.weekdays.isEmpty, !rule.weekdays.contains(weekday) { return false }
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let start = rule.startMinutesFromMidnight
        let end = rule.endMinutesFromMidnight
        if start == end || (start == 0 && end == 1_440) { return true }
        return start < end ? (minute >= start && minute < end) : (minute >= start || minute < end)
    }
}
