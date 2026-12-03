import XCTest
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
        XCTAssertEqual(current.version, 5)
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
        XCTAssertEqual(AppConfiguration.websiteURL.host, "ytsakura233.github.io")
    }

    func testAppTargetsContainNoNetworkingSDKAndOnlyAllowExplicitSupportLinks() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let productRoots = ["ShiftLogJapan", "ShiftLogWidget"].map { repository.appendingPathComponent($0, isDirectory: true) }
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
}
