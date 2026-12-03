import Foundation
import SwiftData

/// One "you're close to your weekly limit" notification to send.
struct WorkLimitAlert: Equatable, Sendable {
    let weekStart: Date
    let level: RiskLevel
    let minutes: Int
    let limitMinutes: Int
    let isNextWeek: Bool
}

/// Decides when to warn that this week's or next week's hours reach the caution or warning level.
///
/// Each week warns at most once per level, so editing shifts back and forth doesn't repeat the
/// same notification; reaching a higher level warns again. The in-app alert on save already covers
/// the moment of editing, so this runs when the app goes to the background (and after hours change
/// from a shortcut), to remind about weeks that are close to the limit.
enum WorkLimitAlertPlanner {
    static func alerts(
        shifts: [ShiftInterval],
        limitMinutes: Int,
        cautionMinutes: Int,
        warningMinutes: Int,
        weekStartDay: Int,
        alreadySent: [String: Int],
        now: Date,
        calendar baseCalendar: Calendar = .current
    ) -> [WorkLimitAlert] {
        var calendar = baseCalendar
        calendar.firstWeekday = min(7, max(1, weekStartDay))
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now),
              let nextWeek = calendar.dateInterval(of: .weekOfYear, for: thisWeek.end) else { return [] }
        return [(thisWeek, false), (nextWeek, true)].compactMap { week, isNext in
            let risk = WorkLimitEngine.weeklyRisk(
                containing: week.start, shifts: shifts, limitMinutes: limitMinutes,
                cautionMinutes: cautionMinutes, warningMinutes: warningMinutes,
                weekStartDay: calendar.firstWeekday, calendar: calendar
            )
            guard risk.level >= .caution,
                  risk.level.rawValue > (alreadySent[key(for: week.start)] ?? RiskLevel.safe.rawValue) else { return nil }
            return WorkLimitAlert(weekStart: week.start, level: risk.level, minutes: risk.minutes, limitMinutes: risk.limitMinutes, isNextWeek: isNext)
        }
    }

    static func key(for weekStart: Date) -> String {
        String(Int(weekStart.timeIntervalSince1970))
    }
}

@MainActor
enum WorkLimitAlerts {
    private static let storageKey = "workLimit.alertedLevels.v1"

    /// Checks the stored shifts and posts any alert that is due.
    static func evaluate(from context: ModelContext, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard let settings = (try? context.fetch(FetchDescriptor<UserSettings>()))?.first,
              settings.workLimitEnabled else { return }
        let shifts = (try? context.fetch(FetchDescriptor<Shift>())) ?? []
        let breaks = (try? context.fetch(FetchDescriptor<ShiftBreak>())) ?? []
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        let intervals = shifts
            .filter { !$0.isDeleted && $0.status != .cancelled && $0.status != .absent }
            .map { ModelAdapters.workInterval(for: $0, breaksByShift: breaksByShift) }
        var sent = (defaults.dictionary(forKey: storageKey) as? [String: Int]) ?? [:]
        let alerts = WorkLimitAlertPlanner.alerts(
            shifts: intervals,
            limitMinutes: settings.weeklyLimitMinutes,
            cautionMinutes: settings.cautionMinutes,
            warningMinutes: settings.warningMinutes,
            weekStartDay: settings.weekStartDay,
            alreadySent: sent,
            now: now
        )
        let locale = Locale(identifier: settings.localeCode)
        for alert in alerts {
            sent[WorkLimitAlertPlanner.key(for: alert.weekStart)] = alert.level.rawValue
            let text = NotificationContentBuilder.workLimit(alert, locale: locale)
            let identifier = "limit.\(WorkLimitAlertPlanner.key(for: alert.weekStart))"
            Task { await NotificationService.shared.postNow(identifier: identifier, text: text) }
        }
        // Forget weeks that are over, so the record stays small.
        let cutoff = now.addingTimeInterval(-14 * 86_400).timeIntervalSince1970
        sent = sent.filter { (Double($0.key) ?? 0) >= cutoff }
        defaults.set(sent, forKey: storageKey)
    }
}
