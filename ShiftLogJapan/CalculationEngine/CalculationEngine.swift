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
    /// Applies only on Japanese national holidays (see `JapaneseHolidays`).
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
        copy.countedDayMinutes = countedDayMinutes
        copy.countedWeekMinutes = countedWeekMinutes
        return copy
    }
}

/// Japan's Labour Standards Act premiums that depend on other shifts: at least 25% for time over
/// 8 hours in a workday or 40 hours in a week, and at least 35% for work on the statutory weekly
/// rest day (法定休日). Rest-day hours don't count towards the 8 or 40 hours. The caller supplies
/// what earlier shifts for the same employer already used up (see `WageBatch`).
struct StatutoryOvertimeContext: Equatable, Sendable {
    static let dailyLimitMinutes = 8 * 60
    static let weeklyLimitMinutes = 40 * 60
    static let overtimeRate = Decimal(string: "0.25")!
    static let restDayRate = Decimal(string: "0.35")!

    /// Minutes already counted on this shift's workday (the day it starts).
    var priorDayMinutes = 0
    /// Minutes already counted in this shift's week.
    var priorWeekMinutes = 0
    /// Rest-day weekday, 1 (Sunday) to 7, or nil when none is set.
    var restWeekday: Int?
    var overtimeName = "Overtime"
    var restDayName = "Statutory rest day"
}

enum CalculationError: LocalizedError, Equatable {
    case endNotAfterStart
    case shiftTooLong
    case breakOutsideShift
    case overlappingBreaks

    var errorDescription: String? {
        switch self {
        case .endNotAfterStart: return String(localized: "error.shift.end")
        case .shiftTooLong: return String(localized: "error.shift.tooLong")
        case .breakOutsideShift: return String(localized: "error.break.outside")
        case .overlappingBreaks: return String(localized: "error.break.overlap")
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
                    if let restWeekday = overtime.restWeekday, calendar.component(.weekday, from: cursor) == restWeekday {
                        premium += minuteRate * StatutoryOvertimeContext.restDayRate
                        restDayMinutes += 1
                        counts[overtime.restDayName, default: 0] += 1
                        rulesApplied.insert(overtime.restDayName)
                    } else {
                        let dayTotal = overtime.priorDayMinutes + countedDay
                        let weekTotal = overtime.priorWeekMinutes + countedWeek
                        countedDay += 1
                        if dayTotal >= StatutoryOvertimeContext.dailyLimitMinutes || weekTotal >= StatutoryOvertimeContext.weeklyLimitMinutes {
                            // Daily overtime isn't also counted towards the week, so the same
                            // hour is never paid as overtime twice.
                            premium += minuteRate * StatutoryOvertimeContext.overtimeRate
                            overtimeMinutes += 1
                            counts[overtime.overtimeName, default: 0] += 1
                            rulesApplied.insert(overtime.overtimeName)
                        } else {
                            countedWeek += 1
                        }
                    }
                }
                let matchingRules = premiums.filter { Self.matches($0, at: cursor, calendar: calendar) }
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
            overtimeMinutes: overtimeMinutes, restDayMinutes: restDayMinutes,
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

    private static func matches(_ rule: PremiumSpec, at date: Date, calendar: Calendar) -> Bool {
        if let specific = rule.specificDate, !calendar.isDate(date, inSameDayAs: specific) { return false }
        if rule.holidaysOnly, !JapaneseHolidays.isHoliday(date) { return false }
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
