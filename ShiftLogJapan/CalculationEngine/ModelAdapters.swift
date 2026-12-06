import Foundation

enum ModelAdapters {
    /// The reporting period a shift's hours and pay belong to: the one containing the start of the
    /// times being reported (scheduled or actual). This matches the usual Japanese payroll practice
    /// of attributing a shift to the day it starts. Filtering by overlap instead counted a shift
    /// that crosses a period boundary (for example 11/30 22:00–12/1 03:00) in full in both periods.
    static func shiftBelongs(start: Date, to interval: DateInterval) -> Bool {
        start >= interval.start && start < interval.end
    }

    static func wageRate(for jobID: UUID, on date: Date, rates: [WageRate]) -> Decimal {
        let jobRates = rates.filter { $0.jobID == jobID }
        if let effective = jobRates
            .filter({ $0.effectiveFrom <= date && ($0.effectiveTo == nil || $0.effectiveTo! > date) })
            .max(by: { $0.effectiveFrom < $1.effectiveFrom }) {
            return effective.hourlyAmount
        }
        if let latestPrior = jobRates
            .filter({ $0.effectiveFrom <= date })
            .max(by: { $0.effectiveFrom < $1.effectiveFrom }) {
            return latestPrior.hourlyAmount
        }
        return jobRates.min(by: { $0.effectiveFrom < $1.effectiveFrom })?.hourlyAmount ?? 0
    }

    static func premiumSpecs(for jobID: UUID, on date: Date, rules: [PremiumRule]) -> [PremiumSpec] {
        rules.filter { $0.jobID == jobID && $0.enabled && $0.effectiveFrom <= date && ($0.effectiveTo == nil || $0.effectiveTo! > date) }.map {
            PremiumSpec(
                id: $0.id, name: $0.name, startMinutesFromMidnight: $0.startMinutesFromMidnight,
                endMinutesFromMidnight: $0.endMinutesFromMidnight,
                weekdays: Set($0.weekdaysCSV.split(separator: ",").compactMap { Int($0) }),
                specificDate: $0.specificDate, percentage: $0.percentage,
                fixedHourlyAmount: $0.fixedHourlyAmount, fixedShiftAmount: $0.fixedShiftAmount,
                stackable: $0.stackable, priority: $0.priority,
                holidaysOnly: $0.kind == .holiday
            )
        }
    }

    static func breaks(for shiftID: UUID, actual: Bool, all: [ShiftBreak]) -> [BreakInterval] {
        all.filter { $0.shiftID == shiftID && $0.isActual == actual }.map { BreakInterval(start: $0.start, end: $0.end) }
    }

    /// Same as `breaks(for:actual:all:)`, using breaks already grouped with `breaksByShift(_:)`.
    static func breaks(for shiftID: UUID, actual: Bool, in breaksByShift: [UUID: [ShiftBreak]]) -> [BreakInterval] {
        (breaksByShift[shiftID] ?? []).filter { $0.isActual == actual }.map { BreakInterval(start: $0.start, end: $0.end) }
    }

    /// Groups breaks by shift once, so per-shift lookups don't scan every break for every shift.
    static func breaksByShift(_ all: [ShiftBreak]) -> [UUID: [ShiftBreak]] {
        Dictionary(grouping: all, by: \.shiftID)
    }

    /// The time a shift counts towards work-hour limits.
    ///
    /// Limits such as the 28-hour rule apply to hours actually worked, so once the actual times
    /// are confirmed they (and the actual breaks) are used instead of the plan. Cancelled and
    /// absent shifts count for nothing and don't block other shifts.
    /// Vacation periods as whole days, as the weekly-limit checks use them.
    static func vacationLimits(_ periods: [VacationPeriod], calendar: Calendar = .current) -> [VacationLimitInterval] {
        periods.compactMap { period in
            let start = calendar.startOfDay(for: period.startDate)
            let endDay = calendar.startOfDay(for: period.endDate)
            guard let end = calendar.date(byAdding: .day, value: 1, to: endDay), end > start else { return nil }
            return VacationLimitInterval(
                id: period.id,
                interval: DateInterval(start: start, end: end),
                allowedMinutesPerSevenDays: period.allowedMinutesPerSevenDays
            )
        }
    }

    static func workInterval(for shift: Shift, breaksByShift: [UUID: [ShiftBreak]]) -> ShiftInterval {
        let useActual = shift.actualConfirmed && shift.actualStart != nil && shift.actualEnd != nil
        let start = useActual ? shift.actualStart! : shift.scheduledStart
        let end = useActual ? shift.actualEnd! : shift.scheduledEnd
        let relevant = (breaksByShift[shift.id] ?? []).filter { $0.isActual == useActual }
        return ShiftInterval(
            id: shift.id,
            jobID: shift.jobID,
            start: start,
            end: end,
            breakMinutes: relevant.reduce(0) { $0 + max(0, Int($1.end.timeIntervalSince($1.start) / 60)) },
            breaks: relevant.map { BreakInterval(start: $0.start, end: $0.end) },
            isCancelled: shift.isDeleted || shift.status == .cancelled || shift.status == .absent
        )
    }
}

/// Built-in premium rules are stored under fixed English names so they can be found again when a
/// job is edited; these are their names as shown to the user.
enum PremiumRuleNames {
    static let deepNight = "Deep Night 22:00–05:00"
    /// Korea's night work premium (야간근로 가산, 22:00–06:00, 50%).
    static let koreanNight = "Night 22:00–06:00"
    static let holiday = "Holiday"

    /// Every built-in night premium, whichever region created it.
    static let nightPremiums: Set<String> = [deepNight, koreanNight]

    static func display(_ name: String, locale: Locale) -> String {
        switch name {
        case deepNight: AppLocalization.string("premium.deepNight", defaultValue: "Late night 22:00–05:00", locale: locale)
        case koreanNight: AppLocalization.string("premium.night.kr", defaultValue: "Night work 22:00–06:00 (50%)", locale: locale)
        case holiday: AppLocalization.string("premium.holiday", defaultValue: "Public holiday", locale: locale)
        default: name
        }
    }
}
