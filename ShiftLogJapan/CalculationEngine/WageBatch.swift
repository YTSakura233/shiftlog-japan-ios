import Foundation

/// Calculates pay for many shifts at once, in time order, so that premiums which depend on other
/// shifts come out right: statutory overtime needs to know how much of the workday's 8 hours and
/// the week's 40 hours earlier shifts for the same job already used.
///
/// The earnings screen, the monthly PDF, the day detail and the shift editor all go through here,
/// so they agree on every amount.
enum WageBatch {
    struct Data {
        var jobs: [Job]
        var shifts: [Shift]
        var breaks: [ShiftBreak]
        var rates: [WageRate]
        var premiumRules: [PremiumRule]
        var weekStartDay: Int
        var currencyFractionDigits: Int
        var locale: Locale
        /// Whose holidays and statutory premiums apply.
        var region: AppRegion = .japan
    }

    /// A shift as it is paid: the scheduled or the actual times.
    private struct Item {
        let shift: Shift
        let job: Job
        let start: Date
        let end: Date
        let breaks: [BreakInterval]
        /// Absent shifts may be shown in the plan but weren't worked, so they use up no hours.
        let countsTowardsLimits: Bool
    }

    private struct Totals {
        var day: [String: Int] = [:]
        var week: [String: Int] = [:]
        /// Rest-day and holiday minutes per workday.
        var holidayWork: [String: Int] = [:]
    }

    /// Every shift paid from `source` whose start falls in `interval`, oldest first. Shifts earlier
    /// in the same week and month are calculated too (but not returned), so overtime and the monthly
    /// transport rules are right at the start of a range.
    static func calculate(
        _ data: Data,
        interval: DateInterval,
        source: TimeSource,
        jobID: UUID? = nil,
        calendar baseCalendar: Calendar = .current
    ) -> [(Shift, WageCalculation)] {
        let calendar = workCalendar(baseCalendar, weekStartDay: data.weekStartDay)
        let items = paidItems(data, source: source, jobID: jobID, from: warmupStart(interval, calendar), to: interval.end)
        return run(items, data: data, interval: interval, calendar: calendar)
    }

    /// Every shift starting in `interval` as worked: actual times once confirmed, otherwise the plan,
    /// and nothing for absences. Used for the yearly income tracker.
    static func calculateWorked(
        _ data: Data,
        interval: DateInterval,
        calendar baseCalendar: Calendar = .current
    ) -> [(Shift, WageCalculation)] {
        let calendar = workCalendar(baseCalendar, weekStartDay: data.weekStartDay)
        let items = workedItems(data, jobID: nil, from: warmupStart(interval, calendar), to: interval.end)
        return run(items, data: data, interval: interval, calendar: calendar)
    }

    private static func warmupStart(_ interval: DateInterval, _ calendar: Calendar) -> Date {
        min(
            calendar.dateInterval(of: .weekOfYear, for: interval.start)?.start ?? interval.start,
            calendar.dateInterval(of: .month, for: interval.start)?.start ?? interval.start,
            calendar.startOfDay(for: interval.start)
        )
    }

    private static func run(_ items: [Item], data: Data, interval: DateInterval, calendar: Calendar) -> [(Shift, WageCalculation)] {
        var totals = Totals()
        var calculated: [(Item, WageCalculation)] = []
        for item in items {
            guard let calculation = calculate(item, data: data, totals: &totals, calendar: calendar) else { continue }
            calculated.append((item, calculation))
        }
        return applyingTransportRules(calculated, calendar: calendar)
            .filter { ModelAdapters.shiftBelongs(start: $0.0.start, to: interval) }
            .map { ($0.0.shift, $0.1) }
    }

    /// Monthly transport rules, applied per job and calendar month in time order:
    /// - a monthly cap on per-shift allowances: once the month's allowances reach the cap, later
    ///   shifts get only what is left of it;
    /// - a commuter pass: the job's monthly pass allowance is added once, to the month's first shift
    ///   (per-shift amounts are not used with a pass).
    static func applyingTransportRules<T>(_ rows: [(T, WageCalculation)], jobOf: (T) -> Job, startOf: (T) -> Date, calendar: Calendar) -> [(T, WageCalculation)] {
        var used: [String: Decimal] = [:]
        var passPaid = Set<String>()
        return rows.map { row, calculation in
            let job = jobOf(row)
            let month = calendar.dateInterval(of: .month, for: startOf(row))?.start ?? startOf(row)
            let key = "\(job.id.uuidString)|\(month.timeIntervalSinceReferenceDate)"
            var transport = calculation.transport
            switch job.transportKind {
            case .commuterPass:
                transport = passPaid.insert(key).inserted ? job.transportAmount : 0
            case .none, .perShift, .manual:
                if job.transportMonthlyCap > 0 {
                    let left = max(0, job.transportMonthlyCap - used[key, default: 0])
                    transport = min(transport, left)
                    used[key, default: 0] += transport
                }
            }
            guard transport != calculation.transport else { return (row, calculation) }
            return (row, calculation.replacingTransport(transport))
        }
    }

