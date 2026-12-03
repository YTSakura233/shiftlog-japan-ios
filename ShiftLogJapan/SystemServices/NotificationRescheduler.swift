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
        // Pay and document reminders are scheduled first and always fit; shift reminders get the
        // slots that are left, nearest first. iOS keeps only the 64 soonest pending requests and
        // silently drops the rest, which used to drop far-off residence card or visa reminders.
        for job in jobs {
            schedulePayReminder(for: job, locale: locale, now: now)
        }
        for reminder in credentialReminders {
            scheduleCredentialReminder(reminder, locale: locale)
        }
        let reserved = NotificationBudget.reservedSlots(jobs: jobs, credentialReminders: credentialReminders, now: now)
        let planned = NotificationBudget.shiftsToSchedule(shifts, reservedSlots: reserved, now: now)
        let plannedIDs = Set(planned.map(\.id))
        Task {
            // Shift reminders outside the window or over the budget are withdrawn; they come back
            // as the window moves (the app plans again whenever it becomes active).
            await NotificationService.shared.cancelShiftReminders(except: plannedIDs)
        }
        for shift in planned {
            guard let job = jobsByID[shift.jobID] else { continue }
            scheduleShift(shift, job: job, locale: locale)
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

    /// Schedules one shift's reminders after it is saved. A shift beyond the planning window gets
    /// none for now; it is picked up when the window reaches it.
    static func scheduleShift(_ shift: Shift, job: Job, locale: Locale, now: Date = Date()) {
        guard NotificationBudget.isInWindow(shift, now: now) else {
            let shiftID = shift.id
            Task { await NotificationService.shared.cancelShiftReminder(shiftID: shiftID) }
            return
        }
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

/// How the 64 pending local notifications iOS allows are shared out.
enum NotificationBudget {
    /// iOS keeps at most this many pending requests per app.
    static let systemLimit = 64
    /// Kept free so a reminder scheduled between two planning passes still fits.
    static let headroom = 4
    /// Shift reminders are planned this far ahead; further shifts get theirs as the window moves.
    static let shiftWindowDays = 14
    /// A start reminder and an end confirmation.
    static let slotsPerShift = 2

    static func isInWindow(_ shift: Shift, now: Date, calendar: Calendar = .current) -> Bool {
        guard !shift.isDeleted, shift.status != .cancelled, shift.scheduledEnd > now,
              let limit = calendar.date(byAdding: .day, value: shiftWindowDays, to: now) else { return false }
        return shift.scheduledStart < limit
    }

    /// Slots taken by pay-day reminders (one per job) and document reminders (one per reminder day
    /// that is still ahead).
    static func reservedSlots(jobs: [Job], credentialReminders: [CredentialReminder], now: Date, calendar: Calendar = .current) -> Int {
        let pay = jobs.filter(\.payReminderEnabled).count
        let credentials = credentialReminders.filter(\.enabled).reduce(0) { total, reminder in
            total + CredentialScheduleBuilder.futureFireDates(
                dueDate: reminder.dueDate, reminderDays: reminder.reminderDays, now: now, calendar: calendar
            ).count
        }
        return pay + credentials
    }

    /// The upcoming shifts whose reminders fit in what is left, soonest first.
    static func shiftsToSchedule(_ shifts: [Shift], reservedSlots: Int, now: Date, calendar: Calendar = .current) -> [Shift] {
        let available = max(0, systemLimit - headroom - reservedSlots)
        let capacity = available / slotsPerShift
        return Array(
            shifts.filter { isInWindow($0, now: now, calendar: calendar) }
                .sorted { $0.scheduledStart < $1.scheduledStart }
                .prefix(capacity)
        )
    }
}
