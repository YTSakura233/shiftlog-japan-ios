import Foundation
import SwiftData

/// Schedules (or re-schedules) local notifications from the stored data.
///
/// Notification text is fixed when a notification is scheduled, so after the in-app language changes
/// every pending reminder is scheduled again to pick up the new language.
@MainActor
enum NotificationRescheduler {
    static func rescheduleAll(
        jobs: [Job],
        shifts: [Shift],
        credentialReminders: [CredentialReminder],
        locale: Locale,
        now: Date = Date()
    ) {
        let jobsByID = Dictionary(jobs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for shift in shifts where !shift.isDeleted && shift.scheduledEnd > now {
            guard let job = jobsByID[shift.jobID] else { continue }
            scheduleShift(shift, job: job, locale: locale)
        }
        for job in jobs {
            schedulePayReminder(for: job, locale: locale, now: now)
        }
        for reminder in credentialReminders {
            scheduleCredentialReminder(reminder, locale: locale)
        }
    }

    /// Clears every pending reminder and schedules again from what is stored now. Used after the
    /// stored data is replaced wholesale (restore from backup, delete all), so no reminder survives
    /// for a record that is gone. Reads the store directly because `@Query` results update later.
    static func replaceAll(from context: ModelContext, now: Date = Date()) {
        NotificationService.shared.removeAllPending()
        let settings = (try? context.fetch(FetchDescriptor<UserSettings>()))?.first
        rescheduleAll(
            jobs: (try? context.fetch(FetchDescriptor<Job>())) ?? [],
            shifts: (try? context.fetch(FetchDescriptor<Shift>())) ?? [],
            credentialReminders: (try? context.fetch(FetchDescriptor<CredentialReminder>())) ?? [],
            locale: Locale(identifier: settings?.localeCode ?? AppLanguage.preferred().rawValue),
            now: now
        )
    }

    static func scheduleShift(_ shift: Shift, job: Job, locale: Locale) {
        let shiftID = shift.id
        let start = shift.scheduledStart
        let end = shift.scheduledEnd
        let isCancelled = shift.status == .cancelled
        let jobName = job.displayName
        let minutesBefore = job.shiftReminderMinutes
        let endReminderEnabled = job.shiftEndReminderEnabled
        Task {
            await NotificationService.shared.scheduleShiftReminder(
                shiftID: shiftID, start: start, isCancelled: isCancelled,
                jobName: jobName, minutesBefore: minutesBefore, locale: locale
            )
            await NotificationService.shared.scheduleShiftEndConfirmation(
                shiftID: shiftID, end: end, isCancelled: isCancelled,
                jobName: jobName, enabled: endReminderEnabled, locale: locale
            )
        }
    }

    static func schedulePayReminder(for job: Job, locale: Locale, now: Date = Date()) {
        let jobID = job.id
        let jobName = job.displayName
        let daysBefore = job.payReminderDaysBefore
        let enabled = job.payReminderEnabled
        let payDate = nextPayDate(for: job, after: now)
        Task {
            await NotificationService.shared.schedulePayReminder(
                jobID: jobID, payDate: payDate, jobName: jobName,
                daysBefore: daysBefore, enabled: enabled, locale: locale
            )
        }
    }

    static func scheduleCredentialReminder(_ reminder: CredentialReminder, locale: Locale) {
        let reminderID = reminder.id
        let dueDate = reminder.dueDate
        let days = reminder.reminderDays
        let title = reminder.type.localizedTitle(locale: locale)
        let enabled = reminder.enabled
        Task {
            await NotificationService.shared.scheduleCredentialReminders(
                reminderID: reminderID, dueDate: dueDate, daysBefore: days,
                title: title, enabled: enabled, locale: locale
            )
        }
    }

    /// The pay date of the current pay period, or of the next one when that date has passed.
    static func nextPayDate(for job: Job, after now: Date) -> Date {
        var period = PayPeriodEngine.period(
            containing: now, kind: job.payPeriodKind,
            closingDay: job.payClosingDay, payDay: job.payDay,
            weekStartDay: job.payWeekStartDay, anchor: job.payPeriodAnchor,
            payWeekday: job.payWeekday
        )
        if period.payDate <= now {
            period = PayPeriodEngine.period(
                containing: period.end.addingTimeInterval(1), kind: job.payPeriodKind,
                closingDay: job.payClosingDay, payDay: job.payDay,
                weekStartDay: job.payWeekStartDay, anchor: job.payPeriodAnchor,
                payWeekday: job.payWeekday
            )
        }
        return period.payDate
    }
}
