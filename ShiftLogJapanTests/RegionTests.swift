import XCTest
import Foundation
@testable import ShiftLogJapan

/// Mainland China support and the region layer (27.1).
final class RegionTests: XCTestCase {
    private var shanghai: Calendar { ChineseHolidays.calendar }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 9) -> Date {
        shanghai.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: - Region basics

    func testRegionCodesDefaultToJapan() {
        XCTAssertEqual(AppRegion(code: nil), .japan)
        XCTAssertEqual(AppRegion(code: ""), .japan)
        XCTAssertEqual(AppRegion(code: "xx"), .japan)
        XCTAssertEqual(AppRegion(code: "cn"), .chinaMainland)
        XCTAssertEqual(UserSettings().region, .japan, "stores from before regions existed are Japan")
    }

    func testPreferredRegionFollowsDeviceRegionThenLanguage() {
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "zh_CN")), .chinaMainland)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "en_CN")), .chinaMainland)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "zh-Hans_JP")), .japan)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "ja_JP")), .japan)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "zh-Hans")), .chinaMainland)
        XCTAssertEqual(AppRegion.preferred(for: Locale(identifier: "en_US")), .japan)
    }

    func testRegionDefaults() {
        XCTAssertEqual(AppRegion.chinaMainland.defaultCurrencyCode, "CNY")
        XCTAssertEqual(AppRegion.japan.defaultCurrencyCode, "JPY")
        XCTAssertEqual(AppRegion.japan.key("disclaimer.full"), "disclaimer.full")
        XCTAssertEqual(AppRegion.chinaMainland.key("disclaimer.full"), "disclaimer.full.cn")
        XCTAssertEqual(AppRegion.chinaMainland.purposes.first { $0.id == "cn.partTime" }?.weeklyLimitMinutes, 24 * 60)
        XCTAssertEqual(AppRegion.chinaMainland.purposes.first { $0.id == "cn.international" }?.weeklyLimitMinutes, 8 * 60)
        XCTAssertNil(AppRegion.chinaMainland.purposes.first { $0.id == "cn.shift" }?.weeklyLimitMinutes)
        XCTAssertEqual(AppRegion.chinaMainland.defaultVacationMinutesPerSevenDays, 16 * 60)
        XCTAssertTrue(AppRegion.chinaMainland.deductionKinds.contains(.housingFund))
        XCTAssertFalse(AppRegion.chinaMainland.deductionKinds.contains(.residentTax))
        XCTAssertEqual(PaymentDeduction.employmentInsurance.localizationKey(region: .chinaMainland), "payment.employmentInsurance.cn")
        XCTAssertEqual(PaymentDeduction.housingFund.localizationKey(region: .chinaMainland), "payment.housingFund")
        XCTAssertEqual(AppRegion.chinaMainland.defaultCredentialType, .residencePermit)
    }

    func testLimitThresholdsScaleWithTheLimit() {
        XCTAssertEqual(LimitThresholds.defaults(forLimit: 28 * 60).caution, 24 * 60)
        XCTAssertEqual(LimitThresholds.defaults(forLimit: 28 * 60).warning, 26 * 60)
        let eight = LimitThresholds.defaults(forLimit: 8 * 60)
        XCTAssertEqual(eight.caution, 6 * 60 + 45)
        XCTAssertEqual(eight.warning, 7 * 60 + 30)
        let tiny = LimitThresholds.defaults(forLimit: 60)
        XCTAssertLessThanOrEqual(tiny.caution, tiny.warning)
        XCTAssertLessThanOrEqual(tiny.warning, 60)
    }

    // MARK: - Holidays

    func testStatutoryHolidaysFollowTheRuleChanges() {
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2024).count, 11)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2025).count, 13)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2030).count, 13)
        // In 2031 Mid-Autumn falls on 1 October, so the two share a day.
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2031).count, 12)
        XCTAssertTrue(ChineseHolidays.statutoryHolidays(in: 2019).isEmpty)
        // Lunar new year's eve became a statutory holiday in 2025, as did 2 May.
        XCTAssertFalse(ChineseHolidays.isStatutoryHoliday(day(2024, 2, 9)))
        XCTAssertTrue(ChineseHolidays.isStatutoryHoliday(day(2024, 2, 10)))
        XCTAssertTrue(ChineseHolidays.isStatutoryHoliday(day(2025, 1, 28)))
        XCTAssertTrue(ChineseHolidays.isStatutoryHoliday(day(2025, 5, 2)))
        XCTAssertFalse(ChineseHolidays.isStatutoryHoliday(day(2024, 5, 2)))
    }

    func testLunarAndSolarTermFestivals() {
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2026)[.init(month: 2, day: 16)], .springFestival)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2026)[.init(month: 2, day: 19)], .springFestival)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2026)[.init(month: 6, day: 19)], .dragonBoat)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2026)[.init(month: 9, day: 25)], .midAutumn)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2027)[.init(month: 2, day: 5)], .springFestival)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2027)[.init(month: 6, day: 9)], .dragonBoat)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2027)[.init(month: 9, day: 15)], .midAutumn)
        XCTAssertEqual(ChineseHolidays.statutoryHolidays(in: 2025)[.init(month: 10, day: 6)], .midAutumn)
        XCTAssertEqual((2020...2027).map(ChineseHolidays.qingmingDay), [4, 4, 5, 5, 4, 4, 5, 5])
    }

    func testOfficialArrangementForTwentyTwentySix() {
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 1, 1)), .statutoryHoliday(.newYear))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 1, 3)), .holidayBreak(.newYear))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 1, 4)), .makeupWorkday(.newYear))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 2, 14)), .makeupWorkday(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 2, 15)), .holidayBreak(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 2, 17)), .statutoryHoliday(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 2, 23)), .holidayBreak(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 2, 28)), .makeupWorkday(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 5, 9)), .makeupWorkday(.labourDay))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 9, 20)), .makeupWorkday(.nationalDay))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 10, 3)), .statutoryHoliday(.nationalDay))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 10, 7)), .holidayBreak(.nationalDay))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 10, 10)), .makeupWorkday(.nationalDay))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 3, 7)), .weekend)
        XCTAssertEqual(ChineseHolidays.dayKind(day(2026, 3, 9)), .workday)
        XCTAssertTrue(ChineseHolidays.isDayOff(day(2026, 10, 5)))
        XCTAssertFalse(ChineseHolidays.isDayOff(day(2026, 9, 20)))
    }

    func testOfficialArrangementForTwentyTwentySeven() {
        XCTAssertTrue(ChineseHolidays.hasOfficialSchedule(for: 2027))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 1, 31)), .makeupWorkday(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 2, 13)), .holidayBreak(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 2, 14)), .makeupWorkday(.springFestival))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 4, 3)), .holidayBreak(.qingming))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 4, 5)), .statutoryHoliday(.qingming))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 5, 8)), .makeupWorkday(.labourDay))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 9, 26)), .makeupWorkday(.nationalDay))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2027, 10, 9)), .makeupWorkday(.nationalDay))
    }

    func testYearsWithoutANoticeStillKnowStatutoryHolidays() {
        XCTAssertFalse(ChineseHolidays.hasOfficialSchedule(for: 2028))
        XCTAssertEqual(ChineseHolidays.dayKind(day(2028, 10, 2)), .statutoryHoliday(.nationalDay))
        // 2028-10-07 is a Saturday: an ordinary weekend while the arrangement is unknown.
        XCTAssertEqual(ChineseHolidays.dayKind(day(2028, 10, 7)), .weekend)
    }

    func testHolidayChecksUseChinaTimeWhateverTheDeviceZone() {
        // 2026-10-01 00:30 in Shanghai is still 30 September in UTC.
        let justAfterMidnight = shanghai.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 0, minute: 30))!
        XCTAssertTrue(ChineseHolidays.isStatutoryHoliday(justAfterMidnight))
    }

    func testRegionDayNotes() {
        let locale = Locale(identifier: "zh-Hans")
        XCTAssertEqual(AppRegion.chinaMainland.dayNote(for: day(2026, 10, 1), locale: locale)?.kind, .holiday)
        XCTAssertEqual(AppRegion.chinaMainland.dayNote(for: day(2026, 10, 5), locale: locale)?.kind, .dayOff)
        XCTAssertEqual(AppRegion.chinaMainland.dayNote(for: day(2026, 9, 20), locale: locale)?.kind, .makeupWorkday)
        XCTAssertNil(AppRegion.chinaMainland.dayNote(for: day(2026, 3, 7), locale: locale))
        XCTAssertNotNil(AppRegion.japan.dayNote(for: day(2026, 11, 3), locale: locale))
        XCTAssertNil(AppRegion.chinaMainland.dayNote(for: day(2026, 11, 3), locale: locale))
    }

    // MARK: - Statutory overtime (劳动法 第四十四条)

    private func chinaContext(nationalRestDays: Bool = true) -> StatutoryOvertimeContext {
        StatutoryOvertimeContext(
            rules: .chinaMainland,
            followsNationalCalendar: nationalRestDays,
            holidayName: "Holiday"
        )
    }

    func testChinaExtendedHoursArePaidAtOneHundredFiftyPercent() throws {
        let tuesday = day(2026, 3, 10)
        let result = try CalculationEngine.calculate(
            start: tuesday, end: tuesday.addingTimeInterval(10 * 3_600), breaks: [],
            hourlyRate: 25, premiums: [], currencyFractionDigits: 2,
            overtime: chinaContext(), region: .chinaMainland, calendar: shanghai
        )
        XCTAssertEqual(result.baseWage, 250)
        XCTAssertEqual(result.overtimeMinutes, 120)
        XCTAssertEqual(result.premiumWage, 25)
        XCTAssertEqual(result.total, 275)
    }

    func testChinaStatutoryHolidayIsPaidAtThreeHundredPercent() throws {
        let nationalDay = day(2026, 10, 1)
        let result = try CalculationEngine.calculate(
            start: nationalDay, end: nationalDay.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 25, premiums: [], currencyFractionDigits: 2,
            overtime: chinaContext(), region: .chinaMainland, calendar: shanghai
        )
        XCTAssertEqual(result.holidayMinutes, 240)
        XCTAssertEqual(result.restDayMinutes, 0)
        XCTAssertEqual(result.premiumWage, 200)
        XCTAssertEqual(result.total, 300, "100% base + 200% premium")
        XCTAssertEqual(result.countedWeekMinutes, 0, "holiday hours don't count towards 40 a week")
    }

    func testChinaRestDaysFollowTheNationalCalendar() throws {
        // A moved weekend day inside the National Day break: a rest day, 200%.
        let breakDay = day(2026, 10, 5)
        let rest = try CalculationEngine.calculate(
            start: breakDay, end: breakDay.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 25, premiums: [], currencyFractionDigits: 2,
            overtime: chinaContext(), region: .chinaMainland, calendar: shanghai
        )
        XCTAssertEqual(rest.restDayMinutes, 240)
        XCTAssertEqual(rest.premiumWage, 100)

        // A Sunday worked to make up for the break is an ordinary workday.
        let makeup = day(2026, 9, 20)
        let workday = try CalculationEngine.calculate(
            start: makeup, end: makeup.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 25, premiums: [], currencyFractionDigits: 2,
            overtime: chinaContext(), region: .chinaMainland, calendar: shanghai
        )
        XCTAssertEqual(workday.restDayMinutes, 0)
        XCTAssertEqual(workday.premiumWage, 0)
        XCTAssertEqual(workday.countedWeekMinutes, 240)

        // Without the national calendar, only the chosen weekday is a rest day.
        let saturday = day(2026, 3, 7)
        var weekdayOnly = chinaContext(nationalRestDays: false)
        weekdayOnly.restWeekday = 1
        let notRest = try CalculationEngine.calculate(
            start: saturday, end: saturday.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 25, premiums: [], currencyFractionDigits: 2,
            overtime: weekdayOnly, region: .chinaMainland, calendar: shanghai
        )
        XCTAssertEqual(notRest.restDayMinutes, 0)
    }

    func testCalendarDayNotesUseTheDisplayedDayNotTheInstant() {
        // A month grid in Tokyo hands over Tokyo midnights, which are still the previous evening
        // in Beijing; the badge must stay on the day the grid shows.
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let locale = Locale(identifier: "zh-Hans")
        func midnight(_ m: Int, _ d: Int) -> Date { tokyo.date(from: DateComponents(year: 2027, month: m, day: d))! }
        XCTAssertEqual(AppRegion.chinaMainland.dayNote(for: midnight(1, 31), locale: locale, calendar: tokyo)?.kind, .makeupWorkday)
        XCTAssertNil(AppRegion.chinaMainland.dayNote(for: midnight(2, 1), locale: locale, calendar: tokyo))
        XCTAssertEqual(AppRegion.chinaMainland.dayNote(for: midnight(2, 5), locale: locale, calendar: tokyo)?.kind, .holiday)
        XCTAssertEqual(AppRegion.chinaMainland.dayNote(for: midnight(2, 14), locale: locale, calendar: tokyo)?.kind, .makeupWorkday)
        XCTAssertNil(AppRegion.chinaMainland.dayNote(for: midnight(2, 15), locale: locale, calendar: tokyo))

        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let culture = losAngeles.date(from: DateComponents(year: 2026, month: 11, day: 3))!
        XCTAssertEqual(AppRegion.japan.dayNote(for: culture, locale: locale, calendar: losAngeles)?.kind, .holiday)
    }

    func testJapaneseRulesAreUnchangedByTheRegionLayer() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 2026-11-03 is a Japanese holiday but Japan sets no statutory holiday rate.
        let culture = tokyo.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 9))!
        let result = try CalculationEngine.calculate(
            start: culture, end: culture.addingTimeInterval(4 * 3_600), breaks: [],
            hourlyRate: 1_200, premiums: [], overtime: StatutoryOvertimeContext(), calendar: tokyo
        )
        XCTAssertEqual(result.holidayMinutes, 0)
        XCTAssertEqual(result.premiumWage, 0)
    }

    func testHolidayPremiumRulesUseTheRegionsHolidays() throws {
        let rule = PremiumSpec(name: "Holiday", percentage: Decimal(string: "0.5")!, holidaysOnly: true)
        let nationalDay = day(2026, 10, 1)
        let china = try CalculationEngine.calculate(
            start: nationalDay, end: nationalDay.addingTimeInterval(3_600), breaks: [],
            hourlyRate: 20, premiums: [rule], currencyFractionDigits: 2, region: .chinaMainland, calendar: shanghai
        )
        XCTAssertEqual(china.premiumWage, 10)

        // Japan's Culture Day isn't a holiday in China.
        let culture = day(2026, 11, 3)
        let notHoliday = try CalculationEngine.calculate(
            start: culture, end: culture.addingTimeInterval(3_600), breaks: [],
            hourlyRate: 20, premiums: [rule], currencyFractionDigits: 2, region: .chinaMainland, calendar: shanghai
        )
        XCTAssertEqual(notHoliday.premiumWage, 0)
    }

    // MARK: - Minimum wage

    func testChineseMinimumWageBands() {
        let catalog = MinimumWageCatalog()
        XCTAssertEqual(MinimumWageCatalog.chineseProvinces.count, 32, "31 provinces plus Shenzhen")
        XCTAssertEqual(Set(MinimumWageCatalog.chineseProvinces.map(\.code)).count, 32)
        for province in MinimumWageCatalog.chineseProvinces {
            XCTAssertFalse(catalog.tiers(prefectureCode: province.code).isEmpty, province.code)
        }
        XCTAssertEqual(catalog.tiers(prefectureCode: "CN-GD").map(\.hourlyAmount), [Decimal(string: "25.4")!, Decimal(string: "21.9")!, Decimal(string: "20.2")!])
        XCTAssertEqual(catalog.tiers(prefectureCode: "CN-AH").count, 4)
        XCTAssertEqual(catalog.record(prefectureCode: "CN-BJ", on: Date())?.hourlyAmount, Decimal(string: "27.7")!)
        XCTAssertEqual(catalog.record(prefectureCode: "CN-SH", on: Date())?.monthlyAmount, 2_740)
        // A band the place doesn't have falls back to its lowest.
        XCTAssertEqual(catalog.record(prefectureCode: "CN-HI", tier: 3, on: Date())?.hourlyAmount, Decimal(string: "18.4")!)

        let reference = ChineseHolidays.calendar.date(from: DateComponents(year: 2026, month: 12, day: 4))!
        if case .below(let record) = catalog.assess(prefectureCode: "CN-GD", tier: 2, hourlyAmount: 21, on: reference, referenceDate: reference) {
            XCTAssertEqual(record.hourlyAmount, Decimal(string: "21.9")!)
        } else {
            XCTFail("21 yuan is below Guangdong band 2")
        }
        if case .compliant = catalog.assess(prefectureCode: "CN-GD", tier: 3, hourlyAmount: 21, on: reference, referenceDate: reference) {} else {
            XCTFail("21 yuan meets Guangdong band 3")
        }
        // The Japanese table sits alongside: Tokyo's FY2026 amount is in force on that day.
        XCTAssertEqual(catalog.record(prefectureCode: "JP-13", on: reference)?.hourlyAmount, 1_280)
        XCTAssertEqual(MinimumWageCatalog.subdivision(code: "CN-GD-SZ")?.region, .chinaMainland)
        XCTAssertEqual(MinimumWageCatalog.subdivision(code: "JP-13")?.region, .japan)
    }

    func testProvinceNamesFollowTheAppLanguage() {
        let guangdong = MinimumWageCatalog.subdivision(code: "CN-GD")!
        XCTAssertEqual(guangdong.localizedName(locale: Locale(identifier: "zh-Hans")), "广东省")
        XCTAssertEqual(guangdong.localizedName(locale: Locale(identifier: "zh-Hant")), "廣東省")
        XCTAssertEqual(guangdong.localizedName(locale: Locale(identifier: "en")), "Guangdong")
    }

    // MARK: - Income thresholds

    func testChineseIncomeThresholds() {
        let walls = IncomeWallCatalog.walls(for: 2026, region: .chinaMainland)
        XCTAssertEqual(walls.map(\.amount), [60_000, 120_000])
        XCTAssertTrue(walls.allSatisfy { $0.region == .chinaMainland })
        XCTAssertFalse(IncomeWallCatalog.walls(for: 2026).contains { $0.region == .chinaMainland })
        XCTAssertEqual(IncomeWallCatalog.walls(for: 2026), IncomeWallCatalog.walls(for: 2026, region: .japan))
    }

    // MARK: - Payslips and backups

    func testChinesePayslipFields() {
        let text = """
        工资条 2026年11月
        应发工资 3,456.50
        个人所得税 12.30
        养老保险 200.00
        医疗保险 50
        失业保险 10
        住房公积金
        300
        实发工资 2,884.20元
        """
        let fields = PayslipFieldMapper.map(text)
        XCTAssertEqual(fields.gross, Decimal(string: "3456.50"))
        XCTAssertEqual(fields.incomeTax, Decimal(string: "12.30"))
        XCTAssertEqual(fields.pension, 200)
        XCTAssertEqual(fields.healthInsurance, 50)
        XCTAssertEqual(fields.employmentInsurance, 10)
        XCTAssertEqual(fields.housingFund, 300)
        XCTAssertEqual(fields.received, Decimal(string: "2884.20"))
        XCTAssertNil(fields.residentTax)
    }

    func testBackupKeepsRegionBandAndHousingFund() throws {
        let settings = UserSettings()
        settings.region = .chinaMainland
        let job = Job(displayName: "Shop")
        job.prefectureCode = "CN-GD"
        job.minimumWageTier = 3
        job.statutoryRestWeekday = StatutoryRestDay.nationalCalendar
        let payment = Payment(jobID: job.id, periodStart: Date(), periodEnd: Date())
        payment.housingFund = 120

        let payload = try BackupService.decode(BackupService.encode(
            settings: [settings], jobs: [job], rates: [], rules: [], shifts: [], breaks: [], payments: [payment]
        ))
        XCTAssertEqual(payload.version, 6)
        XCTAssertEqual(payload.settings.first?.regionCode, "CN")
        XCTAssertEqual(payload.jobs.first?.minimumWageTier, 3)
        XCTAssertEqual(payload.jobs.first?.statutoryRestWeekday, 8)
        XCTAssertEqual(payload.payments.first?.housingFund, 120)
    }

    func testOlderBackupsWithoutRegionFieldsStillDecode() throws {
        let payload = try BackupService.decode(BackupService.encode(
            settings: [UserSettings()], jobs: [Job(displayName: "Old")], rates: [], rules: [], shifts: [], breaks: [], payments: []
        ))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: BackupService.encode(
            settings: [UserSettings()], jobs: [Job(displayName: "Old")], rates: [], rules: [], shifts: [], breaks: [], payments: []
        )) as? [String: Any])
        var settingsRecords = try XCTUnwrap(json["settings"] as? [[String: Any]])
        settingsRecords[0].removeValue(forKey: "regionCode")
        json["settings"] = settingsRecords
        var jobRecords = try XCTUnwrap(json["jobs"] as? [[String: Any]])
        jobRecords[0].removeValue(forKey: "minimumWageTier")
        json["jobs"] = jobRecords
        let old = try BackupService.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.settings.first?.regionCode)
        XCTAssertNil(old.jobs.first?.minimumWageTier)
        XCTAssertEqual(AppRegion(code: old.settings.first?.regionCode), .japan)
        XCTAssertEqual(payload.settings.first?.regionCode, "JP")
    }
}
