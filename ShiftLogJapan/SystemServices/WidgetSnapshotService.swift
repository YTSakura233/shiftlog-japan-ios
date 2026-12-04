import Foundation
import WidgetKit

struct SharedWidgetShift: Codable, Equatable, Sendable {
    let jobName: String
    let start: Date
    let end: Date
    let colorHex: String
    let effectiveMinutes: Int
}

/// Weekly total computed with the same rules as the calendar home summary:
/// the user's week start day, and shifts crossing a week boundary clipped to it.
struct SharedWidgetWeekTotal: Codable, Equatable, Sendable {
    let start: Date
    let end: Date
    let minutes: Int
    let shiftCount: Int
}

/// Hours for one day inside a vacation period: the home screen then shows the busiest rolling
/// seven days instead of the calendar week, and the widget does the same.
struct SharedWidgetDayTotal: Codable, Equatable, Sendable {
    let start: Date
    let end: Date
    let minutes: Int
}

struct SharedWidgetSnapshot: Codable, Equatable, Sendable {
    static let storageKey = "shiftlog.widget.snapshot.v1"

    let generatedAt: Date
    let localeCode: String
    let scheduledShifts: [SharedWidgetShift]
    /// Optional so snapshots written by older builds still decode.
    var weeklyTotals: [SharedWidgetWeekTotal]? = nil
    var vacationDays: [SharedWidgetDayTotal]? = nil
}

@MainActor
enum WidgetSnapshotService {
    static func update(
        jobs: [Job],
        shifts: [Shift],
        breaks: [ShiftBreak],
        localeCode: String,
        weekStartDay: Int,
        vacations: [VacationLimitInterval] = [],
        limits: (limit: Int, caution: Int, warning: Int) = (28 * 60, 24 * 60, 26 * 60),
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let lowerBound = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let upperBound = calendar.date(byAdding: .day, value: 60, to: now) ?? now
        // Worked shifts aren't "next"; they still count in the precomputed weekly totals.
        let visibleShifts = shifts.filter {
            !$0.isDeleted && $0.status != .cancelled && $0.status != .absent && $0.status != .completed
                && $0.scheduledEnd > lowerBound && $0.scheduledStart < upperBound
        }
        let jobsByID = Dictionary(uniqueKeysWithValues: jobs.map { ($0.id, $0) })
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        let scheduledShifts = visibleShifts
            .sorted { $0.scheduledStart < $1.scheduledStart }
            .compactMap { shift -> SharedWidgetShift? in
                guard let job = jobsByID[shift.jobID] else { return nil }
                let intervals = ModelAdapters.breaks(for: shift.id, actual: false, in: breaksByShift)
                let minutes = (try? CalculationEngine.effectiveMinutes(
                    start: shift.scheduledStart,
                    end: shift.scheduledEnd,
                    breaks: intervals
                )) ?? 0
                return SharedWidgetShift(
                    jobName: job.displayName,
                    start: shift.scheduledStart,
                    end: shift.scheduledEnd,
                    colorHex: job.colorHex,
                    effectiveMinutes: minutes
                )
            }
        let snapshot = SharedWidgetSnapshot(
            generatedAt: now,
            localeCode: localeCode,
            scheduledShifts: scheduledShifts,
            weeklyTotals: weeklyTotals(
                shifts: shifts,
                breaks: breaks,
                from: lowerBound,
                to: upperBound,
                weekStartDay: weekStartDay,
                calendar: calendar
            ),
            vacationDays: vacationDayTotals(
                shifts: shifts,
                breaks: breaks,
                vacations: vacations,
                limits: limits,
                from: now,
                days: 15,
                calendar: calendar
            )
        )

        guard let group = AppConfiguration.appGroupIdentifier,
              let defaults = UserDefaults(suiteName: group),
              let data = try? JSONEncoder().encode(snapshot),
              defaults.data(forKey: SharedWidgetSnapshot.storageKey) != data else { return }
        defaults.set(data, forKey: SharedWidgetSnapshot.storageKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "ShiftLogSummaryWidget")
    }

    /// Mirrors `CalendarDashboardView.weeklyRisk` (outside vacation periods): non-deleted,
    /// non-cancelled shifts, scheduled breaks, and minutes clipped to each week.
    static func weeklyTotals(
        shifts: [Shift],
        breaks: [ShiftBreak],
        from lowerBound: Date,
        to upperBound: Date,
        weekStartDay: Int,
        calendar baseCalendar: Calendar = .current
    ) -> [SharedWidgetWeekTotal] {
        var calendar = baseCalendar
        calendar.firstWeekday = min(7, max(1, weekStartDay))
        guard lowerBound <= upperBound,
              var week = calendar.dateInterval(of: .weekOfYear, for: lowerBound) else { return [] }
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        let intervals = shifts
            .filter { !$0.isDeleted && $0.status != .cancelled && $0.status != .absent }
            .map { ModelAdapters.workInterval(for: $0, breaksByShift: breaksByShift) }
        var totals: [SharedWidgetWeekTotal] = []
        while week.start <= upperBound {
            let overlapping = intervals.filter { $0.start < week.end && $0.end > week.start }
            totals.append(SharedWidgetWeekTotal(
                start: week.start,
                end: week.end,
                minutes: overlapping.reduce(0) { $0 + $1.effectiveMinutes(overlapping: week) },
                shiftCount: overlapping.count
            ))
            guard let next = calendar.dateInterval(of: .weekOfYear, for: week.end), next.start > week.start else { break }
            week = next
        }
        return totals
    }

    /// For each day from `from` on that falls in a vacation period, the hours the home screen shows
    /// for it (`WorkLimitEngine.vacationRollingSevenDayRisk`). Nil when no day is affected.
    static func vacationDayTotals(
        shifts: [Shift],
        breaks: [ShiftBreak],
        vacations: [VacationLimitInterval],
        limits: (limit: Int, caution: Int, warning: Int),
        from: Date,
        days: Int,
        calendar: Calendar = .current
    ) -> [SharedWidgetDayTotal]? {
        guard !vacations.isEmpty else { return nil }
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        let intervals = shifts
            .filter { !$0.isDeleted && $0.status != .cancelled }
            .map { ModelAdapters.workInterval(for: $0, breaksByShift: breaksByShift) }
        var result: [SharedWidgetDayTotal] = []
        var day = calendar.startOfDay(for: from)
        for _ in 0..<max(0, days) {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            if let risk = WorkLimitEngine.vacationRollingSevenDayRisk(
                containing: day, shifts: intervals, vacations: vacations,
                standardLimitMinutes: limits.limit, standardCautionMinutes: limits.caution,
                standardWarningMinutes: limits.warning, calendar: calendar
            ) {
                result.append(SharedWidgetDayTotal(start: day, end: next, minutes: risk.minutes))
            }
            day = next
        }
        return result.isEmpty ? nil : result
    }
}
