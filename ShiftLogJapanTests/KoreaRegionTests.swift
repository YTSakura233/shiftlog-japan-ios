import XCTest
import Foundation
@testable import ShiftLogJapan

/// South Korea support (27.2): holidays, statutory premiums, the weekly holiday allowance, the
/// minimum wage, income thresholds, payslips and schedules, and the Korean localization.
final class KoreaRegionTests: XCTestCase {
    private var seoul: Calendar { KoreanHolidays.calendar }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 9) -> Date {
        seoul.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func md(_ month: Int, _ day: Int) -> KoreanHolidays.MonthDay { .init(month: month, day: day) }

    private func koreaContext(restWeekday: Int? = 1) -> StatutoryOvertimeContext {
        StatutoryOvertimeContext(restWeekday: restWeekday, rules: .korea, holidayName: "Holiday")
    }

    // MARK: - Region basics

    func testKoreaRegionBasics() {
        XCTAssertEqual(AppRegion(code: "kr"), .korea)
        XCTAssertEqual(AppRegion.korea.rawValue, "KR")
        XCTAssertEqual(AppRegion.korea.defaultCurrencyCode, "KRW")
        XCTAssertEqual(AppRegion.korea.timeZoneIdentifier, "Asia/Seoul")
        XCTAssertEqual(AppRegion.korea.key("disclaimer.full"), "disclaimer.full.kr")
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "ko_KR")), .korea)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "en_KR")), .korea)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "ko")), .korea)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "ko_JP")), .japan, "the device region wins over the language")
        XCTAssertTrue(AppRegion.korea.statutoryOvertimeOnForNewJobs)
        XCTAssertTrue(AppRegion.korea.deepNightPremiumOnForNewJobs)
        XCTAssertEqual(AppRegion.korea.defaultRestWeekdayForNewJobs, 1, "the weekly paid holiday is usually Sunday")
        XCTAssertEqual(AppRegion.chinaMainland.defaultRestWeekdayForNewJobs, StatutoryRestDay.nationalCalendar)
        XCTAssertEqual(AppRegion.japan.defaultRestWeekdayForNewJobs, 0)
        XCTAssertTrue(AppRegion.korea.hasWeeklyHolidayAllowance)
        XCTAssertFalse(AppRegion.japan.hasWeeklyHolidayAllowance)
    }

    func testKoreaPurposesDeductionsAndDocuments() {
        let purposes = Dictionary(uniqueKeysWithValues: AppRegion.korea.purposes.map { ($0.id, $0) })
        XCTAssertNil(purposes["kr.partTime"]?.weeklyLimitMinutes)
        XCTAssertEqual(purposes["kr.international"]?.weeklyLimitMinutes, 25 * 60)
        XCTAssertEqual(purposes["kr.languageStudent"]?.weeklyLimitMinutes, 20 * 60)
        XCTAssertEqual(purposes["kr.teen"]?.weeklyLimitMinutes, 35 * 60)
        XCTAssertNotNil(purposes["custom"])

        XCTAssertEqual(AppRegion.korea.deductionKinds, [.incomeTax, .residentTax, .pension, .healthInsurance, .employmentInsurance, .other])
        XCTAssertEqual(AppRegion.korea.deductionsShownByDefault, [.incomeTax, .residentTax])
        XCTAssertEqual(PaymentDeduction.residentTax.localizationKey(region: .korea), "payment.residentTax.kr")
        XCTAssertEqual(PaymentDeduction.pension.localizationKey(region: .korea), "payment.pension.kr")
        XCTAssertEqual(PaymentDeduction.other.localizationKey(region: .korea), "payment.otherDeductions")
        XCTAssertEqual(PaymentDeduction.residentTax.localizationKey(region: .japan), "payment.residentTax")

        XCTAssertEqual(AppRegion.korea.defaultCredentialType, .residencePeriod)
        XCTAssertTrue(AppRegion.korea.credentialTypes.contains(.alienRegistrationCard))
        XCTAssertTrue(AppRegion.korea.credentialTypes.contains(.partTimeWorkPermit))
        XCTAssertEqual(CredentialReminderType(rawValue: "partTimeWorkPermit"), .partTimeWorkPermit)
    }

    // MARK: - Holidays

    func testTwentyTwentySixHolidays() {
        let holidays = KoreanHolidays.holidays(in: 2026)
        // 18 holidays (Labour Day and Constitution Day included, the local election on 3 June) and
        // 4 substitute days.
        XCTAssertEqual(holidays.count, 22)
        XCTAssertEqual(holidays.values.filter { $0 == .substitute }.count, 4)
        XCTAssertEqual(holidays[md(2, 16)], .seollal)
        XCTAssertEqual(holidays[md(2, 18)], .seollal)
        XCTAssertEqual(holidays[md(3, 2)], .substitute, "Independence Movement Day is a Sunday")
        XCTAssertEqual(holidays[md(5, 1)], .labourDay)
        XCTAssertEqual(holidays[md(5, 24)], .buddhasBirthday)
        XCTAssertEqual(holidays[md(5, 25)], .substitute)
        XCTAssertEqual(holidays[md(6, 3)], .election)
        XCTAssertEqual(holidays[md(6, 6)], .memorialDay)
        XCTAssertNil(holidays[md(6, 8)], "Memorial Day has no substitute")
        XCTAssertEqual(holidays[md(7, 17)], .constitutionDay)
        XCTAssertEqual(holidays[md(8, 17)], .substitute)
        XCTAssertEqual(holidays[md(9, 25)], .chuseok)
        XCTAssertEqual(holidays[md(9, 26)], .chuseok)
        XCTAssertNil(holidays[md(9, 28)], "Chuseok on a Saturday has no substitute")
        XCTAssertEqual(holidays[md(10, 5)], .substitute, "National Foundation Day is a Saturday")
        XCTAssertEqual(holidays[md(12, 25)], .christmas)
    }

    func testTwentyTwentySevenSubstituteHolidays() {
        let holidays = KoreanHolidays.holidays(in: 2027)
        // Seollal 6–8 February with the 7th a Sunday: the substitute comes after the whole break.
        XCTAssertEqual(holidays[md(2, 6)], .seollal)
        XCTAssertEqual(holidays[md(2, 9)], .substitute)
        XCTAssertEqual(holidays[md(5, 3)], .substitute, "Labour Day on a Saturday, from 2026")
        XCTAssertEqual(holidays[md(5, 13)], .buddhasBirthday)
        XCTAssertEqual(holidays[md(7, 19)], .substitute)
        XCTAssertEqual(holidays[md(8, 16)], .substitute)
        XCTAssertEqual(holidays[md(9, 14)], .chuseok)
        XCTAssertEqual(holidays[md(10, 4)], .substitute)
        XCTAssertEqual(holidays[md(10, 11)], .substitute)
        XCTAssertEqual(holidays[md(12, 27)], .substitute)
        XCTAssertEqual(holidays.count, 24)
    }

    func testSubstituteRulesStartWhenTheLawGaveThem() {
        // Buddha's Birthday 2023 (27 May, a Saturday) was the first with a substitute.
        XCTAssertEqual(KoreanHolidays.holidays(in: 2023)[md(5, 27)], .buddhasBirthday)
        XCTAssertEqual(KoreanHolidays.holidays(in: 2023)[md(5, 29)], .substitute)
        // Christmas 2022 was a Sunday, before Christmas had a substitute.
        XCTAssertNil(KoreanHolidays.holidays(in: 2022)[md(12, 26)])
        // Liberation Day 2021 was the first national day with a substitute.
        XCTAssertEqual(KoreanHolidays.holidays(in: 2021)[md(8, 16)], .substitute)
        // Labour Day 2021 was a Saturday, before Labour Day had a substitute; still a paid holiday.
        XCTAssertEqual(KoreanHolidays.holidays(in: 2021)[md(5, 1)], .labourDay)
        XCTAssertNil(KoreanHolidays.holidays(in: 2021)[md(5, 3)])
        // Constitution Day was not a holiday before 2026.
        XCTAssertNil(KoreanHolidays.holidays(in: 2025)[md(7, 17)])
        XCTAssertEqual(KoreanHolidays.holidays(in: 2025)[md(1, 27)], .temporary)
        XCTAssertEqual(KoreanHolidays.holidays(in: 2025)[md(6, 3)], .election)
        XCTAssertTrue(KoreanHolidays.holidays(in: 2019).isEmpty)
    }

    func testOverlappingHolidaysGetASubstitute() {
        // 2028: Chuseok 2–4 October includes National Foundation Day on the 3rd.
        let holidays = KoreanHolidays.holidays(in: 2028)
        XCTAssertEqual(holidays[md(10, 2)], .chuseok)
        XCTAssertEqual(holidays[md(10, 4)], .chuseok)
        XCTAssertEqual(holidays[md(10, 5)], .substitute)
        // Seollal 2028 is 27 January in the Korean lunar calendar (26 in the Chinese one).
        XCTAssertEqual(holidays[md(1, 26)], .seollal)
        XCTAssertEqual(holidays[md(1, 28)], .seollal)
        XCTAssertNil(holidays[md(1, 25)])
    }

    func testCorrectedChineseCalendarMatchesTheKoreanOne() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Calendar.Identifier.dangi needs iOS 26") }
        var dangi = Calendar(identifier: .dangi)
        dangi.timeZone = seoul.timeZone
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = seoul.timeZone
        for year in KoreanHolidays.firstSupportedYear...KoreanHolidays.lastSupportedYear {
            for (month, lunarDay, from, days) in [(1, 1, (1, 15), 45), (4, 8, (4, 15), 50), (8, 15, (9, 1), 45)] {
                let korean = try XCTUnwrap(KoreanHolidays.searchLunarDate(month: month, day: lunarDay, gregorianYear: year, searchFrom: from, days: days, in: dangi))
                let parts = seoul.dateComponents([.month, .day], from: korean)
                let expected = KoreanHolidays.MonthDay(month: parts.month!, day: parts.day!)
                let corrected = KoreanHolidays.dangiCorrections[.init(year: year, month: month, day: lunarDay)]
                let fallback = try XCTUnwrap(KoreanHolidays.searchLunarDate(month: month, day: lunarDay, gregorianYear: year, searchFrom: from, days: days, in: chinese))
                let fallbackParts = seoul.dateComponents([.month, .day], from: fallback)
                let actual = corrected ?? KoreanHolidays.MonthDay(month: fallbackParts.month!, day: fallbackParts.day!)
                XCTAssertEqual(actual, expected, "lunar \(month)/\(lunarDay) in \(year)")
            }
        }
    }

    func testHolidayChecksUseKoreaTimeAndDayNotes() {
        // 23:30 on 24 September in Tokyo is the same instant in Seoul (UTC+9): Chuseok eve.
        XCTAssertTrue(AppRegion.korea.isPublicHoliday(day(2026, 9, 24, hour: 23)))
        XCTAssertFalse(AppRegion.korea.isPublicHoliday(day(2026, 9, 23, hour: 23)))
        XCTAssertTrue(AppRegion.korea.isNationalDayOff(day(2026, 3, 7)), "Saturday")
        XCTAssertFalse(AppRegion.korea.isNationalDayOff(day(2026, 3, 10)))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let chuseok = calendar.date(from: DateComponents(year: 2026, month: 9, day: 25))!
        let note = AppRegion.korea.dayNote(for: chuseok, locale: Locale(identifier: "ko"), calendar: calendar)
        XCTAssertEqual(note?.kind, .holiday)
        XCTAssertEqual(note?.title, "추석")
        XCTAssertNil(AppRegion.korea.dayNote(for: calendar.date(from: DateComponents(year: 2026, month: 9, day: 22))!, locale: Locale(identifier: "ko"), calendar: calendar))
    }

    // MARK: - Statutory premiums

    func testKoreaExtendedWorkIsPaidAtFiftyPercent() throws {
        let tuesday = day(2026, 3, 10)
        let result = try CalculationEngine.calculate(
            start: tuesday, end: tuesday.addingTimeInterval(10 * 3_600), breaks: [],
            hourlyRate: 10_000, premiums: [], overtime: koreaContext(), region: .korea, calendar: seoul
        )
        XCTAssertEqual(result.baseWage, 100_000)
        XCTAssertEqual(result.overtimeMinutes, 120)
        XCTAssertEqual(result.premiumWage, 10_000)
    }

    func testKoreaHolidayWorkRisesAfterEightHours() throws {
        // Hangul Day 2026 (a Friday): 10 hours, 8 at +50% and 2 at +100%.
        let hangulDay = day(2026, 10, 9, hour: 8)
        let result = try CalculationEngine.calculate(
            start: hangulDay, end: hangulDay.addingTimeInterval(10 * 3_600), breaks: [],
            hourlyRate: 10_000, premiums: [], overtime: koreaContext(), region: .korea, calendar: seoul
        )
        XCTAssertEqual(result.holidayMinutes, 600)
        XCTAssertEqual(result.premiumWage, 60_000)
        XCTAssertEqual(result.countedWeekMinutes, 0, "holiday work isn't extended work")

        // Work earlier the same holiday counts towards the 8 hours.
        var later = koreaContext()
        later.priorHolidayWorkMinutes = 6 * 60
        let second = try CalculationEngine.calculate(
            start: hangulDay.addingTimeInterval(11 * 3_600), end: hangulDay.addingTimeInterval(15 * 3_600), breaks: [],
            hourlyRate: 10_000, premiums: [], overtime: later, region: .korea, calendar: seoul
        )
        XCTAssertEqual(second.premiumWage, 30_000, "2 h at +50% and 2 h at +100%")
    }

    func testKoreaWeeklyHolidayAndSaturdays() throws {
        // The weekly paid holiday (Sunday) is holiday work: +50%.
        let sunday = day(2026, 3, 8)
        let rest = try CalculationEngine.calculate(
            start: sunday, end: sunday.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 10_000, premiums: [], overtime: koreaContext(), region: .korea, calendar: seoul
        )
        XCTAssertEqual(rest.restDayMinutes, 240)
        XCTAssertEqual(rest.premiumWage, 20_000)

        // Saturday is an unpaid day off, not a holiday: it counts towards the 40 hours.
        let saturday = day(2026, 3, 7)
        var context = koreaContext()
        context.priorWeekMinutes = 40 * 60
        let overWeek = try CalculationEngine.calculate(
            start: saturday, end: saturday.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 10_000, premiums: [], overtime: context, region: .korea, calendar: seoul
        )
        XCTAssertEqual(overWeek.restDayMinutes, 0)
        XCTAssertEqual(overWeek.overtimeMinutes, 240)
        XCTAssertEqual(overWeek.premiumWage, 20_000)
    }

    func testKoreaNightPremium() throws {
        let night = AppRegion.korea.nightPremium
        XCTAssertEqual(night.name, PremiumRuleNames.koreanNight)
        XCTAssertEqual(night.startMinutes, 22 * 60)
        XCTAssertEqual(night.endMinutes, 6 * 60)
        XCTAssertEqual(night.rate, Decimal(string: "0.5"))
        XCTAssertEqual(AppRegion.japan.nightPremium.name, PremiumRuleNames.deepNight)
        XCTAssertTrue(PremiumRuleNames.nightPremiums.contains(night.name))

        let spec = PremiumSpec(name: night.name, startMinutesFromMidnight: night.startMinutes, endMinutesFromMidnight: night.endMinutes, percentage: night.rate)
        let start = day(2026, 3, 10, hour: 21)
        let result = try CalculationEngine.calculate(
            start: start, end: start.addingTimeInterval(9 * 3_600), breaks: [],
            hourlyRate: 10_000, premiums: [spec], region: .korea, calendar: seoul
        )
        XCTAssertEqual(result.premiumMinutes[night.name], 8 * 60, "22:00–06:00")
        XCTAssertEqual(result.premiumWage, 40_000)
    }

    func testWageBatchCarriesHolidayHoursAcrossShifts() {
        let job = Job(displayName: "Cafe")
        job.statutoryOvertimeEnabled = true
        job.statutoryRestWeekday = 1
        let rate = WageRate(jobID: job.id, hourlyAmount: 10_000)
        let first = Shift(jobID: job.id, scheduledStart: day(2026, 10, 9, hour: 8), scheduledEnd: day(2026, 10, 9, hour: 14))
        let second = Shift(jobID: job.id, scheduledStart: day(2026, 10, 9, hour: 15), scheduledEnd: day(2026, 10, 9, hour: 19))
        let data = WageBatch.Data(
            jobs: [job], shifts: [first, second], breaks: [], rates: [rate], premiumRules: [],
            weekStartDay: 2, currencyFractionDigits: 0, locale: Locale(identifier: "ko"), region: .korea
        )
        let rows = WageBatch.calculate(data, interval: DateInterval(start: day(2026, 10, 9, hour: 0), end: day(2026, 10, 10, hour: 0)), source: .scheduled, calendar: seoul)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].1.premiumWage, 30_000)
        XCTAssertEqual(rows[1].1.premiumWage, 30_000, "2 h at +50% then 2 h at +100%")
        XCTAssertEqual(rows[1].1.appliedRuleNames, [AppLocalization.string("premium.statutoryHoliday.kr", defaultValue: "", locale: Locale(identifier: "ko"))])
    }

    // MARK: - Weekly holiday allowance

    func testWeeklyHolidayAllowanceAmounts() {
        XCTAssertEqual(WeeklyHolidayAllowance.amount(minutes: 14 * 60 + 59, hourlyRate: 10_700), 0)
        XCTAssertEqual(WeeklyHolidayAllowance.amount(minutes: 15 * 60, hourlyRate: 10_700), 32_100)
        XCTAssertEqual(WeeklyHolidayAllowance.amount(minutes: 20 * 60, hourlyRate: 10_700), 42_800)
        XCTAssertEqual(WeeklyHolidayAllowance.amount(minutes: 40 * 60, hourlyRate: 10_700), 85_600)
        XCTAssertEqual(WeeklyHolidayAllowance.amount(minutes: 52 * 60, hourlyRate: 10_700), 85_600, "at most 8 hours")
    }

    func testWeeklyHolidayAllowanceForAMonth() {
        let job = Job(displayName: "Cafe")
        let rate = WageRate(jobID: job.id, hourlyAmount: 10_000)
        var shifts: [Shift] = []
        // Monday-start weeks. Week of 26 Oct–1 Nov 2026: 4 × 5 h = 20 h, ending in November.
        // Week of 2–8 Nov: 3 × 4 h = 12 h, below 15 h. Week of 30 Nov–6 Dec: ends in December.
        for (d, hours) in [(26, 5), (27, 5), (28, 5), (29, 5)] {
            shifts.append(Shift(jobID: job.id, scheduledStart: day(2026, 10, d, hour: 10), scheduledEnd: day(2026, 10, d, hour: 10 + hours)))
        }
        for d in [2, 3, 4] {
            shifts.append(Shift(jobID: job.id, scheduledStart: day(2026, 11, d, hour: 10), scheduledEnd: day(2026, 11, d, hour: 14)))
        }
        for d in [30] {
            shifts.append(Shift(jobID: job.id, scheduledStart: day(2026, 11, d, hour: 10), scheduledEnd: day(2026, 11, d, hour: 20)))
        }
        for d in [1, 2] {
            shifts.append(Shift(jobID: job.id, scheduledStart: day(2026, 12, d, hour: 10), scheduledEnd: day(2026, 12, d, hour: 20)))
        }
        let absent = Shift(jobID: job.id, scheduledStart: day(2026, 11, 5, hour: 10), scheduledEnd: day(2026, 11, 5, hour: 20), status: .absent)
        shifts.append(absent)
        let data = WageBatch.Data(
            jobs: [job], shifts: shifts, breaks: [], rates: [rate], premiumRules: [],
            weekStartDay: 2, currencyFractionDigits: 0, locale: Locale(identifier: "ko"), region: .korea
        )
        let november = DateInterval(start: day(2026, 11, 1, hour: 0), end: day(2026, 12, 1, hour: 0))
        let weeks = WageBatch.weeklyHolidayAllowances(data, interval: november, source: .scheduled, calendar: seoul)
        XCTAssertEqual(weeks.count, 1)
        XCTAssertEqual(weeks.first?.minutes, 20 * 60, "the week counts in full, October days included")
        XCTAssertEqual(weeks.first?.amount, 40_000)

        let december = DateInterval(start: day(2026, 12, 1, hour: 0), end: day(2027, 1, 1, hour: 0))
        let decemberWeeks = WageBatch.weeklyHolidayAllowances(data, interval: december, source: .scheduled, calendar: seoul)
        XCTAssertEqual(decemberWeeks.first?.minutes, 30 * 60)
        XCTAssertEqual(decemberWeeks.first?.amount, 60_000)
    }

    // MARK: - Minimum wage and thresholds

    func testKoreaMinimumWage() {
        let catalog = MinimumWageCatalog()
        let code = MinimumWageCatalog.effectiveCode("", region: .korea)
        XCTAssertEqual(code, "KR")
        XCTAssertEqual(MinimumWageCatalog.effectiveCode("", region: .japan), "")
        XCTAssertEqual(MinimumWageCatalog.effectiveCode("JP-13", region: .korea), "JP-13", "a saved place is kept")
        XCTAssertEqual(MinimumWageCatalog.subdivisions(for: .korea).count, 1)
        XCTAssertEqual(catalog.record(prefectureCode: code, on: day(2026, 12, 31, hour: 23))?.hourlyAmount, 10_320)
        XCTAssertEqual(catalog.record(prefectureCode: code, on: day(2027, 1, 1, hour: 0))?.hourlyAmount, 10_700)
        XCTAssertEqual(catalog.record(prefectureCode: code, on: day(2027, 1, 1, hour: 0))?.monthlyAmount, 2_236_300)
        XCTAssertEqual(catalog.record(prefectureCode: code, on: day(2025, 6, 1))?.hourlyAmount, 10_030)
        let reference = day(2027, 3, 1)
        XCTAssertEqual(catalog.assess(prefectureCode: code, hourlyAmount: 10_500, on: reference, referenceDate: reference),
                       .below(catalog.record(prefectureCode: code, on: reference)!))
        if case .compliant = catalog.assess(prefectureCode: code, hourlyAmount: 10_700, on: reference, referenceDate: reference) {} else {
            XCTFail("10,700 won meets the 2027 minimum")
        }
        XCTAssertEqual(MinimumWageCatalog.koreaNationwide.localizedName(locale: Locale(identifier: "ko")), "전국")
        XCTAssertEqual(MinimumWageCatalog.koreaNationwide.localizedName(locale: Locale(identifier: "en")), "Nationwide")
    }

    func testKoreanIncomeThresholds() {
        let walls = IncomeWallCatalog.walls(for: 2026, region: .korea)
        XCTAssertEqual(walls.map(\.amount), [5_000_000, 20_000_000])
        XCTAssertTrue(walls.allSatisfy { $0.region == .korea && $0.basis == .taxableSalary })
        XCTAssertEqual(IncomeWallCatalog.checkedAt(for: .korea), IncomeWallCatalog.koreaCheckedAt)
        XCTAssertTrue(IncomeWallCatalog.walls(for: 2026, region: .japan).allSatisfy { $0.region == .japan })
    }

    // MARK: - Payslips and schedules

    func testKoreanPayslipFields() {
        let text = """
        2026년 11월 급여명세서
        지급합계 1,234,000원
        소득세 10,350
        지방소득세 1,030
        국민연금 55,530
        건강보험 43,740
        고용보험
        11,100
        실지급액 ₩1,112,250
        """
        let fields = PayslipFieldMapper.map(text)
        XCTAssertEqual(fields.gross, 1_234_000)
        XCTAssertEqual(fields.incomeTax, 10_350, "not the local income tax line")
        XCTAssertEqual(fields.residentTax, 1_030)
        XCTAssertEqual(fields.pension, 55_530)
        XCTAssertEqual(fields.healthInsurance, 43_740)
        XCTAssertEqual(fields.employmentInsurance, 11_100)
        XCTAssertEqual(fields.received, 1_112_250)

        // A payslip listing local income tax first still finds the income tax line.
        let reversed = PayslipFieldMapper.map("지방소득세 300\n소득세 3,000")
        XCTAssertEqual(reversed.incomeTax, 3_000)
        XCTAssertEqual(reversed.residentTax, 300)
    }

    func testKoreanScheduleText() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let reference = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let lines = [
            "12월 근무표",
            "12월 5일 (토) 18:00~22:00",
            "2026년 12월 6일 10시-15시 30분",
            "7일(월) 22시~익일 5시",
            "8(화) 9:30-14:00"
        ]
        let drafts = ScheduleTextParser.parse(lines, reference: reference, calendar: calendar)
        func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
        }
        XCTAssertEqual(drafts.map(\.start), [at(5, 18), at(6, 10), at(7, 22), at(8, 9, 30)])
        XCTAssertEqual(drafts.map(\.end), [at(5, 22), at(6, 15, 30), at(8, 5), at(8, 14)])
    }

    // MARK: - Localization

    func testKoreanLanguageIsSupported() {
        XCTAssertTrue(AppLanguage.allCases.contains(.korean))
        XCTAssertEqual(AppLanguage.korean.nativeName, "한국어")
        XCTAssertEqual(AppLanguage.preferred(for: Locale(identifier: "ko_KR")), .korean)
        XCTAssertEqual(AppLocalization.supportedResource(for: Locale(identifier: "ko-KR")), "ko")
        XCTAssertEqual(AppLocalization.string("tab.earnings", defaultValue: "", locale: Locale(identifier: "ko")), "수입")
        XCTAssertEqual(AppRegion.korea.localizedName(locale: Locale(identifier: "ko")), "대한민국")
        XCTAssertEqual(AppRegion.korea.localizedName(locale: Locale(identifier: "zh-Hans")), "韩国")
    }

    /// Every language has every key, and every key the Korea region looks up exists in each.
    func testEveryLanguageHasTheSameKeys() throws {
        func keys(_ language: String) throws -> Set<String> {
            let path = try XCTUnwrap(Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language), language)
            let table = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String], language)
            return Set(table.keys)
        }
        let english = try keys("en")
        for language in ["ja", "zh-Hans", "zh-Hant", "ko"] {
            let other = try keys(language)
            XCTAssertEqual(english.subtracting(other), [], "missing in \(language)")
            XCTAssertEqual(other.subtracting(english), [], "extra in \(language)")
        }
        let regionBases = [
            "disclaimer.full", "document.share.warning", "job.deepNight", "job.holidayPremium.detail", "job.prefecture",
            "job.restDay", "job.rounding.down.warning", "job.statutoryOvertime.detail", "minimumWage.selectPrefecture",
            "payslip.footer", "wall.card.title", "wall.disclaimer", "wall.projection.explain", "wall.title", "risk.save.message"
        ]
        for region in AppRegion.allCases {
            XCTAssertTrue(english.contains("region.\(region.keySuffix)"))
            XCTAssertTrue(english.contains("onboarding.region.detail.\(region.keySuffix)"))
            for base in regionBases { XCTAssertTrue(english.contains(region.key(base)), region.key(base)) }
            for purpose in region.purposes {
                XCTAssertTrue(english.contains(purpose.titleKey), purpose.titleKey)
                if let detail = purpose.detailKey { XCTAssertTrue(english.contains(detail), detail) }
            }
            for wall in IncomeWallCatalog.walls(for: 2026, region: region) {
                XCTAssertTrue(english.contains(wall.titleKey) && english.contains(wall.detailKey), wall.id)
            }
        }
        for holiday in KoreanHolidays.Holiday.allCases {
            XCTAssertTrue(english.contains(holiday.localizationKey), holiday.localizationKey)
        }
    }
}
