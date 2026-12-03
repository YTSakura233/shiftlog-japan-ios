import Foundation
import SwiftData
import ActivityKit

/// One-tap clock in and out. Clocking in records the actual start on the shift that is on now (or
/// about to start), or on a new shift for the most recently used job when nothing is planned.
/// Clocking out records the actual end, confirms the actual record and marks the shift completed.
///
/// A shift counts as "clocked in" while it has an actual start but no actual end; the shift editor
/// never stores an unconfirmed actual start, so this can't be confused with an edited record.
@MainActor
enum ClockService {
    enum Outcome: Equatable {
        case clockedIn(jobName: String, at: Date, createdShift: Bool)
        case clockedOut(jobName: String, minutes: Int)
        case alreadyClockedIn(jobName: String, since: Date)
        case notClockedIn
        case noJob
        case failed(String)
    }

    /// How far from its planned start a shift can be clocked into.
    static let matchWindow: TimeInterval = 3 * 3_600

    static func openShift(in shifts: [Shift]) -> Shift? {
        shifts
            .filter { !$0.isDeleted && $0.actualStart != nil && $0.actualEnd == nil && !$0.actualConfirmed }
            .max { ($0.actualStart ?? .distantPast) < ($1.actualStart ?? .distantPast) }
    }

    /// The planned shift to clock into at `now`: one in progress, otherwise the nearest one starting
    /// within `matchWindow`.
    static func shiftToClockInto(_ shifts: [Shift], now: Date) -> Shift? {
        let candidates = shifts.filter {
            !$0.isDeleted && $0.status == .scheduled && $0.actualStart == nil && !$0.actualConfirmed
                && $0.scheduledEnd > now && abs($0.scheduledStart.timeIntervalSince(now)) <= matchWindow
        }
        if let current = candidates.first(where: { $0.scheduledStart <= now && $0.scheduledEnd > now }) {
            return current
        }
        return candidates.min { abs($0.scheduledStart.timeIntervalSince(now)) < abs($1.scheduledStart.timeIntervalSince(now)) }
    }

    static func clockIn(context: ModelContext, now: Date = Date()) -> Outcome {
        let shifts = (try? context.fetch(FetchDescriptor<Shift>())) ?? []
        let jobs = (try? context.fetch(FetchDescriptor<Job>())) ?? []
        if let open = openShift(in: shifts) {
            return .alreadyClockedIn(jobName: jobs.first { $0.id == open.jobID }?.displayName ?? "", since: open.actualStart ?? now)
        }
        let minute = minuteFloor(now)
        var created = false
        let shift: Shift
        if let planned = shiftToClockInto(shifts, now: now) {
            shift = planned
        } else {
            // Nothing planned: start a shift for the job used most recently, planned with the job's
            // usual length so the hours estimate and the end reminder make sense.
            let recentJobID = shifts.filter { !$0.isDeleted }.max { $0.scheduledStart < $1.scheduledStart }?.jobID
            guard let job = jobs.first(where: { $0.id == recentJobID && $0.isActive }) ?? jobs.first(where: \.isActive) else {
                return .noJob
            }
            let usual = ShiftDateLinker.defaultRange(
                for: minute, startHour: job.defaultStartHour, startMinute: job.defaultStartMinute,
                endHour: job.defaultEndHour, endMinute: job.defaultEndMinute
            )
            let length = max(3_600, usual.end.timeIntervalSince(usual.start))
            shift = Shift(jobID: job.id, scheduledStart: minute, scheduledEnd: minute.addingTimeInterval(length))
            shift.transportAmount = job.transportKind == .perShift ? job.transportAmount : 0
            context.insert(shift)
            created = true
        }
        shift.actualStart = minute
        shift.actualEnd = nil
        shift.actualConfirmed = false
        shift.updatedAt = now
        do {
            try context.save()
        } catch {
            context.rollback()
            return .failed(error.localizedDescription)
        }
        let job = jobs.first { $0.id == shift.jobID }
        startActivity(for: shift, job: job)
        return .clockedIn(jobName: job?.displayName ?? "", at: minute, createdShift: created)
    }

