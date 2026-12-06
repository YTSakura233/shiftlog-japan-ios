import Foundation

/// Korea's weekly holiday allowance (주휴수당, 근로기준법 제55조 and 시행령 제30조): an employee who
/// is scheduled for 15 hours or more in a week and works every scheduled day is paid for the
/// weekly holiday as well, one day's wage in proportion to the week: hours ÷ 40 × 8 × hourly wage,
/// at most 8 hours' pay. It applies at workplaces of every size.
///
/// The app doesn't know the contracted hours (소정근로시간) or whether every scheduled day was
/// worked, so it estimates from the shifts: regular hours only (extended, rest-day and holiday
/// work don't count), absent shifts excluded. It is shown next to the totals, never added to them.
enum WeeklyHolidayAllowance {
    static let thresholdMinutes = 15 * 60
    static let fullWeekMinutes = 40 * 60
    static let fullDayMinutes = 8 * 60

    struct Week: Equatable, Sendable {
        let jobID: UUID
        let weekStart: Date
        /// Regular minutes the estimate is based on.
        let minutes: Int
        let hourlyRate: Decimal
        let amount: Decimal
    }

    /// The allowance for a week of `minutes` regular work, or zero below 15 hours.
    static func amount(minutes: Int, hourlyRate: Decimal, fractionDigits: Int = 0) -> Decimal {
        guard minutes >= thresholdMinutes, hourlyRate > 0 else { return 0 }
        let paidMinutes = Decimal(min(minutes, fullWeekMinutes)) * Decimal(fullDayMinutes) / Decimal(fullWeekMinutes)
        return CalculationEngine.roundMoney(paidMinutes * hourlyRate / 60, unit: 1, fractionDigits: fractionDigits)
    }

    /// Minutes of a calculated shift that count as regular (소정) work.
    static func regularMinutes(_ calculation: WageCalculation) -> Int {
        max(0, calculation.effectiveMinutes - calculation.overtimeMinutes - calculation.restDayMinutes - calculation.holidayMinutes)
    }

    /// Weeks per job that earn the allowance, from shifts already calculated, keeping the weeks
    /// whose last day falls in `interval` (a month shows the weeks that end in it).
    static func weeks(
        from rows: [(Shift, WageCalculation)],
        rates: [WageRate],
        interval: DateInterval,
        source: TimeSource = .scheduled,
        fractionDigits: Int,
        calendar: Calendar
    ) -> [Week] {
        struct Key: Hashable { let job: UUID; let week: Date }
        var minutes: [Key: Int] = [:]
        var lastStart: [Key: Date] = [:]
        for (shift, calculation) in rows where shift.status != .absent {
            let start = source == .actual ? (shift.actualStart ?? shift.scheduledStart) : shift.scheduledStart
            guard let week = calendar.dateInterval(of: .weekOfYear, for: start)?.start else { continue }
            let key = Key(job: shift.jobID, week: week)
            minutes[key, default: 0] += regularMinutes(calculation)
            lastStart[key] = max(lastStart[key] ?? start, start)
        }
        return minutes.compactMap { key, total -> Week? in
            guard let lastDay = calendar.date(byAdding: .day, value: 6, to: key.week),
                  lastDay >= interval.start, lastDay < interval.end else { return nil }
            let rate = ModelAdapters.wageRate(for: key.job, on: lastStart[key] ?? key.week, rates: rates)
            let value = amount(minutes: total, hourlyRate: rate, fractionDigits: fractionDigits)
            guard value > 0 else { return nil }
            return Week(jobID: key.job, weekStart: key.week, minutes: total, hourlyRate: rate, amount: value)
        }
        .sorted { ($0.weekStart, $0.jobID.uuidString) < ($1.weekStart, $1.jobID.uuidString) }
    }
}

extension WageBatch {
    /// The weekly holiday allowance for the weeks that end in `interval`, calculated over whole
    /// weeks so a week that starts in the previous month counts in full.
    static func weeklyHolidayAllowances(
        _ data: Data,
        interval: DateInterval,
        source: TimeSource,
        jobID: UUID? = nil,
        calendar baseCalendar: Calendar = .current
    ) -> [WeeklyHolidayAllowance.Week] {
        var calendar = baseCalendar
        calendar.firstWeekday = min(7, max(1, data.weekStartDay))
        let first = calendar.dateInterval(of: .weekOfYear, for: interval.start)?.start ?? interval.start
        let lastInstant = interval.end.addingTimeInterval(-1)
        let last = calendar.dateInterval(of: .weekOfYear, for: lastInstant)?.end ?? interval.end
        let rows = calculate(data, interval: DateInterval(start: first, end: max(last, first)), source: source, jobID: jobID, calendar: calendar)
        return WeeklyHolidayAllowance.weeks(
            from: rows, rates: data.rates, interval: interval, source: source,
            fractionDigits: data.currencyFractionDigits, calendar: calendar
        )
    }
}