    private static func applyingTransportRules(_ rows: [(Item, WageCalculation)], calendar: Calendar) -> [(Item, WageCalculation)] {
        applyingTransportRules(rows, jobOf: { $0.job }, startOf: { $0.start }, calendar: calendar)
    }

    /// The statutory overtime context for a shift being edited: what the job's other shifts earlier
    /// in the same workday and week already counted. Each other shift uses its actual times once
    /// they're confirmed.
    static func overtimeContext(
        _ data: Data,
        job: Job,
        start: Date,
        excluding shiftID: UUID?,
        calendar baseCalendar: Calendar = .current
    ) -> StatutoryOvertimeContext? {
        guard job.statutoryOvertimeEnabled else { return nil }
        let calendar = workCalendar(baseCalendar, weekStartDay: data.weekStartDay)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: start)?.start ?? start
        let warmupStart = min(weekStart, calendar.startOfDay(for: start))
        let earlier = workedItems(data, jobID: job.id, from: warmupStart, to: start)
            .filter { $0.shift.id != shiftID }
        var totals = Totals()
        for item in earlier { _ = calculate(item, data: data, totals: &totals, calendar: calendar) }
        var context = baseContext(job, data: data)
        context.priorDayMinutes = totals.day[dayKey(job.id, start, calendar)] ?? 0
        context.priorWeekMinutes = totals.week[weekKey(job.id, start, calendar)] ?? 0
        context.priorHolidayWorkMinutes = totals.holidayWork[dayKey(job.id, start, calendar)] ?? 0
        return context
    }

    static func overtimeName(locale: Locale, region: AppRegion = .japan) -> String {
        switch region {
        case .japan: AppLocalization.string("premium.overtime", defaultValue: "Statutory overtime", locale: locale)
        case .chinaMainland: AppLocalization.string("premium.overtime.cn", defaultValue: "Extended hours (150%)", locale: locale)
        case .korea: AppLocalization.string("premium.overtime.kr", defaultValue: "Extended work (+50%)", locale: locale)
        }
    }

    static func restDayName(locale: Locale, region: AppRegion = .japan) -> String {
        switch region {
        case .japan: AppLocalization.string("premium.restDay", defaultValue: "Statutory rest day", locale: locale)
        case .chinaMainland: AppLocalization.string("premium.restDay.cn", defaultValue: "Rest day (200%)", locale: locale)
        case .korea: AppLocalization.string("premium.restDay.kr", defaultValue: "Weekly holiday work", locale: locale)
        }
    }

    static func holidayName(locale: Locale, region: AppRegion = .japan) -> String {
        switch region {
        case .korea: AppLocalization.string("premium.statutoryHoliday.kr", defaultValue: "Public holiday work", locale: locale)
        case .japan, .chinaMainland: AppLocalization.string("premium.statutoryHoliday.cn", defaultValue: "Statutory holiday (300%)", locale: locale)
        }
    }

    // MARK: - Internals

    private static func calculate(_ item: Item, data: Data, totals: inout Totals, calendar: Calendar) -> WageCalculation? {
        var overtime: StatutoryOvertimeContext?
        let day = dayKey(item.job.id, item.start, calendar)
        let week = weekKey(item.job.id, item.start, calendar)
        if item.job.statutoryOvertimeEnabled {
            var context = baseContext(item.job, data: data)
            context.priorDayMinutes = totals.day[day] ?? 0
            context.priorWeekMinutes = totals.week[week] ?? 0
            context.priorHolidayWorkMinutes = totals.holidayWork[day] ?? 0
            overtime = context
        }
        guard let result = try? CalculationEngine.calculate(
            start: item.start, end: item.end, breaks: item.breaks,
            hourlyRate: ModelAdapters.wageRate(for: item.job.id, on: item.start, rates: data.rates),
            premiums: ModelAdapters.premiumSpecs(for: item.job.id, on: item.start, rules: data.premiumRules),
            transport: item.shift.transportAmount, bonus: item.shift.bonusAmount, deduction: item.shift.deductionAmount,
            roundingInterval: item.job.roundingIntervalMinutes, roundingDirection: item.job.roundingDirection,
            wageRoundingUnit: item.job.wageRoundingUnit,
            currencyFractionDigits: data.currencyFractionDigits,
            overtime: item.countsTowardsLimits ? overtime : nil,
            region: data.region,
            calendar: calendar
        ) else { return nil }
        if item.countsTowardsLimits {
            totals.day[day, default: 0] += result.countedDayMinutes
            totals.week[week, default: 0] += result.countedWeekMinutes
            totals.holidayWork[day, default: 0] += result.restDayMinutes + result.holidayMinutes
        }
        return result
    }

    private static func baseContext(_ job: Job, data: Data) -> StatutoryOvertimeContext {
        StatutoryOvertimeContext(
            restWeekday: (1...7).contains(job.statutoryRestWeekday) ? job.statutoryRestWeekday : nil,
            overtimeName: overtimeName(locale: data.locale, region: data.region),
            restDayName: restDayName(locale: data.locale, region: data.region),
            rules: data.region.statutoryOvertimeRules,
            followsNationalCalendar: job.statutoryRestWeekday == StatutoryRestDay.nationalCalendar,
            holidayName: holidayName(locale: data.locale, region: data.region)
        )
    }

    /// Shifts paid from `source`, matching what the earnings screen has always included.
    private static func paidItems(_ data: Data, source: TimeSource, jobID: UUID?, from lower: Date, to upper: Date) -> [Item] {
        let jobsByID = Dictionary(data.jobs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let breaksByShift = ModelAdapters.breaksByShift(data.breaks)
        let useActual = source == .actual
        return data.shifts.compactMap { shift -> Item? in
            guard !shift.isDeleted, shift.status != .cancelled,
                  jobID == nil || shift.jobID == jobID,
                  shift.status != .absent || !useActual,
                  let job = jobsByID[shift.jobID],
                  !useActual || shift.actualConfirmed,
                  let start = useActual ? shift.actualStart : shift.scheduledStart,
                  let end = useActual ? shift.actualEnd : shift.scheduledEnd,
                  start >= lower, start < upper else { return nil }
            return Item(
                shift: shift, job: job, start: start, end: end,
                breaks: ModelAdapters.breaks(for: shift.id, actual: useActual, in: breaksByShift),
                countsTowardsLimits: shift.status != .absent
            )
        }
        .sorted { $0.start < $1.start }
    }

    /// Shifts as worked: actual times once confirmed, otherwise the plan; nothing for absences.
    private static func workedItems(_ data: Data, jobID: UUID?, from lower: Date, to upper: Date) -> [Item] {
        let jobsByID = Dictionary(data.jobs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let breaksByShift = ModelAdapters.breaksByShift(data.breaks)
        return data.shifts.compactMap { shift -> Item? in
            guard !shift.isDeleted, shift.status != .cancelled, shift.status != .absent,
                  jobID == nil || shift.jobID == jobID,
                  let job = jobsByID[shift.jobID] else { return nil }
            let useActual = shift.actualConfirmed && shift.actualStart != nil && shift.actualEnd != nil
            let start = useActual ? shift.actualStart! : shift.scheduledStart
            let end = useActual ? shift.actualEnd! : shift.scheduledEnd
            guard start >= lower, start < upper else { return nil }
            return Item(
                shift: shift, job: job, start: start, end: end,
                breaks: ModelAdapters.breaks(for: shift.id, actual: useActual, in: breaksByShift),
                countsTowardsLimits: true
            )
        }
        .sorted { $0.start < $1.start }
    }

    private static func workCalendar(_ base: Calendar, weekStartDay: Int) -> Calendar {
        var calendar = base
        calendar.firstWeekday = min(7, max(1, weekStartDay))
        return calendar
    }

    private static func dayKey(_ jobID: UUID, _ date: Date, _ calendar: Calendar) -> String {
        "\(jobID.uuidString)|\(calendar.startOfDay(for: date).timeIntervalSinceReferenceDate)"
    }

    private static func weekKey(_ jobID: UUID, _ date: Date, _ calendar: Calendar) -> String {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        return "\(jobID.uuidString)|\(start.timeIntervalSinceReferenceDate)"
    }
}