    static func clockOut(context: ModelContext, now: Date = Date()) -> Outcome {
        let shifts = (try? context.fetch(FetchDescriptor<Shift>())) ?? []
        guard let shift = openShift(in: shifts), let start = shift.actualStart else { return .notClockedIn }
        let jobs = (try? context.fetch(FetchDescriptor<Job>())) ?? []
        let breaks = (try? context.fetch(FetchDescriptor<ShiftBreak>())) ?? []
        let end = max(minuteFloor(now), start.addingTimeInterval(60))
        // Planned breaks that fall inside the time actually worked become the actual breaks,
        // unless actual breaks were already recorded.
        let shiftBreaks = breaks.filter { $0.shiftID == shift.id }
        var actualBreaks = shiftBreaks.filter(\.isActual).map { BreakInterval(start: $0.start, end: $0.end) }
        if actualBreaks.isEmpty {
            for planned in shiftBreaks where !planned.isActual {
                let clippedStart = max(planned.start, start)
                let clippedEnd = min(planned.end, end)
                guard clippedEnd > clippedStart else { continue }
                context.insert(ShiftBreak(shiftID: shift.id, isActual: true, start: clippedStart, end: clippedEnd))
                actualBreaks.append(BreakInterval(start: clippedStart, end: clippedEnd))
            }
        }
        shift.actualEnd = end
        shift.actualConfirmed = true
        shift.status = .completed
        shift.updatedAt = now
        let inside = actualBreaks.filter { $0.start >= start && $0.end <= end }
        let minutes = (try? CalculationEngine.effectiveMinutes(start: start, end: end, breaks: inside))
            ?? Int(end.timeIntervalSince(start) / 60)
        do {
            try context.save()
        } catch {
            context.rollback()
            return .failed(error.localizedDescription)
        }
        let shiftID = shift.id
        Task { await NotificationService.shared.cancelShiftReminder(shiftID: shiftID) }
        endActivities(shiftID: shift.id)
        return .clockedOut(jobName: jobs.first { $0.id == shift.jobID }?.displayName ?? "", minutes: minutes)
    }

    /// One button for both: clocks out when a shift is running, otherwise clocks in. Used by the
    /// Control Center button.
    static func toggle(context: ModelContext, now: Date = Date()) -> Outcome {
        let shifts = (try? context.fetch(FetchDescriptor<Shift>())) ?? []
        guard let open = openShift(in: shifts), let since = open.actualStart else {
            return clockIn(context: context, now: now)
        }
        // A second press right after clocking in is almost always accidental: don't end the shift.
        if now.timeIntervalSince(since) < doublePressGuard {
            let jobs = (try? context.fetch(FetchDescriptor<Job>())) ?? []
            return .alreadyClockedIn(jobName: jobs.first { $0.id == open.jobID }?.displayName ?? "", since: since)
        }
        return clockOut(context: context, now: now)
    }

    /// How soon after clocking in the toggle refuses to clock out (clock-in times are floored to the
    /// minute, so this is measured from the recorded start).
    static let doublePressGuard: TimeInterval = 120

    /// Follow-up work after the hours changed: reminders for the shift, and the weekly limit check.
    static func afterChange(_ outcome: Outcome, context: ModelContext) {
        switch outcome {
        case .clockedIn:
            NotificationRescheduler.replaceAll(from: context)
        case .clockedOut:
            NotificationRescheduler.replaceAll(from: context)
            WorkLimitAlerts.evaluate(from: context)
        default:
            break
        }
    }

    /// Text for a shortcut's spoken or shown result.
    static func message(for outcome: Outcome, locale: Locale) -> String {
        func text(_ key: String, _ fallback: String) -> String { AppLocalization.string(key, defaultValue: fallback, locale: locale) }
        switch outcome {
        case .clockedIn(let job, let at, _):
            return String(format: text("clock.in.done", "Clocked in to %@ at %@."), locale: locale, job, at.formatted(.dateTime.hour().minute().locale(locale)))
        case .clockedOut(let job, let minutes):
            return String(format: text("clock.out.done", "Clocked out of %@ after %@."), locale: locale, job, DurationFormatter.string(minutes: minutes))
        case .alreadyClockedIn(let job, let since):
            return String(format: text("clock.in.already", "Already clocked in to %@ since %@."), locale: locale, job, since.formatted(.dateTime.hour().minute().locale(locale)))
        case .notClockedIn:
            return text("clock.out.none", "You're not clocked in.")
        case .noJob:
            return text("clock.in.noJob", "Add a job first.")
        case .failed(let reason):
            return String(format: text("error.save.failed", "Could not save: %@"), locale: locale, reason)
        }
    }

    // MARK: - Live Activity

    private static func startActivity(for shift: Shift, job: Job?) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let start = shift.actualStart else { return }
        let attributes = ShiftActivityAttributes(
            shiftID: shift.id.uuidString,
            jobName: job?.displayName ?? "",
            colorHex: job?.colorHex ?? "315C8C"
        )
        let state = ShiftActivityAttributes.ContentState(clockedInAt: start, plannedEnd: shift.scheduledEnd)
        let started = try? Activity.request(
            attributes: attributes,
            content: ActivityContent(state: state, staleDate: shift.scheduledEnd.addingTimeInterval(4 * 3_600)),
            pushType: nil
        )
        // Only one shift is on at a time: close any activity left from an earlier one.
        endActivities(shiftID: nil, keeping: started?.id)
    }

    /// Ends the Live Activity for a shift, or every one when `shiftID` is nil.
    static func endActivities(shiftID: UUID?, keeping keptID: String? = nil) {
        let target = shiftID?.uuidString
        Task.detached {
            for activity in Activity<ShiftActivityAttributes>.activities
            where activity.id != keptID && (target == nil || activity.attributes.shiftID == target) {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private static func minuteFloor(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
