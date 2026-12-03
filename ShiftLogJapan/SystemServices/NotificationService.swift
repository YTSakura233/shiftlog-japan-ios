import Foundation
import UserNotifications

protocol NotificationProviding: Sendable {
    func requestAuthorization() async -> Bool
    func scheduleShiftReminder(shiftID: UUID, start: Date, isCancelled: Bool, jobName: String, minutesBefore: Int, locale: Locale) async
    func scheduleShiftEndConfirmation(shiftID: UUID, end: Date, isCancelled: Bool, jobName: String, enabled: Bool, locale: Locale) async
    func schedulePayReminder(jobID: UUID, payDate: Date, jobName: String, daysBefore: Int, enabled: Bool, locale: Locale) async
    func cancelShiftReminder(shiftID: UUID) async
    func cancelPayReminder(jobID: UUID) async
    func scheduleCredentialReminders(reminderID: UUID, dueDate: Date, daysBefore: [Int], title: String, enabled: Bool, locale: Locale) async
    func cancelCredentialReminders(reminderID: UUID) async
    func cancelShiftReminders(except keep: Set<UUID>) async
}

final class NotificationService: NotificationProviding, @unchecked Sendable {
    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()
    private init() {}

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func scheduleShiftReminder(shiftID: UUID, start: Date, isCancelled: Bool, jobName: String, minutesBefore: Int, locale: Locale) async {
        center.removePendingNotificationRequests(withIdentifiers: [legacyShiftIdentifier(shiftID), shiftStartIdentifier(shiftID)])
        guard start > Date(), !isCancelled else { return }
        let content = makeContent(NotificationContentBuilder.shiftStart(jobName: jobName, start: start, locale: locale))
        let fireDate = start.addingTimeInterval(Double(-minutesBefore * 60))
        guard fireDate > Date() else { return }
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let request = UNNotificationRequest(identifier: shiftStartIdentifier(shiftID), content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
        try? await center.add(request)
    }

    func scheduleShiftEndConfirmation(shiftID: UUID, end: Date, isCancelled: Bool, jobName: String, enabled: Bool, locale: Locale) async {
        center.removePendingNotificationRequests(withIdentifiers: [shiftEndIdentifier(shiftID)])
        guard enabled, !isCancelled, end > Date() else { return }
        let content = makeContent(NotificationContentBuilder.shiftEnd(jobName: jobName, locale: locale))
        content.userInfo = [
            NotificationRouteParser.routeKey: NotificationRouteParser.shiftEndConfirmation,
            NotificationRouteParser.shiftIDKey: shiftID.uuidString
        ]
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: end)
        let request = UNNotificationRequest(identifier: shiftEndIdentifier(shiftID), content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
        try? await center.add(request)
    }

    func schedulePayReminder(jobID: UUID, payDate: Date, jobName: String, daysBefore: Int, enabled: Bool, locale: Locale) async {
        await cancelPayReminder(jobID: jobID)
        guard enabled else { return }
        let fireDate = Calendar.current.date(byAdding: .day, value: -max(0, daysBefore), to: payDate) ?? payDate
        guard fireDate > Date() else { return }
        let content = makeContent(NotificationContentBuilder.payday(jobName: jobName, payDate: payDate, locale: locale))
        let components = Calendar.current.dateComponents([.year, .month, .day], from: fireDate)
        let request = UNNotificationRequest(identifier: payIdentifier(jobID), content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
        try? await center.add(request)
    }

    func cancelShiftReminder(shiftID: UUID) async {
        center.removePendingNotificationRequests(withIdentifiers: [legacyShiftIdentifier(shiftID), shiftStartIdentifier(shiftID), shiftEndIdentifier(shiftID)])
    }

    func cancelPayReminder(jobID: UUID) async {
        center.removePendingNotificationRequests(withIdentifiers: [payIdentifier(jobID)])
    }

    func scheduleCredentialReminders(reminderID: UUID, dueDate: Date, daysBefore: [Int], title: String, enabled: Bool, locale: Locale) async {
        await cancelCredentialReminders(reminderID: reminderID)
        guard enabled else { return }
        for item in CredentialScheduleBuilder.futureFireDates(dueDate: dueDate, reminderDays: daysBefore) {
            let content = makeContent(NotificationContentBuilder.credential(title: title, daysBefore: item.daysBefore, locale: locale))
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            let request = UNNotificationRequest(identifier: credentialIdentifier(reminderID, item.daysBefore), content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            try? await center.add(request)
        }
    }

    /// Shows a notification straight away (a one-second trigger, the shortest iOS allows).
    func postNow(identifier: String, text: NotificationText) async {
        let request = UNNotificationRequest(
            identifier: identifier,
            content: makeContent(text),
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )
        try? await center.add(request)
    }

    /// Removes every pending reminder this app scheduled. Used before re-scheduling from scratch
    /// (restore, delete all) so reminders for records that no longer exist don't linger.
    func removeAllPending() {
        center.removeAllPendingNotificationRequests()
    }

    /// Withdraws every pending shift reminder (start, end and the legacy identifier) whose shift
    /// is not in `keep`.
    func cancelShiftReminders(except keep: Set<UUID>) async {
        let identifiers = await center.pendingNotificationRequests().map(\.identifier).filter { identifier in
            guard identifier.hasPrefix("shift."), let id = UUID(uuidString: String(identifier.suffix(36))) else { return false }
            return !keep.contains(id)
        }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func cancelCredentialReminders(reminderID: UUID) async {
        let prefix = "credential.\(reminderID.uuidString)."
        let identifiers = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func makeContent(_ text: NotificationText) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        return content
    }

    private func legacyShiftIdentifier(_ id: UUID) -> String { "shift.\(id.uuidString)" }
    private func shiftStartIdentifier(_ id: UUID) -> String { "shift.start.\(id.uuidString)" }
    private func shiftEndIdentifier(_ id: UUID) -> String { "shift.end.\(id.uuidString)" }
    private func payIdentifier(_ id: UUID) -> String { "pay.\(id.uuidString)" }
    private func credentialIdentifier(_ id: UUID, _ days: Int) -> String { "credential.\(id.uuidString).\(days)" }
}

struct NotificationText: Equatable, Sendable {
    let title: String
    let body: String
}

/// Builds notification text in the app's own language (chosen in Settings), not the system language,
/// so notifications match the rest of the app. Notification text is fixed when scheduled, which is why
/// `NotificationRescheduler` re-schedules pending reminders after the language changes.
enum NotificationContentBuilder {
    static func shiftStart(jobName: String, start: Date, locale: Locale, timeZone: TimeZone = .current) -> NotificationText {
        var style = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        style.timeZone = timeZone
        let time = start.formatted(style)
        return NotificationText(
            title: text("notification.shift.title", "Shift soon", locale),
            body: format("notification.shift.body", "Your %@ shift starts at %@.", locale, jobName, time)
        )
    }

    static func shiftEnd(jobName: String, locale: Locale) -> NotificationText {
        NotificationText(
            title: text("notification.shiftEnd.title", "Confirm your shift", locale),
            body: format("notification.shiftEnd.body", "Your %@ shift has ended. Confirm the actual time and breaks.", locale, jobName)
        )
    }

    static func payday(jobName: String, payDate: Date, locale: Locale, timeZone: TimeZone = .current) -> NotificationText {
        var style = Date.FormatStyle.dateTime.year().month().day().locale(locale)
        style.timeZone = timeZone
        let date = payDate.formatted(style)
        return NotificationText(
            title: text("notification.pay.title", "Payday reminder", locale),
            body: format("notification.pay.body", "%@ is scheduled to pay on %@.", locale, jobName, date)
        )
    }

    static func credential(title: String, daysBefore: Int, locale: Locale) -> NotificationText {
        let template = text("notification.credential.body", "%@ expires or needs review in %d days.", locale)
        return NotificationText(
            title: text("notification.credential.title", "Document and permit reminder", locale),
            body: String(format: template, locale: locale, title, daysBefore)
        )
    }

    static func workLimit(_ alert: WorkLimitAlert, locale: Locale) -> NotificationText {
        let hours = DurationFormatter.string(minutes: alert.minutes)
        let limit = DurationFormatter.string(minutes: alert.limitMinutes)
        let weekKey = alert.isNextWeek ? "notification.limit.nextWeek" : "notification.limit.thisWeek"
        let week = text(weekKey, alert.isNextWeek ? "Next week" : "This week", locale)
        let title = alert.level == .exceeded
            ? text("notification.limit.exceeded.title", "Over your weekly hours", locale)
            : text("notification.limit.approaching.title", "Close to your weekly hours", locale)
        return NotificationText(
            title: title,
            body: format("notification.limit.body", "%@: %@ scheduled of %@.", locale, week, hours, limit)
        )
    }

    private static func text(_ key: String, _ fallback: String, _ locale: Locale) -> String {
        AppLocalization.string(key, defaultValue: fallback, locale: locale)
    }

    private static func format(_ key: String, _ fallback: String, _ locale: Locale, _ arguments: CVarArg...) -> String {
        String(format: text(key, fallback, locale), locale: locale, arguments: arguments)
    }
}
