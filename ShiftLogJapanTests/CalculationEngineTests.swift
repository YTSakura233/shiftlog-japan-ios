import XCTest
import SwiftData
import PDFKit
import Foundation
@testable import ShiftLogJapan

final class CalculationEngineTests: XCTestCase {
    private var calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return value
    }()

    private func date(_ year: Int = 2026, _ month: Int = 7, _ day: Int = 14, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func date(_ hour: Int, _ minute: Int = 0) -> Date {
        date(2026, 7, 14, hour, minute)
    }

    func testSpecificationDeepNightExampleIs5325Yen() throws {
        let start = date(21), end = date(2026, 7, 15, 1)
        let breakItem = BreakInterval(start: date(23, 30), end: date(23, 45))
        let deepNight = PremiumSpec(name: "Deep Night", startMinutesFromMidnight: 22 * 60, endMinutesFromMidnight: 5 * 60, percentage: Decimal(string: "0.25")!)
        let result = try CalculationEngine.calculate(start: start, end: end, breaks: [breakItem], hourlyRate: 1_200, premiums: [deepNight], calendar: calendar)
        XCTAssertEqual(result.effectiveMinutes, 225)
        XCTAssertEqual(result.premiumMinutes["Deep Night"], 165)
        XCTAssertEqual(result.baseWage, 4_500)
        XCTAssertEqual(result.premiumWage, 825)
        XCTAssertEqual(result.total, 5_325)
    }

    func testMultipleBreaksAndOvernightMinutes() throws {
        let result = try CalculationEngine.effectiveMinutes(
            start: date(21), end: date(2026, 7, 15, 3),
            breaks: [BreakInterval(start: date(22), end: date(22, 15)), BreakInterval(start: date(2026, 7, 15, 1), end: date(2026, 7, 15, 1, 30))]
        )
        XCTAssertEqual(result, 315)
    }

    func testOverlappingBreaksAreRejected() {
        XCTAssertThrowsError(try CalculationEngine.validate(start: date(9), end: date(17), breaks: [
            BreakInterval(start: date(12), end: date(13)), BreakInterval(start: date(12, 30), end: date(13, 30))
        ])) { XCTAssertEqual($0 as? CalculationError, .overlappingBreaks) }
    }

    func testStackableAndExclusivePremiums() throws {
        let stack = PremiumSpec(name: "Stack", percentage: Decimal(string: "0.10")!)
        let low = PremiumSpec(name: "Low", percentage: Decimal(string: "0.20")!, stackable: false, priority: 1)
        let high = PremiumSpec(name: "High", percentage: Decimal(string: "0.30")!, stackable: false, priority: 10)
        let result = try CalculationEngine.calculate(start: date(9), end: date(10), breaks: [], hourlyRate: 1_000, premiums: [stack, low, high], calendar: calendar)
        XCTAssertEqual(result.baseWage, 1_000)
        XCTAssertEqual(result.premiumWage, 400)
        XCTAssertEqual(Set(result.appliedRuleNames), Set(["Stack", "High"]))
    }

    func testTimeRounding() {
        XCTAssertEqual(CalculationEngine.round(minutes: 67, interval: 15, direction: .down), 60)
        XCTAssertEqual(CalculationEngine.round(minutes: 67, interval: 15, direction: .nearest), 60)
        XCTAssertEqual(CalculationEngine.round(minutes: 68, interval: 15, direction: .nearest), 75)
        XCTAssertEqual(CalculationEngine.round(minutes: 61, interval: 15, direction: .up), 75)
    }

    func testConflictAllowsTouchingEdgesButRejectsOverlapAcrossJobs() {
        let a = ShiftInterval(id: UUID(), jobID: UUID(), start: date(9), end: date(12), breakMinutes: 0, isCancelled: false)
        let touching = ShiftInterval(id: UUID(), jobID: UUID(), start: date(12), end: date(14), breakMinutes: 0, isCancelled: false)
        let overlap = ShiftInterval(id: UUID(), jobID: UUID(), start: date(11), end: date(13), breakMinutes: 0, isCancelled: false)
        XCTAssertNil(ConflictDetector.firstConflict(for: touching, among: [a]))
        XCTAssertNotNil(ConflictDetector.firstConflict(for: overlap, among: [a]))
    }

    func testWeeklyRiskCombinesJobs() {
        let shifts = (0..<6).map { index in ShiftInterval(id: UUID(), jobID: UUID(), start: calendar.date(byAdding: .day, value: index, to: date(9))!, end: calendar.date(byAdding: .day, value: index, to: date(14))!, breakMinutes: 0, isCancelled: false) }
        let risk = WorkLimitEngine.weeklyRisk(containing: date(12), shifts: shifts, limitMinutes: 1_680, cautionMinutes: 1_440, warningMinutes: 1_560, weekStartDay: 2, calendar: calendar)
        XCTAssertEqual(risk.minutes, 1_800)
        XCTAssertEqual(risk.exceededMinutes, 120)
        XCTAssertEqual(risk.remainingMinutes, 0)
        XCTAssertEqual(risk.level, .exceeded)
    }

    func testVacationRollingSevenDayLimitClipsOvernightWorkAndBreaks() throws {
        let jobID = UUID()
        let shift = ShiftInterval(
            id: UUID(),
            jobID: jobID,
            start: date(2026, 7, 14, 23),
            end: date(2026, 7, 15, 3),
            breakMinutes: 30,
            breaks: [
                BreakInterval(
                    start: date(2026, 7, 15, 0, 30),
                    end: date(2026, 7, 15, 1)
                )
            ],
            isCancelled: false
        )
        let vacation = VacationLimitInterval(
            id: UUID(),
            interval: DateInterval(
                start: date(2026, 7, 15, 0),
                end: date(2026, 7, 22, 0)
            ),
            allowedMinutesPerSevenDays: 120
        )
        let visibleDay = try XCTUnwrap(calendar.dateInterval(of: .day, for: date(2026, 7, 15, 12)))

        let breach = try XCTUnwrap(
            WorkLimitEngine.vacationRollingSevenDayBreaches(
                overlapping: visibleDay,
                shifts: [shift],
                vacations: [vacation],
                calendar: calendar
            ).first
        )

        XCTAssertEqual(breach.kind, .vacationRollingSevenDays)
        XCTAssertEqual(breach.interval.start, date(2026, 7, 15, 0))
        XCTAssertEqual(breach.interval.end, date(2026, 7, 22, 0))
        XCTAssertEqual(breach.minutes, 150)
        XCTAssertEqual(breach.limitMinutes, 120)
        XCTAssertEqual(breach.exceededMinutes, 30)
    }

    func testVacationRollingSevenDaysTakesPriorityWhenItOverlapsAWeeklyBreach() {
        let selectedDate = date(2026, 7, 15, 12)
        let week = WorkLimitBreach(
            interval: DateInterval(start: date(2026, 7, 13, 0), end: date(2026, 7, 20, 0)),
            minutes: 1_800,
            limitMinutes: 1_680,
            kind: .calendarWeek
        )
        let vacation = WorkLimitBreach(
            interval: DateInterval(start: date(2026, 7, 15, 0), end: date(2026, 7, 22, 0)),
            minutes: 300,
            limitMinutes: 240,
            kind: .vacationRollingSevenDays
        )

        XCTAssertEqual(
            WorkLimitEngine.preferredBreach(containing: selectedDate, in: [week, vacation], calendar: calendar),
            vacation
        )
    }

    func testVacationRollingSevenDaysCanDisallowWorkEntirely() throws {
        let shift = ShiftInterval(
            id: UUID(),
            jobID: UUID(),
            start: date(2026, 7, 15, 9),
            end: date(2026, 7, 15, 10),
            breakMinutes: 0,
            isCancelled: false
        )
        let vacationStart = try XCTUnwrap(calendar.dateInterval(of: .day, for: shift.start)?.start)
        let vacationEnd = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: vacationStart))
        let vacation = VacationLimitInterval(
            id: UUID(),
            interval: DateInterval(start: vacationStart, end: vacationEnd),
            allowedMinutesPerSevenDays: 0
        )

        let breach = try XCTUnwrap(
            WorkLimitEngine.vacationRollingSevenDayBreaches(
                overlapping: DateInterval(start: vacationStart, end: vacationEnd),
                shifts: [shift],
                vacations: [vacation],
                calendar: calendar
            ).first
        )
        XCTAssertEqual(breach.minutes, 60)
        XCTAssertEqual(breach.limitMinutes, 0)
        XCTAssertEqual(breach.exceededMinutes, 60)
    }

    func testVacationRollingSevenDayLimitReplacesStandardLimitForCoveredWindow() {
        let interval = DateInterval(start: date(2026, 7, 13, 0), end: date(2026, 7, 20, 0))
        let vacation = VacationLimitInterval(
            id: UUID(),
            interval: interval,
            allowedMinutesPerSevenDays: 2_400
        )
        let standard = WorkLimitBreach(
            interval: interval,
            minutes: 1_800,
            limitMinutes: 1_680,
            kind: .calendarWeek
        )

        let result = WorkLimitEngine.applyingVacationOverrides(
            to: [standard],
            overlapping: interval,
            shifts: [],
            vacations: [vacation],
            calendar: calendar
        )

        XCTAssertTrue(result.isEmpty)
    }

    func testVacationRollingSevenDayRiskUsesVacationLimitInsteadOfStandardLimit() throws {
        let vacationStart = date(2026, 7, 13, 0)
        let vacationEnd = date(2026, 7, 20, 0)
        let shifts = (0..<7).map { offset in
            ShiftInterval(
                id: UUID(),
                jobID: UUID(),
                start: calendar.date(byAdding: .day, value: offset, to: date(2026, 7, 13, 9))!,
                end: calendar.date(byAdding: .day, value: offset, to: date(2026, 7, 13, 14))!,
                breakMinutes: 0,
                isCancelled: false
            )
        }
        let vacation = VacationLimitInterval(
            id: UUID(),
            interval: DateInterval(start: vacationStart, end: vacationEnd),
            allowedMinutesPerSevenDays: 2_400
        )

        let risk = try XCTUnwrap(
            WorkLimitEngine.vacationRollingSevenDayRisk(
                containing: date(2026, 7, 15, 12),
                shifts: shifts,
                vacations: [vacation],
                standardLimitMinutes: 1_680,
                standardCautionMinutes: 1_440,
                standardWarningMinutes: 1_560,
                calendar: calendar
            )
        )

        XCTAssertEqual(risk.minutes, 2_100)
        XCTAssertEqual(risk.limitMinutes, 2_400)
        XCTAssertNotEqual(risk.level, .exceeded)
    }

    func testShiftEndNotificationRouteRequiresAValidShiftID() {
        let shiftID = UUID()
        XCTAssertEqual(
            NotificationRouteParser.shiftConfirmationID(from: [
                NotificationRouteParser.routeKey: NotificationRouteParser.shiftEndConfirmation,
                NotificationRouteParser.shiftIDKey: shiftID.uuidString
            ]),
            shiftID
        )
        XCTAssertNil(NotificationRouteParser.shiftConfirmationID(from: [
            NotificationRouteParser.routeKey: NotificationRouteParser.shiftEndConfirmation,
            NotificationRouteParser.shiftIDKey: "not-a-uuid"
        ]))
        XCTAssertNil(NotificationRouteParser.shiftConfirmationID(from: [
            NotificationRouteParser.shiftIDKey: shiftID.uuidString
        ]))
        XCTAssertEqual(
            NotificationRouteParser.shiftConfirmationID(
                from: [:],
                requestIdentifier: "shift.end.\(shiftID.uuidString)"
            ),
            shiftID
        )
        XCTAssertNil(
            NotificationRouteParser.shiftConfirmationID(
                from: [:],
                requestIdentifier: "shift.start.\(shiftID.uuidString)"
            )
        )
    }

    func testExceededIntervalsReturnsTheWholeConfiguredWeek() {
        let shifts = (0..<6).map { index in
            ShiftInterval(
                id: UUID(),
                jobID: UUID(),
                start: date(2026, 7, 13 + index, 9),
                end: date(2026, 7, 13 + index, 14),
                breakMinutes: 0,
                isCancelled: false
            )
        }
        let visibleRange = DateInterval(start: date(2026, 7, 1, 0), end: date(2026, 8, 1, 0))

        let breaches = WorkLimitEngine.exceededIntervals(
            overlapping: visibleRange,
            shifts: shifts,
            limitMinutes: 1_680,
            weekStartDay: 2,
            includeRollingSevenDays: false,
            calendar: calendar
        )

        let breach = breaches.first { $0.kind == .calendarWeek }
        XCTAssertEqual(breach?.interval.start, date(2026, 7, 13, 0))
        XCTAssertEqual(breach?.interval.end, date(2026, 7, 20, 0))
        XCTAssertEqual(breach?.minutes, 1_800)
        XCTAssertEqual(breach?.exceededMinutes, 120)
    }

    func testExceededIntervalsIncludesTheEntireRollingSevenDayWindow() {
        let shifts = (0..<7).map { index in
            ShiftInterval(
                id: UUID(),
                jobID: UUID(),
                start: date(2026, 7, 10 + index, 9),
                end: date(2026, 7, 10 + index, 14),
                breakMinutes: 0,
                isCancelled: false
            )
        }
        let visibleRange = DateInterval(start: date(2026, 7, 16, 0), end: date(2026, 7, 17, 0))

        let breaches = WorkLimitEngine.exceededIntervals(
            overlapping: visibleRange,
            shifts: shifts,
            limitMinutes: 1_680,
            weekStartDay: 2,
            includeRollingSevenDays: true,
            calendar: calendar
        )

        let expectedStart = date(2026, 7, 10, 0)
        let expectedEnd = date(2026, 7, 17, 0)
        let breach = breaches.first { $0.kind == .rollingSevenDays && $0.interval.start == expectedStart && $0.interval.end == expectedEnd }
        XCTAssertEqual(breach?.minutes, 2_100)
    }

    func testExceededIntervalsDoesNotMarkAWindowEqualToTheLimit() {
        let shifts = (0..<7).map { index in
            ShiftInterval(
                id: UUID(),
                jobID: UUID(),
                start: date(2026, 7, 13 + index, 9),
                end: date(2026, 7, 13 + index, 13),
                breakMinutes: 0,
                isCancelled: false
            )
        }
        let visibleRange = DateInterval(start: date(2026, 7, 13, 0), end: date(2026, 7, 20, 0))

        let breaches = WorkLimitEngine.exceededIntervals(
            overlapping: visibleRange,
            shifts: shifts,
            limitMinutes: 1_680,
            weekStartDay: 2,
            includeRollingSevenDays: true,
            calendar: calendar
        )

        XCTAssertTrue(breaches.isEmpty)
    }

    func testExceededIntervalDoesNotMarkDatesThatOnlyTouchItsBoundary() {
        let breach = WorkLimitBreach(
            interval: DateInterval(start: date(2026, 7, 13, 0), end: date(2026, 7, 20, 0)),
            minutes: 1_800,
            limitMinutes: 1_680,
            kind: .calendarWeek
        )

        XCTAssertFalse(breach.overlaps(DateInterval(start: date(2026, 7, 12, 0), end: date(2026, 7, 13, 0))))
        XCTAssertTrue(breach.overlaps(DateInterval(start: date(2026, 7, 13, 0), end: date(2026, 7, 14, 0))))
        XCTAssertFalse(breach.overlaps(DateInterval(start: date(2026, 7, 20, 0), end: date(2026, 7, 21, 0))))
    }

    func testPreferredBreachUsesRollingSevenDaysWhenCalendarWeekIsNotExceeded() {
        let selectedDate = date(2026, 7, 8, 12)
        let rolling = WorkLimitBreach(
            interval: DateInterval(start: date(2026, 7, 5, 0), end: date(2026, 7, 12, 0)),
            minutes: 1_800,
            limitMinutes: 1_680,
            kind: .rollingSevenDays
        )

        XCTAssertEqual(
            WorkLimitEngine.preferredBreach(containing: selectedDate, in: [rolling], calendar: calendar),
            rolling
        )
    }

    func testRollingSevenDayBreachIsAvailableFromEveryDateInTheExceededInterval() {
        let jobID = UUID()
        let shifts = [
            (5, 8, 13),
            (7, 9, 14),
            (7, 17, 22),
            (8, 17, 22),
            (10, 17, 22),
            (11, 17, 22)
        ].map { day, startHour, endHour in
            ShiftInterval(
                id: UUID(),
                jobID: jobID,
                start: date(2026, 7, day, startHour),
                end: date(2026, 7, day, endHour),
                breakMinutes: 0,
                isCancelled: false
            )
        }

        for day in 5...11 {
            let selectedDate = date(2026, 7, day, 12)
            let visibleDay = calendar.dateInterval(of: .day, for: selectedDate)!
            let breaches = WorkLimitEngine.exceededIntervals(
                overlapping: visibleDay,
                shifts: shifts,
                limitMinutes: 1_680,
                weekStartDay: 2,
                includeRollingSevenDays: true,
                calendar: calendar
            )
            let breach = WorkLimitEngine.preferredBreach(containing: selectedDate, in: breaches, calendar: calendar)
            XCTAssertEqual(breach?.kind, .rollingSevenDays)
            XCTAssertEqual(breach?.minutes, 1_800)
            XCTAssertEqual(breach?.exceededMinutes, 120)
        }
    }

    func testPreferredBreachKeepsConfiguredWeekWhenBothKindsOverlap() {
        let selectedDate = date(2026, 7, 15, 12)
        let calendarWeek = WorkLimitBreach(
            interval: DateInterval(start: date(2026, 7, 13, 0), end: date(2026, 7, 20, 0)),
            minutes: 1_740,
            limitMinutes: 1_680,
            kind: .calendarWeek
        )
        let rolling = WorkLimitBreach(
            interval: DateInterval(start: date(2026, 7, 10, 0), end: date(2026, 7, 17, 0)),
            minutes: 1_920,
            limitMinutes: 1_680,
            kind: .rollingSevenDays
        )

        XCTAssertEqual(
            WorkLimitEngine.preferredBreach(containing: selectedDate, in: [rolling, calendarWeek], calendar: calendar),
            calendarWeek
        )
    }

    func testOvernightShiftIsClippedAtWeekBoundary() {
        let start = date(2026, 7, 12, 23)
        let end = date(2026, 7, 13, 2)
        let breakItem = BreakInterval(start: date(2026, 7, 13, 0), end: date(2026, 7, 13, 1))
        let shift = ShiftInterval(id: UUID(), jobID: UUID(), start: start, end: end, breakMinutes: 60, breaks: [breakItem], isCancelled: false)
        let sunday = WorkLimitEngine.weeklyRisk(containing: start, shifts: [shift], limitMinutes: 1_680, cautionMinutes: 1_440, warningMinutes: 1_560, weekStartDay: 2, calendar: calendar)
        let monday = WorkLimitEngine.weeklyRisk(containing: end, shifts: [shift], limitMinutes: 1_680, cautionMinutes: 1_440, warningMinutes: 1_560, weekStartDay: 2, calendar: calendar)
        XCTAssertEqual(sunday.minutes, 60)
        XCTAssertEqual(monday.minutes, 60)
    }

    func testPayPeriodCrossesYearAndHandlesMonthEnd() {
        let period = PayPeriodEngine.monthly(containing: date(2026, 1, 10, 12), closingDay: 15, payDay: 31, calendar: calendar)
        XCTAssertEqual(calendar.component(.year, from: period.start), 2025)
        XCTAssertEqual(calendar.component(.month, from: period.start), 12)
        XCTAssertEqual(calendar.component(.day, from: period.start), 16)
        XCTAssertEqual(calendar.component(.day, from: period.payDate), 31)
    }

    func testWeeklyAndBiweeklyPayPeriodsUseConfiguredBoundaries() {
        let anchor = date(2026, 7, 6, 0) // Monday
        let weekly = PayPeriodEngine.weekly(
            containing: date(2026, 7, 15, 12), weekStartDay: 2,
            anchor: anchor, payWeekday: 6, calendar: calendar
        )
        XCTAssertEqual(weekly.start, date(2026, 7, 13, 0))
        XCTAssertEqual(weekly.end, date(2026, 7, 20, 0))
        XCTAssertEqual(weekly.payDate, date(2026, 7, 24, 0))

        let biweekly = PayPeriodEngine.weekly(
            containing: date(2026, 7, 15, 12), intervalWeeks: 2,
            weekStartDay: 2, anchor: anchor, payWeekday: 6, calendar: calendar
        )
        XCTAssertEqual(biweekly.start, date(2026, 7, 6, 0))
        XCTAssertEqual(biweekly.end, date(2026, 7, 20, 0))
        XCTAssertEqual(biweekly.payDate, date(2026, 7, 24, 0))
    }

    func testRecurrenceScopesSelectExpectedOccurrences() {
        let first = RecurrenceOccurrence(id: UUID(), start: date(2026, 7, 7, 9))
        let anchor = RecurrenceOccurrence(id: UUID(), start: date(2026, 7, 14, 9))
        let last = RecurrenceOccurrence(id: UUID(), start: date(2026, 7, 21, 9))
        let occurrences = [last, first, anchor]
        XCTAssertEqual(RecurrenceSeriesEngine.targetIDs(occurrences: occurrences, anchorID: anchor.id, scope: .thisOccurrence), [anchor.id])
        XCTAssertEqual(RecurrenceSeriesEngine.targetIDs(occurrences: occurrences, anchorID: anchor.id, scope: .thisAndFuture), [anchor.id, last.id])
        XCTAssertEqual(RecurrenceSeriesEngine.targetIDs(occurrences: occurrences, anchorID: anchor.id, scope: .entireSeries), [first.id, anchor.id, last.id])
    }

    func testBackupVersionFiveRoundTripsCurrencyAndVersionOneStillDecodes() throws {
        let settings = UserSettings()
        settings.currencyCode = "CNY"
        let job = Job(displayName: "Legacy Job", hourlyAmount: 1_200)
        job.payPeriodKindRaw = PayPeriodKind.biweekly.rawValue
        job.payPeriodAnchor = date(2026, 7, 6, 0)
        let payment = Payment(jobID: job.id, periodStart: date(2026, 7, 1, 0), periodEnd: date(2026, 7, 31, 0))
        payment.deductions = 500
        payment.incomeTax = 300
        payment.otherDeductions = 200
        payment.includedShiftIDsCSV = UUID().uuidString
        let vacation = VacationPeriod(
            name: "Summer vacation",
            startDate: date(2026, 7, 20, 0),
            endDate: date(2026, 8, 31, 0),
            allowedMinutesPerSevenDays: 2_400
        )
        let encoded = try BackupService.encode(
            settings: [settings],
            jobs: [job],
            rates: [],
            rules: [],
            shifts: [],
            breaks: [],
            payments: [payment],
            vacationPeriods: [vacation]
        )
        let current = try BackupService.decode(encoded)
        XCTAssertEqual(current.version, 6)
        XCTAssertEqual(current.settings.first?.currencyCode, "CNY")
        XCTAssertEqual(current.jobs.first?.payPeriodKindRaw, PayPeriodKind.biweekly.rawValue)
        XCTAssertEqual(current.payments.first?.incomeTax, 300)
        XCTAssertEqual(current.payments.first?.includedShiftIDsCSV, payment.includedShiftIDsCSV)
        XCTAssertEqual(current.vacationPeriods?.first?.name, "Summer vacation")
        XCTAssertEqual(current.vacationPeriods?.first?.allowedMinutesPerSevenDays, 2_400)

        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var legacyVacationRoot = root
        var legacyVacations = try XCTUnwrap(legacyVacationRoot["vacationPeriods"] as? [[String: Any]])
        legacyVacations[0]["allowedMinutesPerDay"] = legacyVacations[0].removeValue(forKey: "allowedMinutesPerSevenDays")
        legacyVacationRoot["vacationPeriods"] = legacyVacations
        let legacyVacation = try BackupService.decode(JSONSerialization.data(withJSONObject: legacyVacationRoot))
        XCTAssertEqual(legacyVacation.vacationPeriods?.first?.allowedMinutesPerSevenDays, 2_400)

        root["version"] = 1
        root.removeValue(forKey: "documents")
        root.removeValue(forKey: "credentialReminders")
        root.removeValue(forKey: "vacationPeriods")
        var legacySettings = try XCTUnwrap(root["settings"] as? [[String: Any]])
        legacySettings[0].removeValue(forKey: "currencyCode")
        root["settings"] = legacySettings
        var jobs = try XCTUnwrap(root["jobs"] as? [[String: Any]])
        ["payPeriodKindRaw", "payWeekStartDay", "payWeekday", "payPeriodAnchor", "payReminderEnabled", "payReminderDaysBefore", "shiftEndReminderEnabled"].forEach { jobs[0].removeValue(forKey: $0) }
        root["jobs"] = jobs
        var payments = try XCTUnwrap(root["payments"] as? [[String: Any]])
        ["incomeTax", "employmentInsurance", "healthInsurance", "pension", "residentTax", "otherDeductions", "includedShiftIDsCSV"].forEach { payments[0].removeValue(forKey: $0) }
        root["payments"] = payments

        let decoded = try BackupService.decode(JSONSerialization.data(withJSONObject: root))
        XCTAssertEqual(decoded.version, 1)
        XCTAssertNil(decoded.settings.first?.currencyCode)
        XCTAssertNil(decoded.jobs.first?.payPeriodKindRaw)
        XCTAssertNil(decoded.payments.first?.otherDeductions)
        XCTAssertNil(decoded.vacationPeriods)
    }

    func testPublicProjectLinksUseHTTPS() {
        XCTAssertEqual(AppConfiguration.githubURL.scheme, "https")
        XCTAssertEqual(AppConfiguration.githubURL.host, "github.com")
        XCTAssertEqual(AppConfiguration.websiteURL.scheme, "https")
        XCTAssertEqual(AppConfiguration.websiteURL.host, "qinji.hndsakura.com")
    }

    func testAppTargetsContainNoNetworkingSDKAndOnlyAllowExplicitSupportLinks() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let productRoots = ["ShiftLogJapan", "ShiftLogWidget", "Shared"].map { repository.appendingPathComponent($0, isDirectory: true) }
        let forbiddenTokens = [
            "URLSession", "URLRequest", "NSURLSession", "NWPathMonitor",
            "import Network", "import CloudKit", "import WebKit", "import StoreKit",
            "CKContainer", "NSUbiquitous", "WKWebView", "SFSafariViewController",
            "UIApplication.shared.open", "@Environment(\\.openURL)",
            "GoogleMobileAds", "Firebase", "Crashlytics", "Alamofire", "RevenueCat", "SentrySDK"
        ]
        let externalLinkPattern = try NSRegularExpression(pattern: #"(?<![A-Za-z])Link\s*\("#)
        var violations: [String] = []

        for root in productRoots {
            let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                let source = try String(contentsOf: fileURL, encoding: .utf8)
                let relativePath = fileURL.path.replacingOccurrences(of: repository.path + "/", with: "")
                // The one exception: opening the app's own page in the system Settings app.
                if relativePath == "ShiftLogJapan/SystemServices/SystemSettingsOpener.swift" {
                    let opens = source.components(separatedBy: "UIApplication.shared.open(").count - 1
                    if opens != 1 || !source.contains("URL(string: UIApplication.openSettingsURLString)") || source.contains("http") {
                        violations.append("\(relativePath): may only open UIApplication.openSettingsURLString")
                    }
                    continue
                }
                for token in forbiddenTokens where source.contains(token) {
                    violations.append("\(relativePath): \(token)")
                }
                if source.contains("http://") {
                    violations.append("\(relativePath): insecure URL")
                }
                if source.contains("https://") && relativePath != "ShiftLogJapan/Config/AppConfiguration.swift" {
                    violations.append("\(relativePath): non-allowlisted remote URL")
                }
                let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)
                let linkCount = externalLinkPattern.numberOfMatches(in: source, range: fullRange)
                if relativePath == "ShiftLogJapan/Features/Settings/SettingsView.swift" {
                    if linkCount != 2 { violations.append("\(relativePath): expected exactly two support links, found \(linkCount)") }
                    for target in ["Link(destination: AppConfiguration.githubURL)", "Link(destination: AppConfiguration.websiteURL)"] where !source.contains(target) {
                        violations.append("\(relativePath): missing allowlisted target \(target)")
                    }
                } else if relativePath == "ShiftLogJapan/App/DataStoreErrorView.swift" {
                    // The only other link: email support when the local store can't be opened.
                    if linkCount != 1 || !source.contains("Link(destination: AppConfiguration.supportMailURL)") {
                        violations.append("\(relativePath): expected exactly one support mail link, found \(linkCount)")
                    }
                } else if linkCount > 0 {
                    violations.append("\(relativePath): non-allowlisted SwiftUI Link")
                }
            }
        }

        let projectText = try String(contentsOf: repository.appendingPathComponent("ShiftLogJapan.xcodeproj/project.pbxproj"), encoding: .utf8)
        for token in ["XCRemoteSwiftPackageReference", "XCSwiftPackageProductDependency"] where projectText.contains(token) {
            violations.append("ShiftLogJapan.xcodeproj/project.pbxproj: \(token)")
        }
        for entitlementPath in ["ShiftLogJapan/ShiftLogJapan.entitlements", "ShiftLogWidget/ShiftLogWidget.entitlements"] {
            let entitlementText = try String(contentsOf: repository.appendingPathComponent(entitlementPath), encoding: .utf8)
            for token in ["com.apple.developer.icloud", "com.apple.developer.networking", "aps-environment"] where entitlementText.contains(token) {
                violations.append("\(entitlementPath): \(token)")
            }
        }

        XCTAssertTrue(violations.isEmpty, "Offline architecture violations:\n\(violations.joined(separator: "\n"))")
    }

    func testStartDateChangeKeepsEndTimeAndSynchronizesDay() {
        let start = date(2026, 7, 20, 9)
        let oldEnd = date(2026, 7, 14, 17, 30)
        let result = ShiftDateLinker.afterStartChange(start: start, end: oldEnd, crossDayEnabled: false, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: result.end), 20)
        XCTAssertEqual(calendar.component(.hour, from: result.end), 17)
        XCTAssertEqual(calendar.component(.minute, from: result.end), 30)
    }

    func testEndDateChangeKeepsStartTimeAndSynchronizesDay() {
        let oldStart = date(2026, 7, 14, 9, 15)
        let end = date(2026, 7, 22, 18)
        let result = ShiftDateLinker.afterEndChange(start: oldStart, end: end, crossDayEnabled: false, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: result.start), 22)
        XCTAssertEqual(calendar.component(.hour, from: result.start), 9)
        XCTAssertEqual(calendar.component(.minute, from: result.start), 15)
    }

    func testCrossDayToggleAndSelectedDateDefault() {
        let selectedDate = date(2026, 7, 20, 12)
        let defaults = ShiftDateLinker.defaultRange(for: selectedDate, calendar: calendar)
        XCTAssertTrue(calendar.isDate(defaults.start, inSameDayAs: selectedDate))
        XCTAssertTrue(calendar.isDate(defaults.end, inSameDayAs: selectedDate))

        let overnightEnd = ShiftDateLinker.promoteEndToNextDay(start: date(21), end: date(2), calendar: calendar)
        XCTAssertEqual(overnightEnd, date(2026, 7, 15, 2))
        let singleDay = ShiftDateLinker.disablingCrossDay(start: date(21), end: overnightEnd, calendar: calendar)
        XCTAssertTrue(calendar.isDate(singleDay.start, inSameDayAs: singleDay.end))
    }

    func testJPYInputAcceptsGroupingAndFullWidthDigits() throws {
        XCTAssertEqual(try WageInputParser.parseJPY("1,350"), 1_350)
        XCTAssertEqual(try WageInputParser.parseJPY("１２００"), 1_200)
        XCTAssertEqual(WageInputParser.formatJPY(1_200, locale: Locale(identifier: "en_US")), "1,200")
    }

    func testJPYInputRejectsEmptyZeroNegativeAndText() {
        XCTAssertThrowsError(try WageInputParser.parseJPY("")) { XCTAssertEqual($0 as? WageInputError, .empty) }
        XCTAssertThrowsError(try WageInputParser.parseJPY("0")) { XCTAssertEqual($0 as? WageInputError, .nonPositive) }
        XCTAssertThrowsError(try WageInputParser.parseJPY("-1200")) { XCTAssertEqual($0 as? WageInputError, .invalid) }
        XCTAssertThrowsError(try WageInputParser.parseJPY("abc")) { XCTAssertEqual($0 as? WageInputError, .invalid) }
    }

    func testCurrencyInputAndFormattingFollowSelectedCurrency() throws {
        XCTAssertEqual(try WageInputParser.parse("12.50", currencyCode: "USD"), Decimal(string: "12.5"))
        XCTAssertThrowsError(try WageInputParser.parse("12.50", currencyCode: "JPY"))
        XCTAssertEqual(CurrencyFormatter.fractionDigits(code: "JPY", locale: Locale(identifier: "en_US")), 0)
        XCTAssertEqual(CurrencyFormatter.fractionDigits(code: "USD", locale: Locale(identifier: "en_US")), 2)
        XCTAssertEqual(CurrencyFormatter.string(1_234, code: "JPY", locale: Locale(identifier: "en_US")), "¥1,234")
        XCTAssertEqual(CurrencyFormatter.string(Decimal(string: "1234.5")!, code: "USD", locale: Locale(identifier: "en_US")), "$1,234.50")
        XCTAssertEqual(CurrencyFormatter.inputStep(code: "JPY", wholeUnitStep: 50), 50)
        XCTAssertEqual(CurrencyFormatter.inputStep(code: "USD", wholeUnitStep: 50), 1)
        XCTAssertEqual(CurrencyCatalog.validated("not-a-currency"), "JPY")
    }

    func testCurrencyFractionDigitsArePreservedDuringWageCalculation() throws {
        let result = try CalculationEngine.calculate(
            start: date(9), end: date(10), breaks: [],
            hourlyRate: Decimal(string: "12.50")!, premiums: [],
            currencyFractionDigits: 2,
            calendar: calendar
        )
        XCTAssertEqual(result.baseWage, Decimal(string: "12.50"))
        XCTAssertEqual(result.total, Decimal(string: "12.50"))
    }

    func testWageHistorySelectsRateEffectiveOnShiftDate() {
        let jobID = UUID()
        let old = WageRate(jobID: jobID, hourlyAmount: 1_200, effectiveFrom: date(2026, 1, 1, 0))
        old.effectiveTo = date(2026, 7, 1, 0)
        let current = WageRate(jobID: jobID, hourlyAmount: 1_350, effectiveFrom: date(2026, 7, 1, 0))
        XCTAssertEqual(ModelAdapters.wageRate(for: jobID, on: date(2026, 6, 1, 9), rates: [old, current]), 1_200)
        XCTAssertEqual(ModelAdapters.wageRate(for: jobID, on: date(2026, 7, 20, 9), rates: [old, current]), 1_350)
    }

    func testWageHistoryFallsBackToEarliestRateForOlderImportedShift() {
        let jobID = UUID()
        let initialRate = WageRate(jobID: jobID, hourlyAmount: 1_350, effectiveFrom: date(2026, 7, 15, 0))

        XCTAssertEqual(ModelAdapters.wageRate(for: jobID, on: date(2026, 7, 7, 9), rates: [initialRate]), 1_350)
        XCTAssertEqual(ModelAdapters.wageRate(for: UUID(), on: date(2026, 7, 7, 9), rates: [initialRate]), 0)
    }

    func testWageHistoryUsesLatestPriorRateWhenHistoryContainsAGap() {
        let jobID = UUID()
        let first = WageRate(jobID: jobID, hourlyAmount: 1_100, effectiveFrom: date(2026, 1, 1, 0))
        first.effectiveTo = date(2026, 4, 1, 0)
        let second = WageRate(jobID: jobID, hourlyAmount: 1_200, effectiveFrom: date(2026, 4, 1, 0))
        second.effectiveTo = date(2026, 7, 1, 0)
        let future = WageRate(jobID: jobID, hourlyAmount: 1_300, effectiveFrom: date(2026, 9, 1, 0))

        XCTAssertEqual(ModelAdapters.wageRate(for: jobID, on: date(2026, 8, 1, 9), rates: [future, first, second]), 1_200)
    }

    func testJobDefaultRangeSupportsDaytimeAndOvernightSchedules() {
        let selectedDate = date(2026, 7, 20, 12)
        let daytime = ShiftDateLinker.defaultRange(
            for: selectedDate, startHour: 9, startMinute: 30, endHour: 18, endMinute: 15, calendar: calendar
        )
        XCTAssertEqual(daytime.start, date(2026, 7, 20, 9, 30))
        XCTAssertEqual(daytime.end, date(2026, 7, 20, 18, 15))

        let overnight = ShiftDateLinker.defaultRange(
            for: selectedDate, startHour: 21, startMinute: 30, endHour: 2, endMinute: 15, calendar: calendar
        )
        XCTAssertEqual(overnight.start, date(2026, 7, 20, 21, 30))
        XCTAssertEqual(overnight.end, date(2026, 7, 21, 2, 15))
    }

    func testChinesePeriodHeadingsMatchRequestedCalendarFormat() {
        var chineseCalendar = calendar
        chineseCalendar.firstWeekday = 1
        let locale = Locale(identifier: "zh-Hans")
        let anchor = date(2026, 7, 1, 12)
        let interval = DateInterval(start: date(2026, 6, 28, 0), end: date(2026, 7, 5, 0))

        XCTAssertEqual(PeriodHeadingFormatter.day(anchor, locale: locale).title, "2026年7月1日")
        XCTAssertEqual(PeriodHeadingFormatter.month(anchor, locale: locale).title, "2026年7月")
        XCTAssertEqual(PeriodHeadingFormatter.year(anchor, locale: locale).title, "2026年")
        XCTAssertEqual(
            PeriodHeadingFormatter.week(containing: anchor, interval: interval, locale: locale, calendar: chineseCalendar),
            PeriodHeading(title: "2026年7月第一周", subtitle: "（2026年6月28日～2026年7月4日）")
        )
    }

    func testEarningsRangeTitlesNeverExposeLocalizationKeys() {
        XCTAssertEqual(Set(EarningsRange.allCases.map(\.rawValue)), Set(["day", "week", "month", "payPeriod", "year", "custom"]))
        XCTAssertTrue(EarningsRange.allCases.allSatisfy { !$0.localizedTitle.hasPrefix("range.") && !$0.localizedTitle.isEmpty })
    }

    func testDocumentAndCredentialTypeTitlesAreLocalizedInAllLanguages() {
        let expectedDocumentTitles = [
            "zh-Hans": "工资单",
            "zh-Hant": "薪資單",
            "ja": "給与明細",
            "en": "Payslip"
        ]
        let expectedCredentialTitles = [
            "zh-Hans": "护照有效期",
            "zh-Hant": "護照有效期",
            "ja": "パスポート有効期限",
            "en": "Passport expiry"
        ]

        for localeCode in expectedDocumentTitles.keys {
            let locale = Locale(identifier: localeCode)
            XCTAssertEqual(EmploymentDocumentType.payslip.localizedTitle(locale: locale), expectedDocumentTitles[localeCode])
            XCTAssertEqual(CredentialReminderType.passport.localizedTitle(locale: locale), expectedCredentialTitles[localeCode])
            XCTAssertTrue(EmploymentDocumentType.allCases.allSatisfy { !$0.localizedTitle(locale: locale).hasPrefix("document.type.") })
            XCTAssertTrue(CredentialReminderType.allCases.allSatisfy { !$0.localizedTitle(locale: locale).hasPrefix("credential.type.") })
        }
    }

    func testTraditionalChineseSelectionAndResourceFallback() {
        XCTAssertEqual(AppLanguage.preferred(for: Locale(identifier: "zh_TW")), .traditionalChinese)
        XCTAssertEqual(AppLanguage.preferred(for: Locale(identifier: "zh_HK")), .traditionalChinese)
        XCTAssertEqual(AppLanguage.preferred(for: Locale(identifier: "zh_CN")), .simplifiedChinese)
        XCTAssertEqual(AppLocalization.supportedResource(for: Locale(identifier: "zh-Hant")), "zh-Hant")
        XCTAssertEqual(AppLocalization.supportedResource(for: Locale(identifier: "zh-Hans")), "zh-Hans")
        XCTAssertEqual(
            AppLocalization.string("report.monthly", defaultValue: "Monthly work report", locale: Locale(identifier: "zh-Hant")),
            "每月工作報告"
        )
    }

    func testAppNameIsConsistentAcrossSupportedLanguages() {
        for localeCode in ["zh-Hans", "zh-Hant", "ja", "en"] {
            XCTAssertEqual(
                AppLocalization.string("app.name", defaultValue: "", locale: Locale(identifier: localeCode)),
                "勤记"
            )
        }
    }

    func testCalendarRenameRecognizesExistingAppCalendar() {
        XCTAssertTrue(AppConfiguration.recognizesCalendarTitle("勤记"))
        XCTAssertTrue(AppConfiguration.recognizesCalendarTitle("ShiftLog"))
        XCTAssertFalse(AppConfiguration.recognizesCalendarTitle("Personal"))
    }

    func testWidgetSnapshotContainsScheduleButNoIncomeFields() throws {
        let snapshot = SharedWidgetSnapshot(
            generatedAt: date(12),
            localeCode: "zh-Hant",
            scheduledShifts: [
                SharedWidgetShift(
                    jobName: "咖啡店",
                    start: date(9),
                    end: date(17),
                    colorHex: "#315C8C",
                    effectiveMinutes: 420
                )
            ]
        )
        let data = try JSONEncoder().encode(snapshot)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(json.contains("咖啡店"))
        XCTAssertFalse(json.lowercased().contains("wage"))
        XCTAssertFalse(json.lowercased().contains("amount"))
        XCTAssertFalse(json.lowercased().contains("payment"))
        XCTAssertEqual(try JSONDecoder().decode(SharedWidgetSnapshot.self, from: data), snapshot)
    }

    @MainActor func testWidgetWeeklyTotalsMatchHomeWeekStartAndClipping() throws {
        // Reproduces the simulator data: home showed 25h55m while the widget showed 28h40m.
        let jobID = UUID()
        func shift(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, hours: Double, breakAfter: Double?, breakMinutes: Int) -> (Shift, ShiftBreak?) {
            let start = date(2026, month, day, hour, minute)
            let item = Shift(jobID: jobID, scheduledStart: start, scheduledEnd: start.addingTimeInterval(hours * 3_600))
            guard let breakAfter else { return (item, nil) }
            let breakStart = start.addingTimeInterval(breakAfter * 3_600)
            return (item, ShiftBreak(shiftID: item.id, isActual: false, start: breakStart, end: breakStart.addingTimeInterval(Double(breakMinutes) * 60)))
        }
        let items = [
            shift(11, 29, 21, hours: 4, breakAfter: 2.5, breakMinutes: 15), // Sunday, crosses into Monday
            shift(11, 30, 11, hours: 6, breakAfter: 3, breakMinutes: 30),
            shift(12, 1, 21, hours: 4, breakAfter: 2.5, breakMinutes: 15),
            shift(12, 2, 11, hours: 6, breakAfter: 3, breakMinutes: 30),
            shift(12, 3, 18, 5, hours: 55.0 / 60, breakAfter: nil, breakMinutes: 0),
            shift(12, 3, 21, hours: 4, breakAfter: 2.5, breakMinutes: 15),
            shift(12, 4, 11, hours: 6, breakAfter: 3, breakMinutes: 30)
        ]
        let cancelled = Shift(jobID: jobID, scheduledStart: date(2026, 12, 2, 8), scheduledEnd: date(2026, 12, 2, 10))
        cancelled.status = .cancelled
        let shifts = items.map(\.0) + [cancelled]
        let breaks = items.compactMap(\.1)
        let now = date(2026, 12, 3, 20)

        let mondayWeeks = WidgetSnapshotService.weeklyTotals(
            shifts: shifts, breaks: breaks, from: now, to: now, weekStartDay: 2, calendar: calendar
        )
        let monday = try XCTUnwrap(mondayWeeks.first)
        XCTAssertEqual(mondayWeeks.count, 1)
        XCTAssertEqual(monday.start, date(2026, 11, 30, 0))
        XCTAssertEqual(monday.end, date(2026, 12, 7, 0))
        XCTAssertEqual(monday.minutes, 25 * 60 + 55)
        XCTAssertEqual(monday.shiftCount, 7)

        var mondayCalendar = calendar
        mondayCalendar.firstWeekday = 2
        let homeRisk = WorkLimitEngine.weeklyRisk(
            containing: now,
            shifts: shifts.filter { $0.status != .cancelled }.map { item in
                let scheduled = ModelAdapters.breaks(for: item.id, actual: false, all: breaks)
                return ShiftInterval(
                    id: item.id, jobID: item.jobID, start: item.scheduledStart, end: item.scheduledEnd,
                    breakMinutes: scheduled.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) },
                    breaks: scheduled, isCancelled: false
                )
            },
            limitMinutes: 1_680, cautionMinutes: 1_440, warningMinutes: 1_560,
            weekStartDay: 2, calendar: calendar
        )
        XCTAssertEqual(monday.minutes, homeRisk.minutes)

        let sunday = try XCTUnwrap(WidgetSnapshotService.weeklyTotals(
            shifts: shifts, breaks: breaks, from: now, to: now, weekStartDay: 1, calendar: calendar
        ).first)
        XCTAssertEqual(sunday.start, date(2026, 11, 29, 0))
        XCTAssertEqual(sunday.minutes, 28 * 60 + 40)
    }

    @MainActor func testWidgetWeeklyTotalsCoverEveryWeekInRange() {
        let totals = WidgetSnapshotService.weeklyTotals(
            shifts: [], breaks: [],
            from: date(2026, 11, 26, 12), to: date(2027, 2, 1, 12),
            weekStartDay: 2, calendar: calendar
        )
        XCTAssertEqual(totals.first?.start, date(2026, 11, 23, 0))
        XCTAssertEqual(totals.last?.start, date(2027, 2, 1, 0))
        XCTAssertTrue(zip(totals, totals.dropFirst()).allSatisfy { $0.end == $1.start })
    }

    func testMonthGridFollowsConfiguredWeekStart() {
        let month = date(2026, 12, 15, 12)
        let monday = calendar.withFirstWeekday(2).monthGridInterval(containing: month)
        XCTAssertEqual(monday.start, date(2026, 11, 30, 0))
        XCTAssertEqual(monday.end, date(2027, 1, 11, 0))
        let sunday = calendar.withFirstWeekday(1).monthGridInterval(containing: month)
        XCTAssertEqual(sunday.start, date(2026, 11, 29, 0))
        // Grid rows agree with the weekly summary week for the same setting.
        XCTAssertEqual(calendar.withFirstWeekday(2).dateInterval(of: .weekOfYear, for: date(2026, 12, 3, 20))?.start, monday.start)
        // A month starting on the configured weekday has no leading days.
        XCTAssertEqual(calendar.withFirstWeekday(3).monthGridInterval(containing: month).start, date(2026, 12, 1, 0))
        XCTAssertEqual(calendar.withFirstWeekday(0).firstWeekday, 1)
        XCTAssertEqual(calendar.withFirstWeekday(9).firstWeekday, 7)
    }

    func testWeekdayHeaderStartsFromConfiguredWeekdayInAppLanguage() {
        XCTAssertEqual(
            calendar.withFirstWeekday(2).orderedVeryShortWeekdaySymbols(locale: Locale(identifier: "zh-Hans")),
            ["一", "二", "三", "四", "五", "六", "日"]
        )
        XCTAssertEqual(
            calendar.withFirstWeekday(1).orderedVeryShortWeekdaySymbols(locale: Locale(identifier: "ja")),
            ["日", "月", "火", "水", "木", "金", "土"]
        )
        let english = calendar.withFirstWeekday(2).orderedVeryShortWeekdaySymbols(locale: Locale(identifier: "en"))
        XCTAssertEqual(english.count, 7)
        XCTAssertEqual(english.first, "M")
        XCTAssertEqual(english.last, "S")
    }

    func testWidgetSnapshotWithoutWeeklyTotalsStillDecodes() throws {
        let legacy = #"{"generatedAt":0,"localeCode":"ja","scheduledShifts":[]}"#
        let snapshot = try JSONDecoder().decode(SharedWidgetSnapshot.self, from: Data(legacy.utf8))
        XCTAssertNil(snapshot.weeklyTotals)
    }

    func testActualMonthlyReportUsesActualDateInsteadOfScheduledDate() {
        let job = Job(displayName: "咖啡店", colorHex: "#315C8C")
        let rate = WageRate(jobID: job.id, hourlyAmount: 1_200)
        let shift = Shift(
            jobID: job.id,
            scheduledStart: date(2026, 7, 31, 12),
            scheduledEnd: date(2026, 7, 31, 13)
        )
        shift.actualStart = date(2026, 8, 1, 9)
        shift.actualEnd = date(2026, 8, 1, 17)
        shift.actualConfirmed = true

        let report = MonthlyReportService.makeReport(
            month: date(2026, 8, 1, 0),
            source: .actual,
            locale: Locale(identifier: "zh-Hant"),
            jobs: [job],
            shifts: [shift],
            breaks: [],
            rates: [rate],
            premiumRules: [],
            payments: [],
            calendar: calendar
        )

        XCTAssertEqual(report.shifts.count, 1)
        XCTAssertEqual(report.shifts.first?.start, shift.actualStart)
    }

    func testNotificationBudgetKeepsDocumentRemindersAndNearestShifts() {
        let now = date(2026, 12, 3, 12)
        let job = Job(displayName: "便利店", colorHex: "#315C8C")
        job.payReminderEnabled = true
        // Two shifts a day for 30 days: far more reminders than iOS keeps.
        let shifts = (0..<60).map { index in
            let start = date(2026, 12, 4, 9).addingTimeInterval(Double(index) * 12 * 3_600)
            return Shift(jobID: job.id, scheduledStart: start, scheduledEnd: start.addingTimeInterval(4 * 3_600))
        }
        let visa = CredentialReminder(type: .passport, dueDate: date(2027, 6, 1, 0))
        let reserved = NotificationBudget.reservedSlots(jobs: [job], credentialReminders: [visa], now: now, calendar: calendar)
        XCTAssertEqual(reserved, 6, "one pay reminder plus five document reminders still ahead")

        let planned = NotificationBudget.shiftsToSchedule(shifts, reservedSlots: reserved, now: now, calendar: calendar)
        XCTAssertLessThanOrEqual(reserved + planned.count * NotificationBudget.slotsPerShift, NotificationBudget.systemLimit - NotificationBudget.headroom)
        XCTAssertEqual(planned.first?.id, shifts.first?.id, "the nearest shifts keep their reminders")
        XCTAssertEqual(planned.map(\.scheduledStart), planned.map(\.scheduledStart).sorted())
        let windowEnd = calendar.date(byAdding: .day, value: NotificationBudget.shiftWindowDays, to: now)!
        XCTAssertTrue(planned.allSatisfy { $0.scheduledStart < windowEnd })
    }

    func testNotificationBudgetSkipsCancelledPastAndDistantShifts() {
        let now = date(2026, 12, 3, 12)
        let job = Job(displayName: "便利店", colorHex: "#315C8C")
        let past = Shift(jobID: job.id, scheduledStart: date(2026, 12, 2, 9), scheduledEnd: date(2026, 12, 2, 13))
        let cancelled = Shift(jobID: job.id, scheduledStart: date(2026, 12, 5, 9), scheduledEnd: date(2026, 12, 5, 13))
        cancelled.status = .cancelled
        let distant = Shift(jobID: job.id, scheduledStart: date(2027, 1, 20, 9), scheduledEnd: date(2027, 1, 20, 13))
        let soon = Shift(jobID: job.id, scheduledStart: date(2026, 12, 6, 9), scheduledEnd: date(2026, 12, 6, 13))
        let planned = NotificationBudget.shiftsToSchedule([past, cancelled, distant, soon], reservedSlots: 0, now: now, calendar: calendar)
        XCTAssertEqual(planned.map(\.id), [soon.id])
    }

    func testWorkIntervalUsesConfirmedActualTimesAndIgnoresAbsentShifts() {
        let job = Job(displayName: "便利店", colorHex: "#315C8C")
        let worked = Shift(jobID: job.id, scheduledStart: date(2026, 12, 1, 9), scheduledEnd: date(2026, 12, 1, 13))
        worked.actualStart = date(2026, 12, 1, 9)
        worked.actualEnd = date(2026, 12, 1, 15)
        worked.actualConfirmed = true
        let actualBreak = ShiftBreak(shiftID: worked.id, isActual: true, start: date(2026, 12, 1, 12), end: date(2026, 12, 1, 12).addingTimeInterval(30 * 60))
        let plannedBreak = ShiftBreak(shiftID: worked.id, isActual: false, start: date(2026, 12, 1, 11), end: date(2026, 12, 1, 11).addingTimeInterval(15 * 60))
        let absent = Shift(jobID: job.id, scheduledStart: date(2026, 12, 2, 9), scheduledEnd: date(2026, 12, 2, 17))
        absent.status = .absent
        let breaksByShift = ModelAdapters.breaksByShift([actualBreak, plannedBreak])

        let workedInterval = ModelAdapters.workInterval(for: worked, breaksByShift: breaksByShift)
        XCTAssertEqual(workedInterval.effectiveMinutes, 6 * 60 - 30, "confirmed actual times and actual breaks count")
        XCTAssertEqual(ModelAdapters.workInterval(for: absent, breaksByShift: breaksByShift).effectiveMinutes, 0)

        let unconfirmed = Shift(jobID: job.id, scheduledStart: date(2026, 12, 3, 9), scheduledEnd: date(2026, 12, 3, 13))
        unconfirmed.actualStart = date(2026, 12, 3, 9)
        unconfirmed.actualEnd = date(2026, 12, 3, 20)
        XCTAssertEqual(ModelAdapters.workInterval(for: unconfirmed, breaksByShift: [:]).effectiveMinutes, 4 * 60, "unconfirmed actual times are ignored")
    }

    @MainActor
    func testRepeatedCopiesStartOutPlanned() {
        XCTAssertEqual(ShiftEditorView.repeatedCopyStatus(.completed), .scheduled)
        XCTAssertEqual(ShiftEditorView.repeatedCopyStatus(.absent), .scheduled)
        XCTAssertEqual(ShiftEditorView.repeatedCopyStatus(.scheduled), .scheduled)
        XCTAssertEqual(ShiftEditorView.repeatedCopyStatus(.cancelled), .cancelled)
    }

    func testCrossMonthShiftBelongsOnlyToTheMonthItStarts() {
        let job = Job(displayName: "便利店", colorHex: "#315C8C")
        let rate = WageRate(jobID: job.id, hourlyAmount: 1_200)
        let shift = Shift(jobID: job.id, scheduledStart: date(2026, 7, 31, 22), scheduledEnd: date(2026, 8, 1, 3))

        func report(_ month: Date) -> MonthlyReport {
            MonthlyReportService.makeReport(
                month: month, source: .scheduled, locale: Locale(identifier: "zh-Hans"),
                jobs: [job], shifts: [shift], breaks: [], rates: [rate], premiumRules: [], payments: [],
                calendar: calendar
            )
        }

        XCTAssertEqual(report(date(2026, 7, 1, 0)).shifts.count, 1, "the night shift is reported in the month it starts")
        XCTAssertEqual(report(date(2026, 8, 1, 0)).shifts.count, 0, "and not counted again in the next month")
        XCTAssertTrue(ModelAdapters.shiftBelongs(start: date(2026, 7, 31, 22), to: DateInterval(start: date(2026, 7, 1, 0), end: date(2026, 8, 1, 0))))
        XCTAssertFalse(ModelAdapters.shiftBelongs(start: date(2026, 8, 1, 0), to: DateInterval(start: date(2026, 7, 1, 0), end: date(2026, 8, 1, 0))))
    }

    func testTraditionalChineseMonthlyPDFPaginatesAndIsSearchable() throws {
        let shifts = (1...46).map { index in
            MonthlyReportShiftRow(
                jobName: index.isMultiple(of: 2) ? "咖啡店" : "便利商店",
                colorHex: "#315C8C",
                start: date(2026, 7, (index - 1) % 28 + 1, 9),
                end: date(2026, 7, (index - 1) % 28 + 1, 17),
                minutes: 420,
                total: 8_400
            )
        }
        let report = MonthlyReport(
            month: date(2026, 7, 1, 0),
            generatedAt: date(2026, 7, 16, 12),
            localeIdentifier: "zh-Hant",
            currencyCode: "JPY",
            sourceTitle: "排班",
            jobSummaries: [
                MonthlyReportJobSummary(
                    jobName: "咖啡店",
                    colorHex: "#315C8C",
                    shiftCount: 23,
                    minutes: 9_660,
                    baseWage: 184_000,
                    premiumWage: 9_200,
                    transport: 4_600,
                    total: 197_800
                ),
                MonthlyReportJobSummary(
                    jobName: "便利商店",
                    colorHex: "#6C8E5D",
                    shiftCount: 23,
                    minutes: 9_660,
                    baseWage: 184_000,
                    premiumWage: 9_200,
                    transport: 4_600,
                    total: 197_800
                )
            ],
            shifts: shifts,
            payments: [
                MonthlyReportPaymentRow(
                    jobName: "咖啡店",
                    periodStart: date(2026, 7, 1, 0),
                    periodEnd: date(2026, 7, 31, 0),
                    gross: 197_800,
                    deductions: 8_000,
                    received: 189_800
                )
            ]
        )

        let data = MonthlyReportService.render(report)
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThanOrEqual(document.pageCount, 3)
        let text = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
        XCTAssertTrue(text.contains("每月工作報告"))
        XCTAssertTrue(text.contains("咖啡店"))
        XCTAssertTrue(text.contains("本報告僅供個人記錄"))

        let sampleURL = FileManager.default.temporaryDirectory.appendingPathComponent("ShiftLog-Monthly-Report-Sample.pdf")
        try data.write(to: sampleURL, options: .atomic)
        print("PDF_SAMPLE_PATH=\(sampleURL.path)")
    }

    func testMinimumWageCatalogUsesPrefectureAndEffectiveDate() throws {
        let record = MinimumWageRecordValue(
            prefectureCode: "JP-13", hourlyAmount: 1_226,
            effectiveFrom: date(2025, 10, 3, 0), effectiveTo: nil,
            sourceCheckedAt: date(2026, 7, 9, 0)
        )
        let catalog = MinimumWageCatalog(records: [record])
        XCTAssertEqual(catalog.assess(prefectureCode: "JP-13", hourlyAmount: 1_200, on: date(2026, 7, 14, 0), referenceDate: date(2026, 7, 14, 0)), .below(record))
        XCTAssertEqual(catalog.assess(prefectureCode: "JP-13", hourlyAmount: 1_300, on: date(2026, 7, 14, 0), referenceDate: date(2026, 7, 14, 0)), .compliant(record))
        XCTAssertEqual(catalog.assess(prefectureCode: "", hourlyAmount: 1_300, on: date(2026, 7, 14, 0)), .missingPrefecture)
    }

    func testMinimumWageCatalogDoesNotMakeCertainComparisonWhenStale() {
        let record = MinimumWageRecordValue(
            prefectureCode: "JP-27", hourlyAmount: 1_177,
            effectiveFrom: date(2025, 10, 16, 0), effectiveTo: nil,
            sourceCheckedAt: date(2025, 1, 1, 0)
        )
        XCTAssertEqual(MinimumWageCatalog(records: [record]).assess(prefectureCode: "JP-27", hourlyAmount: 900, on: date(2026, 7, 14, 0), referenceDate: date(2026, 7, 14, 0)), .stale(record))
    }

    func testBundledJapaneseMinimumWagesSwitchOnEachPrefecturesEffectiveDate() {
        let catalog = MinimumWageCatalog()
        let checked = date(2026, 12, 5, 0)
        // Tokyo: FY2025 1,226 yen until 2026-09-30, FY2026 1,280 yen from 2026-10-01.
        XCTAssertEqual(catalog.record(prefectureCode: "JP-13", on: date(2026, 9, 30, 23))?.hourlyAmount, 1_226)
        XCTAssertEqual(catalog.record(prefectureCode: "JP-13", on: date(2026, 10, 1, 0))?.hourlyAmount, 1_280)
        // Okinawa is the last to change, on 2026-12-02.
        XCTAssertEqual(catalog.record(prefectureCode: "JP-47", on: date(2026, 12, 1, 12))?.hourlyAmount, 1_023)
        XCTAssertEqual(catalog.record(prefectureCode: "JP-47", on: date(2026, 12, 2, 0))?.hourlyAmount, 1_086)
        if case .below = catalog.assess(prefectureCode: "JP-13", hourlyAmount: 1_250, on: date(2026, 10, 1, 9), referenceDate: checked) {} else {
            XCTFail("1,250 yen is below Tokyo's FY2026 minimum")
        }
        // Every prefecture has a FY2026 amount above its FY2025 one by early December 2026.
        for prefecture in MinimumWageCatalog.prefectures {
            let before = catalog.record(prefectureCode: prefecture.code, on: date(2026, 9, 1, 12))?.hourlyAmount
            let after = catalog.record(prefectureCode: prefecture.code, on: date(2026, 12, 5, 12))?.hourlyAmount
            XCTAssertNotNil(after, prefecture.code)
            XCTAssertGreaterThan(after ?? 0, before ?? .greatestFiniteMagnitude, prefecture.code)
            XCTAssertGreaterThanOrEqual(after ?? 0, 1_085, prefecture.code)
        }
    }

    func testCredentialReminderDatesOnlyIncludeFutureNotifications() {
        let due = date(2026, 10, 14, 9)
        let dates = CredentialScheduleBuilder.futureFireDates(dueDate: due, reminderDays: [90, 60, 30, 14, 7], now: date(2026, 8, 1, 9), calendar: calendar)
        XCTAssertEqual(dates.map(\.daysBefore), [60, 30, 14, 7])
    }

    func testCredentialReminderNormalizesReminderDays() {
        let reminder = CredentialReminder(type: .passport, dueDate: date(2027, 1, 1, 0))
        reminder.reminderDays = [7, 30, 7, 90]
        XCTAssertEqual(reminder.reminderDays, [90, 30, 7])
    }

    // MARK: - Hour/minute and typed numeric input

    func testSettingTimeKeepsDayAndAcceptsEveryMinute() {
        let source = date(2026, 7, 14, 9, 0).addingTimeInterval(37)
        for minute in 0..<60 {
            let result = ShiftDateLinker.settingTime(hour: 13, minute: minute, of: source, calendar: calendar)
            XCTAssertEqual(result, date(2026, 7, 14, 13, minute))
        }
    }

    func testBreakTimeIsPlacedInsideOvernightShift() {
        let range = date(2026, 7, 14, 22)...date(2026, 7, 15, 6)
        XCTAssertEqual(ShiftDateLinker.time(hour: 23, minute: 15, within: range, calendar: calendar), date(2026, 7, 14, 23, 15))
        XCTAssertEqual(ShiftDateLinker.time(hour: 2, minute: 7, within: range, calendar: calendar), date(2026, 7, 15, 2, 7))
        XCTAssertEqual(ShiftDateLinker.time(hour: 12, minute: 0, within: range, calendar: calendar), range.upperBound)
    }

    func testBreakTimeInsideDayShiftClampsToRange() {
        let range = date(9)...date(17)
        XCTAssertEqual(ShiftDateLinker.time(hour: 12, minute: 59, within: range, calendar: calendar), date(12, 59))
        XCTAssertEqual(ShiftDateLinker.time(hour: 8, minute: 30, within: range, calendar: calendar), range.upperBound)
    }

    func testAmountParserAllowsZeroAndMinorUnits() throws {
        XCTAssertEqual(try WageInputParser.parseAmount("0", currencyCode: "JPY"), 0)
        XCTAssertEqual(try WageInputParser.parseAmount("１，２００", currencyCode: "JPY"), 1_200)
        XCTAssertEqual(try WageInputParser.parseAmount("12.50", currencyCode: "USD"), Decimal(string: "12.50"))
        XCTAssertEqual(try WageInputParser.parseAmount("1.234,56", currencyCode: "EUR", decimalSeparator: ","), Decimal(string: "1234.56"))
        XCTAssertThrowsError(try WageInputParser.parseAmount("12.5", currencyCode: "JPY"))
        XCTAssertThrowsError(try WageInputParser.parseAmount("-5", currencyCode: "JPY"))
        XCTAssertThrowsError(try WageInputParser.parseAmount("", currencyCode: "JPY"))
        XCTAssertThrowsError(try WageInputParser.parse("0", currencyCode: "JPY")) { error in
            XCTAssertEqual(error as? WageInputError, .nonPositive)
        }
    }

    func testIntegerParserAcceptsTypedDigitsOnly() {
        XCTAssertEqual(NumericInputParser.integer("25"), 25)
        XCTAssertEqual(NumericInputParser.integer(" ３１ "), 31)
        XCTAssertNil(NumericInputParser.integer(""))
        XCTAssertNil(NumericInputParser.integer("-1"))
        XCTAssertNil(NumericInputParser.integer("1.5"))
        XCTAssertNil(NumericInputParser.integer("9999999999"))
    }

    func testDurationTextUsesHoursAndMinutes() {
        let english = Locale(identifier: "en")
        XCTAssertEqual(TimeInputFormatting.duration(minutes: 45, locale: english), "45 min")
        XCTAssertEqual(TimeInputFormatting.duration(minutes: 120, locale: english), "2 h")
        XCTAssertEqual(TimeInputFormatting.duration(minutes: 1_681, locale: english), "28 h 1 min")
        XCTAssertEqual(TimeInputFormatting.clock(hour: 7, minute: 5), "07:05")
    }

    // MARK: - Notification language and free rounding intervals

    func testNotificationTextFollowsAppLanguageNotSystemLanguage() {
        let start = date(2026, 7, 14, 9, 5)
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!

        let chinese = NotificationContentBuilder.shiftStart(jobName: "便利店", start: start, locale: Locale(identifier: "zh-Hans"), timeZone: tokyo)
        XCTAssertEqual(chinese.title, "即将上班")
        XCTAssertTrue(chinese.body.contains("便利店"))
        XCTAssertTrue(chinese.body.contains("9:05") || chinese.body.contains("09:05"), chinese.body)

        let english = NotificationContentBuilder.shiftStart(jobName: "Cafe", start: start, locale: Locale(identifier: "en"), timeZone: tokyo)
        XCTAssertEqual(english.title, "Shift soon")
        XCTAssertTrue(english.body.hasPrefix("Your Cafe shift starts at 9:05"), english.body)

        let japanese = NotificationContentBuilder.shiftEnd(jobName: "カフェ", locale: Locale(identifier: "ja"))
        XCTAssertFalse(japanese.title.isEmpty)
        XCTAssertNotEqual(japanese.title, "Confirm your shift")
        XCTAssertTrue(japanese.body.contains("カフェ"))

        let traditional = NotificationContentBuilder.payday(jobName: "餐廳", payDate: date(2026, 7, 25, 0), locale: Locale(identifier: "zh-Hant"), timeZone: tokyo)
        XCTAssertNotEqual(traditional.title, "Payday reminder")
        XCTAssertTrue(traditional.body.contains("餐廳"))
        XCTAssertTrue(traditional.body.contains("25"), traditional.body)

        let credential = NotificationContentBuilder.credential(title: "Passport", daysBefore: 30, locale: Locale(identifier: "en"))
        XCTAssertEqual(credential.body, "Passport expires or needs review in 30 days.")
    }

    func testRoundingSupportsAnyMinuteInterval() {
        XCTAssertEqual(CalculationEngine.round(minutes: 125, interval: 7, direction: .down), 119)
        XCTAssertEqual(CalculationEngine.round(minutes: 125, interval: 7, direction: .up), 126)
        XCTAssertEqual(CalculationEngine.round(minutes: 125, interval: 7, direction: .nearest), 126)
        XCTAssertEqual(CalculationEngine.round(minutes: 100, interval: 45, direction: .nearest), 90)
        XCTAssertEqual(CalculationEngine.round(minutes: 91, interval: 60, direction: .up), 120)
        XCTAssertEqual(CalculationEngine.round(minutes: 91, interval: 1, direction: .down), 91)
    }

    func testNormalizedEndMakesOvernightShiftsAutomatic() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        func at(_ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        XCTAssertEqual(ShiftDateLinker.normalizedEnd(start: at(3, 22), end: at(3, 3), calendar: calendar), at(4, 3))
        XCTAssertEqual(ShiftDateLinker.normalizedEnd(start: at(3, 9), end: at(5, 17), calendar: calendar), at(3, 17))
        XCTAssertEqual(ShiftDateLinker.normalizedEnd(start: at(3, 9), end: at(3, 9), calendar: calendar), at(4, 9))
    }

    func testRepeatRuleCountsOccurrencesUpToTheEndDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 18))!
        let fourWeeksLater = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 0))!
        XCTAssertEqual(ShiftRepeatRule.none.occurrenceCount(start: start, until: fourWeeksLater, calendar: calendar), 1)
        XCTAssertEqual(ShiftRepeatRule.weekly.occurrenceCount(start: start, until: fourWeeksLater, calendar: calendar), 5)
        XCTAssertEqual(ShiftRepeatRule.biweekly.occurrenceCount(start: start, until: fourWeeksLater, calendar: calendar), 3)
        XCTAssertEqual(ShiftRepeatRule.everyFourWeeks.occurrenceCount(start: start, until: fourWeeksLater, calendar: calendar), 2)
        let farFuture = calendar.date(byAdding: .year, value: 5, to: start)!
        XCTAssertEqual(ShiftRepeatRule.weekly.occurrenceCount(start: start, until: farFuture, calendar: calendar), 53)
    }

    func testYenUsesPlainSymbolOrJapaneseSuffix() {
        XCTAssertEqual(CurrencyFormatter.string(1_234, code: "JPY", locale: Locale(identifier: "zh_Hans_CN")), "¥1,234")
        XCTAssertEqual(CurrencyFormatter.string(1_234, code: "JPY", locale: Locale(identifier: "ja_JP")), "1,234円")
        XCTAssertEqual(CurrencyFormatter.string(-500, code: "JPY", locale: Locale(identifier: "en_US")), "-¥500")
        XCTAssertEqual(CurrencyCatalog.symbol(for: "JPY", locale: Locale(identifier: "zh_Hant_TW")), "¥")
    }

    func testJapaneseHolidays2026IncludeSubstituteAndCitizensHolidays() {
        let calendar = JapaneseHolidays.calendar
        let table = JapaneseHolidays.holidays(in: 2026)
        let expected: [(Int, Int)] = [
            (1, 1), (1, 12), (2, 11), (2, 23), (3, 20), (4, 29), (5, 3), (5, 4), (5, 5), (5, 6),
            (7, 20), (8, 11), (9, 21), (9, 22), (9, 23), (10, 12), (11, 3), (11, 23)
        ]
        XCTAssertEqual(Set(table.keys), Set(expected.map { JapaneseHolidays.MonthDay(month: $0.0, day: $0.1) }))
        XCTAssertEqual(table[JapaneseHolidays.MonthDay(month: 5, day: 6)], "振替休日")
        XCTAssertEqual(table[JapaneseHolidays.MonthDay(month: 9, day: 22)], "国民の休日")
        let newYear = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 10))!
        XCTAssertTrue(JapaneseHolidays.isHoliday(newYear))
        let ordinary = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))!
        XCTAssertFalse(JapaneseHolidays.isHoliday(ordinary))
        XCTAssertTrue(JapaneseHolidays.holidays(in: 2019).isEmpty)
    }

    func testHolidayPremiumAppliesOnlyOnPublicHolidays() throws {
        let calendar = JapaneseHolidays.calendar
        let rule = PremiumSpec(name: "Holiday", percentage: Decimal(string: "0.25")!, holidaysOnly: true)
        let holidayStart = calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 10))!
        let holiday = try CalculationEngine.calculate(start: holidayStart, end: holidayStart.addingTimeInterval(3_600), breaks: [], hourlyRate: 1_200, premiums: [rule], calendar: calendar)
        XCTAssertEqual(holiday.premiumWage, 300)
        let weekdayStart = calendar.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 10))!
        let weekday = try CalculationEngine.calculate(start: weekdayStart, end: weekdayStart.addingTimeInterval(3_600), breaks: [], hourlyRate: 1_200, premiums: [rule], calendar: calendar)
        XCTAssertEqual(weekday.premiumWage, 0)
    }

    func testStatutoryOvertimeAddsQuarterOverEightHoursADay() throws {
        let calendar = JapaneseHolidays.calendar
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))!
        let result = try CalculationEngine.calculate(
            start: start, end: start.addingTimeInterval(10 * 3_600), breaks: [],
            hourlyRate: 1_200, premiums: [], overtime: StatutoryOvertimeContext(), calendar: calendar
        )
        XCTAssertEqual(result.baseWage, 12_000)
        XCTAssertEqual(result.overtimeMinutes, 120)
        XCTAssertEqual(result.premiumWage, 600)
        XCTAssertEqual(result.countedDayMinutes, 600)
        XCTAssertEqual(result.countedWeekMinutes, 480)

        // A second shift the same day is overtime from its first minute.
        var later = StatutoryOvertimeContext()
        later.priorDayMinutes = 480
        let second = try CalculationEngine.calculate(
            start: start.addingTimeInterval(11 * 3_600), end: start.addingTimeInterval(12 * 3_600), breaks: [],
            hourlyRate: 1_200, premiums: [], overtime: later, calendar: calendar
        )
        XCTAssertEqual(second.overtimeMinutes, 60)
    }

    func testStatutoryOvertimeCountsTheWeekAndRestDay() throws {
        let calendar = JapaneseHolidays.calendar
        let thursday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))!
        var context = StatutoryOvertimeContext()
        context.priorWeekMinutes = 2_350
        let weekly = try CalculationEngine.calculate(
            start: thursday, end: thursday.addingTimeInterval(8 * 3_600), breaks: [],
            hourlyRate: 1_200, premiums: [], overtime: context, calendar: calendar
        )
        XCTAssertEqual(weekly.overtimeMinutes, 430)
        XCTAssertEqual(weekly.countedWeekMinutes, 50)

        let sunday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 9))!
        var rest = StatutoryOvertimeContext()
        rest.restWeekday = 1
        let restDay = try CalculationEngine.calculate(
            start: sunday, end: sunday.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 1_200, premiums: [], overtime: rest, calendar: calendar
        )
        XCTAssertEqual(restDay.restDayMinutes, 240)
        XCTAssertEqual(restDay.premiumWage, 1_680)
        XCTAssertEqual(restDay.countedWeekMinutes, 0)
    }

    private var tokyo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }

    func testScheduleParserReadsCommonJapaneseFormats() {
        let calendar = tokyo
        let reference = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let lines = [
            "12月シフト表",
            "12/5(金) 18:00〜22:00",
            "１２月６日（土）　１０：００－１５：３０",
            "7日(日) 22時-翌5時",
            "12/8",
            "9:30~14:00",
            "メモ 3-4 人",
            "1/3 9:00-13:00"
        ]
        let drafts = ScheduleTextParser.parse(lines, reference: reference, calendar: calendar)
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }
        XCTAssertEqual(drafts.map(\.start), [at(2026, 12, 5, 18), at(2026, 12, 6, 10), at(2026, 12, 7, 22), at(2026, 12, 8, 9, 30), at(2027, 1, 3, 9)])
        XCTAssertEqual(drafts.map(\.end), [at(2026, 12, 5, 22), at(2026, 12, 6, 15, 30), at(2026, 12, 8, 5), at(2026, 12, 8, 14), at(2027, 1, 3, 13)])
    }

    func testPayslipMapperFindsAmountsOnTheSameOrNextRow() {
        let text = """
        給与明細 2026年11月分
        総支給額 ¥98,500
        所得税 1,230
        雇用保険料
        591円
        健康保険 0
        差引支給額 96,679円
        """
        let fields = PayslipFieldMapper.map(text)
        XCTAssertEqual(fields.gross, 98_500)
        XCTAssertEqual(fields.incomeTax, 1_230)
        XCTAssertEqual(fields.employmentInsurance, 591)
        XCTAssertEqual(fields.healthInsurance, 0)
        XCTAssertNil(fields.pension)
        XCTAssertEqual(fields.received, 96_679)
        XCTAssertTrue(PayslipFieldMapper.map("no numbers here").isEmpty)
    }

    func testOCRRowsJoinCellsOnTheSameLine() {
        let pieces = [
            OCRPiece(text: "18:00-22:00", box: CGRect(x: 0.5, y: 0.80, width: 0.3, height: 0.04)),
            OCRPiece(text: "12/5(金)", box: CGRect(x: 0.1, y: 0.805, width: 0.2, height: 0.04)),
            OCRPiece(text: "12/6(土)", box: CGRect(x: 0.1, y: 0.70, width: 0.2, height: 0.04))
        ]
        XCTAssertEqual(OCRRowGrouper.rows(pieces), ["12/5(金) 18:00-22:00", "12/6(土)"])
    }

    func testIncomeWallProjectionUsesScheduleOrAverage() {
        let calendar = tokyo
        let now = calendar.date(from: DateComponents(year: 2026, month: 7, day: 2))!
        func calc(_ total: Decimal, transport: Decimal = 0) -> WageCalculation {
            WageCalculation(rawMinutes: 0, effectiveMinutes: 0, baseWage: total - transport, premiumWage: 0, transport: transport, total: total, premiumMinutes: [:], appliedRuleNames: [])
        }
        let job = Job(displayName: "A")
        let past = Shift(jobID: job.id, scheduledStart: calendar.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 9))!, scheduledEnd: calendar.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 17))!)
        let future = Shift(jobID: job.id, scheduledStart: calendar.date(from: DateComponents(year: 2026, month: 8, day: 1, hour: 9))!, scheduledEnd: calendar.date(from: DateComponents(year: 2026, month: 8, day: 1, hour: 17))!)
        let status = IncomeWallStatus.make(year: 2026, worked: [(past, calc(600_000, transport: 20_000)), (future, calc(10_000))], now: now, calendar: calendar)
        XCTAssertEqual(status.taxableToDate, 580_000)
        XCTAssertEqual(status.transportToDate, 20_000)
        XCTAssertEqual(status.taxableScheduled, 590_000)
        // Half the year has passed, so the average carried forward (~575,000) beats the 10,000 still scheduled.
        XCTAssertGreaterThan(status.taxableProjected, 1_100_000)
        XCTAssertLessThan(status.taxableProjected, 1_200_000)
        let walls = IncomeWallCatalog.walls(for: 2026)
        XCTAssertEqual(walls.map(\.amount), [1_060_000, 1_100_000, 1_230_000, 1_300_000, 1_500_000, 1_600_000])
        XCTAssertEqual(status.nextWall(in: walls)?.amount, 1_060_000)
        XCTAssertEqual(status.firstWallCrossedByProjection(in: walls)?.amount, 1_060_000)
        XCTAssertEqual(IncomeWallCatalog.walls(for: 2024).map(\.amount), [1_000_000, 1_030_000, 1_060_000, 1_300_000])
    }

    func testTransportCapAndCommuterPassApplyPerMonth() {
        let calendar = tokyo
        let capped = Job(displayName: "Cap")
        capped.transportKindRaw = TransportKind.perShift.rawValue
        capped.transportMonthlyCap = 1_000
        let pass = Job(displayName: "Pass")
        pass.transportKindRaw = TransportKind.commuterPass.rawValue
        pass.transportAmount = 6_000
        func calc(_ transport: Decimal) -> WageCalculation {
            WageCalculation(rawMinutes: 60, effectiveMinutes: 60, baseWage: 1_000, premiumWage: 0, transport: transport, total: 1_000 + transport, premiumMinutes: [:], appliedRuleNames: [])
        }
        func day(_ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: 9))! }
        let rows: [((Job, Date), WageCalculation)] = [
            ((capped, day(12, 1)), calc(400)), ((capped, day(12, 2)), calc(400)), ((capped, day(12, 3)), calc(400)),
            ((capped, day(1, 4)), calc(400)),
            ((pass, day(12, 1)), calc(0)), ((pass, day(12, 2)), calc(500)), ((pass, day(1, 5)), calc(0))
        ]
        let result = WageBatch.applyingTransportRules(rows, jobOf: { $0.0 }, startOf: { $0.1 }, calendar: calendar).map(\.1)
        XCTAssertEqual(result.map(\.transport), [400, 400, 200, 400, 6_000, 0, 6_000])
        XCTAssertEqual(result[2].total, 1_200)
    }

    func testWorkLimitAlertsFireOncePerWeekAndLevel() {
        let calendar = tokyo
        let monday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 9))!
        let intervals = (0..<4).map { offset -> ShiftInterval in
            let start = calendar.date(byAdding: .day, value: offset, to: monday)!
            return ShiftInterval(id: UUID(), jobID: UUID(), start: start, end: start.addingTimeInterval(7 * 3_600), breakMinutes: 0, isCancelled: false)
        }
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 20))!
        let alerts = WorkLimitAlertPlanner.alerts(shifts: intervals, limitMinutes: 1_680, cautionMinutes: 1_440, warningMinutes: 1_560, weekStartDay: 2, alreadySent: [:], now: now, calendar: calendar)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.level, .warning)
        XCTAssertEqual(alerts.first?.minutes, 1_680)
        XCTAssertEqual(alerts.first?.isNextWeek, false)
        let sent = [WorkLimitAlertPlanner.key(for: alerts[0].weekStart): RiskLevel.warning.rawValue]
        XCTAssertTrue(WorkLimitAlertPlanner.alerts(shifts: intervals, limitMinutes: 1_680, cautionMinutes: 1_440, warningMinutes: 1_560, weekStartDay: 2, alreadySent: sent, now: now, calendar: calendar).isEmpty)
    }

    @MainActor
    func testClockInPicksTheShiftOnNowOrNearest() {
        let job = Job(displayName: "A")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let onNow = Shift(jobID: job.id, scheduledStart: now.addingTimeInterval(-1_800), scheduledEnd: now.addingTimeInterval(3_600))
        let later = Shift(jobID: job.id, scheduledStart: now.addingTimeInterval(1_200), scheduledEnd: now.addingTimeInterval(9_000))
        let farAway = Shift(jobID: job.id, scheduledStart: now.addingTimeInterval(5 * 3_600), scheduledEnd: now.addingTimeInterval(8 * 3_600))
        XCTAssertTrue(ClockService.shiftToClockInto([later, onNow, farAway], now: now) === onNow)
        XCTAssertTrue(ClockService.shiftToClockInto([later, farAway], now: now) === later)
        XCTAssertNil(ClockService.shiftToClockInto([farAway], now: now))
        later.actualStart = now
        XCTAssertTrue(ClockService.openShift(in: [onNow, later]) === later)
    }

    @MainActor
    func testWidgetVacationDaysMatchHomeRollingHours() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let day0 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 3)))
        func day(_ offset: Int, hour: Int = 0) -> Date { calendar.date(byAdding: DateComponents(day: offset, hour: hour), to: day0)! }
        let job = Job(displayName: "A")
        let shift = Shift(jobID: job.id, scheduledStart: day(2, hour: 9), scheduledEnd: day(2, hour: 17))
        let vacation = VacationLimitInterval(id: UUID(), interval: DateInterval(start: day(0), end: day(14)), allowedMinutesPerSevenDays: 40 * 60)

        let totals = try XCTUnwrap(WidgetSnapshotService.vacationDayTotals(
            shifts: [shift], breaks: [], vacations: [vacation],
            limits: (28 * 60, 24 * 60, 26 * 60), from: day(0, hour: 10), days: 20, calendar: calendar
        ))
        XCTAssertEqual(totals.count, 14, "only days inside the vacation")
        XCTAssertEqual(totals.first?.start, day(0))
        let intervals = [ModelAdapters.workInterval(for: shift, breaksByShift: [:])]
        for total in totals {
            let home = WorkLimitEngine.vacationRollingSevenDayRisk(
                containing: total.start, shifts: intervals, vacations: [vacation],
                standardLimitMinutes: 28 * 60, standardCautionMinutes: 24 * 60, standardWarningMinutes: 26 * 60, calendar: calendar
            )
            XCTAssertEqual(total.minutes, home?.minutes)
        }
        XCTAssertEqual(totals[2].minutes, 480)
        XCTAssertNil(WidgetSnapshotService.vacationDayTotals(
            shifts: [shift], breaks: [], vacations: [], limits: (1, 1, 1), from: day0, days: 5, calendar: calendar
        ))
    }

    func testClockLinkStaysInsideTheApp() throws {
        XCTAssertEqual(AppLinks.clock.scheme, "io.github.ytsakura233.qinji")
        XCTAssertTrue(AppLinks.isClock(AppLinks.clock))
        XCTAssertFalse(AppLinks.isClock(try XCTUnwrap(URL(string: "io.github.ytsakura233.qinji://other"))))
        XCTAssertFalse(AppLinks.isClock(try XCTUnwrap(URL(string: "https://clock"))))
    }

    @MainActor
    private func makeInMemoryContext() throws -> ModelContext {
        let schema = Schema([
            UserSettings.self, Job.self, WageRate.self, PremiumRule.self,
            Shift.self, ShiftBreak.self, Payment.self, EmploymentDocument.self,
            CredentialReminder.self, VacationPeriod.self
        ])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
        return ModelContext(container)
    }

    /// A backup exported from a set-up phone, restored from onboarding on a fresh install.
    @MainActor
    func testOnboardingRestoreReplacesDataAndCompletesSetup() throws {
        let source = try makeInMemoryContext()
        let oldSettings = UserSettings()
        oldSettings.localeCode = "ja"
        oldSettings.onboardingCompleted = true
        oldSettings.disclaimerAcceptedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let job = Job(displayName: "Cafe")
        let shift = Shift(jobID: job.id, scheduledStart: Date(timeIntervalSince1970: 1_800_000_000), scheduledEnd: Date(timeIntervalSince1970: 1_800_014_400))
        let models: [any PersistentModel] = [oldSettings, job, WageRate(jobID: job.id, hourlyAmount: 1_250), shift]
        for model in models { source.insert(model) }
        try source.save()
        let data = try BackupService.encode(
            settings: try source.fetch(FetchDescriptor<UserSettings>()), jobs: [job],
            rates: try source.fetch(FetchDescriptor<WageRate>()), rules: [], shifts: [shift], breaks: [], payments: []
        )

        // Fresh install mid-onboarding: a settings record exists, nothing else.
        let target = try makeInMemoryContext()
        let pending = UserSettings()
        pending.localeCode = "zh-Hans"
        target.insert(pending)
        try target.save()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        try BackupRestoreService.restore(
            BackupService.decode(data), into: target,
            completingOnboarding: true, fallbackLocaleCode: "zh-Hans", automaticBackupFolder: folder
        )

        let settings = try target.fetch(FetchDescriptor<UserSettings>())
        XCTAssertEqual(settings.count, 1)
        XCTAssertEqual(settings.first?.localeCode, "ja")
        XCTAssertEqual(settings.first?.onboardingCompleted, true)
        XCTAssertEqual(settings.first?.disclaimerAcceptedAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(try target.fetch(FetchDescriptor<Job>()).map(\.displayName), ["Cafe"])
        XCTAssertEqual(try target.fetch(FetchDescriptor<Shift>()).count, 1)
        // Nothing worth keeping existed, so no automatic backup was written.
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    /// A backup without settings still finishes setup, in the language chosen on the first page.
    @MainActor
    func testOnboardingRestoreWithoutSettingsUsesChosenLanguage() throws {
        let payload = try BackupService.decode(BackupService.encode(settings: [], jobs: [Job(displayName: "A")], rates: [], rules: [], shifts: [], breaks: [], payments: []))
        let target = try makeInMemoryContext()
        try BackupRestoreService.restore(payload, into: target, completingOnboarding: true, fallbackLocaleCode: "en", automaticBackupFolder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let settings = try target.fetch(FetchDescriptor<UserSettings>())
        XCTAssertEqual(settings.count, 1)
        XCTAssertEqual(settings.first?.localeCode, "en")
        XCTAssertEqual(settings.first?.onboardingCompleted, true)
        XCTAssertNotNil(settings.first?.disclaimerAcceptedAt)
    }

    /// Restoring over existing data from Settings keeps a copy of that data first.
    @MainActor
    func testRestoreOverExistingDataWritesAutomaticBackup() throws {
        let target = try makeInMemoryContext()
        target.insert(Job(displayName: "Old"))
        try target.save()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let payload = try BackupService.decode(BackupService.encode(settings: [], jobs: [Job(displayName: "New")], rates: [], rules: [], shifts: [], breaks: [], payments: []))
        try BackupRestoreService.restore(payload, into: target, automaticBackupFolder: folder)
        XCTAssertEqual(try target.fetch(FetchDescriptor<Job>()).map(\.displayName), ["New"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)
        XCTAssertTrue(try target.fetch(FetchDescriptor<UserSettings>()).isEmpty, "Settings restore doesn't invent settings")
    }

    func testNonBackupFileGetsReadableMessage() {
        let error = Result { try BackupService.decode(Data("{}".utf8)) }
        guard case .failure(let failure) = error else { return XCTFail("expected a decoding error") }
        let message = MainActor.assumeIsolated { BackupRestoreService.message(for: failure, locale: Locale(identifier: "zh-Hans")) }
        XCTAssertEqual(message, "这不是从勤记导出的备份文件。")
    }

    @MainActor
    func testClockToggleClocksInThenOut() throws {
        let schema = Schema([
            UserSettings.self, Job.self, WageRate.self, PremiumRule.self,
            Shift.self, ShiftBreak.self, Payment.self, EmploymentDocument.self,
            CredentialReminder.self, VacationPeriod.self
        ])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
        let context = ModelContext(container)
        let job = Job(displayName: "A")
        context.insert(job)
        try context.save()
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        guard case .clockedIn(_, _, let created) = ClockService.toggle(context: context, now: start) else {
            return XCTFail("expected clock in")
        }
        XCTAssertTrue(created)
        // A second press straight away doesn't end the shift.
        guard case .alreadyClockedIn = ClockService.toggle(context: context, now: start.addingTimeInterval(30)) else {
            return XCTFail("expected the double-press guard")
        }
        guard case .clockedOut(_, let minutes) = ClockService.toggle(context: context, now: start.addingTimeInterval(2 * 3_600)) else {
            return XCTFail("expected clock out")
        }
        XCTAssertEqual(minutes, 120)
        let shift = try XCTUnwrap(try context.fetch(FetchDescriptor<Shift>()).first)
        XCTAssertTrue(shift.actualConfirmed)
        XCTAssertEqual(shift.status, .completed)
        XCTAssertNil(ClockService.openShift(in: [shift]))
    }

    /// The calendar only checks the shifts around a page; the result must match checking all of them.
    @MainActor
    func testCalendarBreachesMatchCheckingEveryShift() throws {
        let schema = Schema([Job.self, Shift.self, ShiftBreak.self, UserSettings.self, VacationPeriod.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
        let context = ModelContext(container)
        let calendar = Calendar.current
        let origin = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let jobID = UUID()
        var shifts: [Shift] = [], breaks: [ShiftBreak] = []
        for day in stride(from: 0, to: 365, by: 2) {
            // 22:00 to 04:00 or later, so shifts cross days, weeks and months.
            let start = calendar.date(byAdding: .hour, value: 22, to: calendar.date(byAdding: .day, value: day, to: origin)!)!
            let shift = Shift(jobID: jobID, scheduledStart: start, scheduledEnd: start.addingTimeInterval(Double(6 + day % 5) * 3_600))
            let pause = ShiftBreak(shiftID: shift.id, isActual: false, start: start.addingTimeInterval(3_600), end: start.addingTimeInterval(5_400))
            context.insert(shift); context.insert(pause)
            shifts.append(shift); breaks.append(pause)
        }
        let cancelled = Shift(jobID: jobID, scheduledStart: origin, scheduledEnd: origin.addingTimeInterval(8 * 3_600))
        cancelled.status = .cancelled
        context.insert(cancelled)
        let vacation = VacationPeriod(name: "Summer", startDate: calendar.date(byAdding: .day, value: 200, to: origin)!, endDate: calendar.date(byAdding: .day, value: 240, to: origin)!, allowedMinutesPerSevenDays: 20 * 60)
        context.insert(vacation)
        let settings = UserSettings()
        settings.workLimitEnabled = true
        settings.rollingSevenDayCheckEnabled = true
        settings.weeklyLimitMinutes = 25 * 60
        context.insert(settings)

        let data = CalendarData(shifts: [cancelled] + shifts, jobs: [], breaks: breaks, settings: settings, vacationPeriods: [vacation])
        XCTAssertEqual(data.entries.count, shifts.count)
        XCTAssertEqual(data.entries.first?.minutes, 330)

        var found = 0
        for month in 0..<12 {
            let range = calendar.withFirstWeekday(settings.weekStartDay).monthGridInterval(containing: calendar.date(byAdding: .month, value: month, to: origin)!)
            let standard = WorkLimitEngine.exceededIntervals(overlapping: range, shifts: data.intervals, limitMinutes: 25 * 60, weekStartDay: settings.weekStartDay, includeRollingSevenDays: true)
            let expected = WorkLimitEngine.applyingVacationOverrides(to: standard, overlapping: range, shifts: data.intervals, vacations: data.vacations)
            XCTAssertEqual(data.workLimitBreaches(overlapping: range), expected)
            found += expected.count
        }
        XCTAssertGreaterThan(found, 0)
    }
}
