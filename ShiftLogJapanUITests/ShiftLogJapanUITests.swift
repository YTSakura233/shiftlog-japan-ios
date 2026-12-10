import XCTest

@MainActor final class ShiftLogJapanUITests: XCTestCase {
    private func launch(
        locale: String = "en",
        limitBreach: Bool = false,
        rollingBreach: Bool = false,
        shiftConfirmation: Bool = false,
        region: String = "JP"
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_MODE"] = "1"
        app.launchEnvironment["UITEST_LOCALE"] = locale
        app.launchEnvironment["UITEST_REGION"] = region
        app.launchEnvironment["UITEST_DISABLE_SPLASH"] = "1"
        if limitBreach { app.launchEnvironment["UITEST_LIMIT_BREACH"] = "1" }
        if rollingBreach { app.launchEnvironment["UITEST_ROLLING_LIMIT_BREACH"] = "1" }
        if shiftConfirmation { app.launchEnvironment["UITEST_SHIFT_CONFIRMATION_ROUTE"] = "1" }
        app.launchArguments += ["-AppleLanguages", "(\(locale))", "-AppleLocale", locale]
        app.launch()
        return app
    }

    private func launchOnboarding(locale: String = "zh-Hans") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_MODE"] = "1"
        app.launchEnvironment["UITEST_ONBOARDING"] = "1"
        app.launchEnvironment["UITEST_LOCALE"] = locale
        app.launchEnvironment["UITEST_DISABLE_SPLASH"] = "1"
        app.launchArguments += ["-AppleLanguages", "(\(locale))", "-AppleLocale", locale]
        app.launch()
        return app
    }

    func testDataStoreFailureShowsRetryInsteadOfCrashing() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_MODE"] = "1"
        app.launchEnvironment["UITEST_LOCALE"] = "zh-Hans"
        app.launchEnvironment["UITEST_DISABLE_SPLASH"] = "1"
        app.launchEnvironment["UITEST_STORE_FAILURES"] = "1"
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh-Hans"]
        app.launch()

        XCTAssertTrue(app.staticTexts["无法打开数据"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["store.error.contact"].exists)
        let retry = app.buttons["store.error.retry"]
        XCTAssertTrue(retry.exists)
        retry.tap()

        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["无法打开数据"].exists)
    }

    func testOnboardingOrMainInterfaceLaunches() {
        let app = launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(app.buttons.count, 0)
    }

    func testOnboardingLanguageSelectionUpdatesCurrentAndFollowingPages() {
        let cases = [
            (option: "简体中文", languageTitle: "选择界面语言", continueTitle: "继续", purposeTitle: "你的主要用途", calendarTitle: "日历", restoreTitle: "已有备份？从备份恢复"),
            (option: "繁體中文", languageTitle: "選擇介面語言", continueTitle: "繼續", purposeTitle: "你的主要用途", calendarTitle: "日曆", restoreTitle: "已有備份？從備份還原"),
            (option: "日本語", languageTitle: "表示言語を選択", continueTitle: "次へ", purposeTitle: "主な利用目的", calendarTitle: "カレンダー", restoreTitle: "バックアップから復元"),
            (option: "English", languageTitle: "Choose a language", continueTitle: "Continue", purposeTitle: "How will you use the app?", calendarTitle: "Calendar", restoreTitle: "Restore from a backup")
        ]

        for item in cases {
            let app = launchOnboarding()
            let option = app.buttons[item.option]
            XCTAssertTrue(option.waitForExistence(timeout: 3))
            option.tap()

            let languageTitle = app.staticTexts["onboarding.language.title"]
            XCTAssertTrue(languageTitle.waitForExistence(timeout: 2))
            XCTAssertEqual(languageTitle.label, item.languageTitle)
            let continueButton = app.buttons["onboarding.continue"]
            XCTAssertEqual(continueButton.label, item.continueTitle)
            // The restore entry is offered on the first page only, in the chosen language.
            let restoreButton = app.buttons["onboarding.restore"]
            XCTAssertTrue(restoreButton.exists)
            XCTAssertEqual(restoreButton.label, item.restoreTitle)
            continueButton.tap()

            XCTAssertTrue(app.staticTexts["onboarding.region.title"].waitForExistence(timeout: 2))
            XCTAssertFalse(app.buttons["onboarding.restore"].exists)
            continueButton.tap()

            let purposeTitle = app.staticTexts["onboarding.purpose.title"]
            XCTAssertTrue(purposeTitle.waitForExistence(timeout: 2))
            XCTAssertEqual(purposeTitle.label, item.purposeTitle)

            continueButton.tap()
            continueButton.tap()
            let jobName = app.textFields["onboarding.job.name"]
            XCTAssertTrue(jobName.waitForExistence(timeout: 2))
            jobName.tap()
            jobName.typeText("Test Job")
            continueButton.tap()
            XCTAssertTrue(app.tabBars.buttons[item.calendarTitle].waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    /// Choosing mainland China during setup: Chinese purposes, a 24-hour week for hourly part-time
    /// work, a yuan wage, and the region carried into settings and the job editor.
    func testChinaOnboardingAppliesRegionDefaults() {
        let app = launchOnboarding()
        let continueButton = app.buttons["onboarding.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 3))
        continueButton.tap()

        let china = app.buttons["onboarding.region.CN"]
        XCTAssertTrue(china.waitForExistence(timeout: 2))
        china.tap()
        XCTAssertTrue(china.isSelected)
        continueButton.tap()

        XCTAssertTrue(app.buttons["onboarding.purpose.cn.shift"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["onboarding.purpose.family"].exists, "Japan-only purposes are hidden")
        app.buttons["onboarding.purpose.cn.partTime"].tap()
        continueButton.tap()

        let weeklyLimit = app.descendants(matching: .any)["onboarding.weeklyLimit"]
        XCTAssertTrue(weeklyLimit.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "24")).firstMatch.exists)
        continueButton.tap()

        let jobName = app.textFields["onboarding.job.name"]
        XCTAssertTrue(jobName.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["CNY/小时"].exists)
        jobName.tap()
        jobName.typeText("奶茶店")
        continueButton.tap()

        XCTAssertTrue(app.tabBars.buttons["日历"].waitForExistence(timeout: 3))
        app.tabBars.buttons["我的"].tap()
        let regionPicker = app.buttons["settings.region"]
        XCTAssertTrue(regionPicker.waitForExistence(timeout: 2))
        XCTAssertTrue(regionPicker.label.contains("中国大陆"), regionPicker.label)
        XCTAssertTrue(app.buttons["settings.currency"].label.contains("CNY"), app.buttons["settings.currency"].label)

        app.tabBars.buttons["工作"].tap()
        let job = app.staticTexts["奶茶店"]
        XCTAssertTrue(job.waitForExistence(timeout: 2))
        job.tap()
        let province = app.buttons["job.prefecture"]
        XCTAssertTrue(province.waitForExistence(timeout: 3))
        XCTAssertTrue(province.label.contains("省份"), province.label)
    }

    /// Choosing South Korea during setup in Korean: localized region details, Korean purposes,
    /// a won wage, and a job whose statutory premiums are on with Sunday as the weekly holiday.
    func testKoreaOnboardingAppliesRegionDefaults() {
        let app = launchOnboarding(locale: "ko")
        let continueButton = app.buttons["onboarding.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 3))
        continueButton.tap()

        let korea = app.buttons["onboarding.region.KR"]
        XCTAssertTrue(korea.waitForExistence(timeout: 2))
        XCTAssertFalse(
            app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS %@", "onboarding.region.detail")).firstMatch.exists,
            "Region details must be translated, not shown as keys"
        )
        XCTAssertTrue(app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS %@", "주휴수당")).firstMatch.exists)
        korea.tap()
        XCTAssertTrue(korea.isSelected)
        continueButton.tap()

        XCTAssertTrue(app.buttons["onboarding.purpose.kr.international"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["onboarding.purpose.family"].exists, "Japan-only purposes are hidden")
        XCTAssertFalse(app.buttons["onboarding.purpose.cn.shift"].exists, "China-only purposes are hidden")
        app.buttons["onboarding.purpose.kr.international"].tap()
        continueButton.tap()

        XCTAssertTrue(app.descendants(matching: .any)["onboarding.weeklyLimit"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "25")).firstMatch.exists)
        continueButton.tap()

        let jobName = app.textFields["onboarding.job.name"]
        XCTAssertTrue(jobName.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["KRW/시간"].exists)
        jobName.tap()
        jobName.typeText("Cafe")
        continueButton.tap()

        XCTAssertTrue(app.tabBars.buttons["캘린더"].waitForExistence(timeout: 3))
        app.tabBars.buttons["내 정보"].tap()
        let regionPicker = app.buttons["settings.region"]
        XCTAssertTrue(regionPicker.waitForExistence(timeout: 2))
        XCTAssertTrue(regionPicker.label.contains("대한민국"), regionPicker.label)
        XCTAssertTrue(app.buttons["settings.currency"].label.contains("KRW"), app.buttons["settings.currency"].label)

        app.tabBars.buttons["근무지"].tap()
        let job = app.staticTexts["Cafe"]
        XCTAssertTrue(job.waitForExistence(timeout: 2))
        job.tap()
        let statutory = app.switches["job.statutoryOvertime"]
        XCTAssertTrue(statutory.waitForExistence(timeout: 3))
        XCTAssertEqual(statutory.value as? String, "1", "Statutory premiums start on in Korea")
        XCTAssertFalse(app.buttons["job.prefecture"].exists, "Korea has one nationwide minimum wage")
        let restDay = app.buttons["job.restDay"]
        XCTAssertTrue(restDay.exists)
        XCTAssertTrue(restDay.label.contains("일요일"), restDay.label)
        XCTAssertTrue(app.staticTexts["야간근로 22:00–06:00 50% 가산"].exists)
    }

    func testEarningsRangeTitlesAreLocalizedInAllLanguages() {
        let cases = [
            ("zh-Hans", ["日", "周", "月", "工资周期", "年", "自定义"]),
            ("zh-Hant", ["日", "週", "月", "薪資週期", "年", "自訂"]),
            ("ja", ["日", "週", "月", "給与期間", "年", "期間指定"]),
            ("en", ["Day", "Week", "Month", "Pay period", "Year", "Custom"])
        ]
        for (locale, expectedTitles) in cases {
            let app = launch(locale: locale)
            app.tabBars.buttons.element(boundBy: 1).tap()
            for (range, expectedTitle) in zip(["day", "week", "month"], expectedTitles) {
                let button = app.buttons["earnings.range.\(range)"]
                XCTAssertTrue(button.waitForExistence(timeout: 2))
                XCTAssertEqual(button.label, expectedTitle)
                XCTAssertFalse(button.label.hasPrefix("range."))
            }
            // Pay period, year and custom live in the "More" menu.
            for (range, expectedTitle) in zip(["payPeriod", "year", "custom"], expectedTitles.dropFirst(3)) {
                let more = app.buttons["earnings.range.more"]
                XCTAssertTrue(more.waitForExistence(timeout: 2))
                more.tap()
                let button = app.buttons["earnings.range.\(range)"]
                XCTAssertTrue(button.waitForExistence(timeout: 2))
                XCTAssertEqual(button.label, expectedTitle)
                button.tap()
                XCTAssertEqual(more.label.hasPrefix(expectedTitle), true)
            }
            app.terminate()
        }
    }

    func testShiftEditorSupportsMultipleScheduledBreaks() {
        let app = launch()
        app.buttons["shift.add"].tap()

        let addBreak = app.buttons["shift.break.add.scheduled"]
        XCTAssertTrue(addBreak.waitForExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["shift.break.scheduled.0"].exists)
        for _ in 0..<4 where !addBreak.isHittable { app.swipeUp() }
        XCTAssertTrue(addBreak.isHittable)
        addBreak.tap()
        XCTAssertTrue(app.descendants(matching: .any)["shift.break.scheduled.1"].waitForExistence(timeout: 4))
    }

    func testShiftStartTimeUsesHourAndMinuteWheel() {
        let app = launch()
        app.buttons["shift.add"].tap()

        let start = app.descendants(matching: .any)["shift.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 2))
        let chip = start.buttons["time.chip"]
        XCTAssertTrue(chip.exists)
        chip.tap()

        let hourWheel = app.pickerWheels.element(boundBy: 0)
        let minuteWheel = app.pickerWheels.element(boundBy: 1)
        XCTAssertTrue(minuteWheel.waitForExistence(timeout: 2))
        hourWheel.adjust(toPickerWheelValue: "10")
        minuteWheel.adjust(toPickerWheelValue: "37")
        XCTAssertEqual(chip.value as? String, "10:37")
    }

    func testShiftDateIsChosenInTheCalendarPopover() {
        let app = launch()
        app.buttons["shift.add"].tap()

        let chip = app.descendants(matching: .any)["shift.start"].buttons["date.chip"]
        XCTAssertTrue(chip.waitForExistence(timeout: 2))
        let original = chip.value as? String
        chip.tap()
        let calendar = app.datePickers.firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 2))
        // Any day but today, in the month that is showing.
        let otherDay = Calendar.current.component(.day, from: Date()) == 15 ? "16" : "15"
        calendar.staticTexts[otherDay].firstMatch.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.12)).tap()
        XCTAssertTrue(calendar.waitForNonExistence(timeout: 2))
        XCTAssertNotEqual(chip.value as? String, original)
        XCTAssertTrue((chip.value as? String)?.contains(otherDay) == true, "\(String(describing: chip.value))")
    }

    func testSwitchesInFormsCanBeTurnedOnAndOff() {
        let app = launch()
        app.buttons["shift.add"].tap()
        let confirmed = app.switches["shift.actual.confirmed"]
        for _ in 0..<4 where !confirmed.exists || !confirmed.isHittable { app.swipeUp() }
        XCTAssertEqual(app.switches.matching(identifier: "shift.actual.confirmed").count, 1)
        XCTAssertFalse(confirmed.label.isEmpty)
        XCTAssertEqual(confirmed.value as? String, "0")
        // The form merges the row into one element; the switch itself is at its trailing end.
        confirmed.switches.firstMatch.tap()
        XCTAssertEqual(confirmed.value as? String, "1")
        confirmed.switches.firstMatch.tap()
        XCTAssertEqual(confirmed.value as? String, "0")
    }

    func testShiftEndRouteOpensActualWorkConfirmation() {
        let app = launch(shiftConfirmation: true)

        XCTAssertTrue(app.navigationBars["Confirm work record"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.switches["shift.actual.confirmed"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.switches["shift.actual.confirmed"].value as? String, "1")
        XCTAssertTrue(app.descendants(matching: .any)["shift.actual.start"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["shift.actual.end"].exists)
    }

    func testVacationRulesAreReachableFromSettings() {
        let app = launch()
        app.tabBars.buttons.element(boundBy: 3).tap()

        let vacations = app.buttons["settings.vacations"]
        for _ in 0..<6 where !vacations.isHittable { app.swipeUp() }
        XCTAssertTrue(vacations.waitForExistence(timeout: 3))
        vacations.tap()
        XCTAssertTrue(app.buttons["vacation.add"].waitForExistence(timeout: 2))
    }

    func testCurrencyCanBeChangedFromSettings() {
        let app = launch()
        app.tabBars.buttons.element(boundBy: 3).tap()

        let currency = app.buttons["settings.currency"]
        XCTAssertTrue(currency.waitForExistence(timeout: 3))
        currency.tap()

        let cny = app.buttons["settings.currency.CNY"]
        XCTAssertTrue(cny.waitForExistence(timeout: 3))
        cny.tap()
        XCTAssertTrue(currency.waitForExistence(timeout: 3))
        XCTAssertTrue(currency.label.contains("CNY"))
    }

    func testCalendarDayOpensDetailAndUsesSingleDayEditor() {
        let app = launch()
        let todayID = calendarDayID(Date())
        let day = app.buttons[todayID]
        XCTAssertTrue(day.waitForExistence(timeout: 3))
        day.tap()
        XCTAssertTrue(app.descendants(matching: .any)["calendar.day.detail"].waitForExistence(timeout: 2))
        app.buttons["calendar.day.add"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["shift.start"].waitForExistence(timeout: 2))
        // Overnight shifts are detected from the times; there is no separate switch, and a new
        // shift has no status picker.
        XCTAssertFalse(app.switches["shift.crossDay"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["shift.status"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["shift.estimate"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["shift.end"].exists)
    }

    func testExceededHourRangeIsMarkedOnCalendar() {
        let app = launch(limitBreach: true)

        XCTAssertTrue(app.descendants(matching: .any)["calendar.limit.exceeded.legend"].waitForExistence(timeout: 3))
        let exceededAmount = app.staticTexts["calendar.limit.exceeded.amount"].firstMatch
        XCTAssertTrue(exceededAmount.waitForExistence(timeout: 2))
        XCTAssertEqual(exceededAmount.label, "Over 4h")
        let today = app.buttons[calendarDayID(Date())]
        XCTAssertTrue(today.waitForExistence(timeout: 3))
        XCTAssertTrue(today.label.contains("above your hour setting by 4h"))
        today.tap()

        XCTAssertTrue(app.descendants(matching: .any)["calendar.week.limit.detail"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.staticTexts["calendar.week.limit.worked"].label, "8h")
        XCTAssertEqual(app.staticTexts["calendar.week.limit.exceeded"].label, "4h")
        XCTAssertTrue(app.staticTexts["calendar.week.limit.range"].exists)
    }

    func testRollingSevenDayBreachShowsAmountAndDetail() {
        let app = launch(rollingBreach: true)

        let exceededAmount = app.staticTexts["calendar.limit.exceeded.amount"].firstMatch
        XCTAssertTrue(exceededAmount.waitForExistence(timeout: 3))
        XCTAssertEqual(exceededAmount.label, "Over 2h")
        let today = app.buttons[calendarDayID(Date())]
        XCTAssertTrue(today.waitForExistence(timeout: 3))
        XCTAssertTrue(today.label.contains("above your hour setting by 2h"))
        today.tap()

        let detail = app.staticTexts["calendar.week.limit.detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 2))
        XCTAssertEqual(detail.label, "A rolling 7-day period is over your setting")
        XCTAssertEqual(app.staticTexts["calendar.week.limit.worked"].label, "6h")
        XCTAssertEqual(app.staticTexts["calendar.week.limit.exceeded"].label, "2h")
        XCTAssertTrue(app.staticTexts["calendar.week.limit.range"].exists)
    }

    /// Xcode's accessibility audit on the main screens and the shift editor. Fails on missing
    /// VoiceOver labels, hit areas under 44pt, unreachable elements and wrong traits.
    /// Contrast, Dynamic Type and clipping are reviewed by hand (2026-12-03): what remains there is
    /// system chrome (glass toolbar buttons, section headers), rows scrolled under the tab bar, the
    /// month grid that is capped at xxxLarge on purpose (it has a large content viewer), and
    /// layouts that switch via ViewThatFits/AnyLayout, which the audit reports as "partial".
    func testAccessibilityAuditOfMainScreens() throws {
        let app = launch(locale: "zh-Hans")
        XCTAssertTrue(app.buttons["shift.add"].waitForExistence(timeout: 3))
        let types: XCUIAccessibilityAuditType = [.sufficientElementDescription, .hitRegion, .elementDetection, .trait]
        try app.performAccessibilityAudit(for: types)
        for index in 1...3 {
            app.tabBars.buttons.element(boundBy: index).tap()
            try app.performAccessibilityAudit(for: types)
        }
        app.tabBars.buttons.element(boundBy: 0).tap()
        app.buttons["shift.add"].tap()
        XCTAssertTrue(app.buttons["shift.break.add.scheduled"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: types)
    }

    func testFloatingAddShiftButtonOnlyAppearsOnCalendarTab() {
        let app = launch()
        XCTAssertTrue(app.buttons["shift.add"].waitForExistence(timeout: 3))

        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertFalse(app.buttons["shift.add"].exists)
        app.tabBars.buttons.element(boundBy: 2).tap()
        XCTAssertFalse(app.buttons["shift.add"].exists)
        app.tabBars.buttons.element(boundBy: 3).tap()
        XCTAssertFalse(app.buttons["shift.add"].exists)

        app.tabBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["shift.add"].waitForExistence(timeout: 2))
    }

    func testSupportLinksAreReachableWithoutDonation() {
        let app = launch(locale: "zh-Hans")
        app.tabBars.buttons.element(boundBy: 3).tap()

        let website = app.descendants(matching: .any)["settings.website"]
        for _ in 0..<10 where !website.isHittable { app.swipeUp() }
        XCTAssertTrue(app.descendants(matching: .any)["settings.github"].exists)
        XCTAssertTrue(website.waitForExistence(timeout: 3))
        // App Store guideline 3.1.1: no third-party payment codes inside the app.
        XCTAssertFalse(app.buttons["settings.donate"].exists)
    }

    func testMonthlyPDFExportIsAvailableFromEarnings() {
        let app = launch(locale: "zh-Hant")
        app.tabBars.buttons.element(boundBy: 1).tap()

        let exportButton = app.buttons["report.exportPDF"]
        XCTAssertTrue(exportButton.waitForExistence(timeout: 3))
        XCTAssertEqual(exportButton.label, "匯出 PDF 月報")
    }

    func testExistingShiftCanBeDeleted() {
        let app = launch()
        let dayView = app.segmentedControls.buttons["Day"]
        XCTAssertTrue(dayView.waitForExistence(timeout: 3))
        dayView.tap()

        let shiftRow = app.buttons["calendar.day.shift"].firstMatch
        XCTAssertTrue(shiftRow.waitForExistence(timeout: 3))
        shiftRow.tap()

        let deleteButton = app.buttons["shift.delete"]
        for _ in 0..<8 where !deleteButton.isHittable { app.swipeUp() }
        XCTAssertTrue(deleteButton.isHittable)
        deleteButton.tap()
        let deleteAlert = app.alerts["Delete this shift?"]
        XCTAssertTrue(deleteAlert.waitForExistence(timeout: 2))
        let confirmation = deleteAlert.buttons["shift.delete.confirmAction"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 2))
        confirmation.tap()

        XCTAssertTrue(shiftRow.waitForNonExistence(timeout: 3))
    }

    func testCalendarPeriodsCanBeChangedByHorizontalSwipe() {
        let app = launch()
        let title = app.staticTexts["calendar.period.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        let originalMonth = title.label
        swipeLeft(below: title, by: 120)
        XCTAssertNotEqual(title.label, originalMonth)

        let week = app.segmentedControls.buttons["Week"]
        XCTAssertTrue(week.waitForExistence(timeout: 2))
        week.tap()
        XCTAssertTrue(app.staticTexts["calendar.period.subtitle"].waitForExistence(timeout: 2))
        let originalWeek = title.label
        swipeLeft(below: title, by: 120)
        XCTAssertNotEqual(title.label, originalWeek)
    }

    /// Swipes left on a line `offset` points below (or above, if negative) the calendar's title.
    private func swipeLeft(below title: XCUIElement, by offset: CGFloat) {
        let center = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.withOffset(CGVector(dx: 120, dy: offset)).press(
            forDuration: 0.02,
            thenDragTo: center.withOffset(CGVector(dx: -140, dy: offset)),
            withVelocity: .fast,
            thenHoldForDuration: 0
        )
    }

    func testSwipesOutsideTheCalendarDoNotChangeTheMonth() {
        let app = launch()
        let title = app.staticTexts["calendar.period.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        let originalMonth = title.label
        let picker = app.segmentedControls.firstMatch
        let clock = app.buttons["clock.in"]
        XCTAssertTrue(clock.exists)
        // Summary card, at the clock row and higher up, and the gap between the card and the picker.
        swipeLeft(below: title, by: clock.frame.midY - title.frame.midY)
        XCTAssertEqual(title.label, originalMonth)
        swipeLeft(below: title, by: clock.frame.minY - 60 - title.frame.midY)
        XCTAssertEqual(title.label, originalMonth)
        swipeLeft(below: title, by: picker.frame.minY - 6 - title.frame.midY)
        XCTAssertEqual(title.label, originalMonth)
        // The same swipe on the calendar does, also on its title row.
        swipeLeft(below: title, by: 0)
        XCTAssertNotEqual(title.label, originalMonth)
    }

    func testTodayReturnsToTheCurrentMonthAfterSeveralSwipes() {
        let app = launch()
        let title = app.staticTexts["calendar.period.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        let originalMonth = title.label
        for _ in 0..<3 { swipeLeft(below: title, by: 120) }
        XCTAssertNotEqual(title.label, originalMonth)

        app.navigationBars.buttons["Today"].tap()
        XCTAssertEqual(title.label, originalMonth)
        // Pages that slid away must be gone: one cell for today, and it responds to taps.
        let today = app.buttons.matching(identifier: calendarDayID(Date()))
        XCTAssertTrue(today.firstMatch.waitForExistence(timeout: 2))
        XCTAssertEqual(today.count, 1)
        today.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["calendar.day.detail"].waitForExistence(timeout: 2))
    }

    func testClockButtonSwitchesBetweenClockInAndOut() {
        let app = launch()
        let clockIn = app.buttons["clock.in"], clockOut = app.buttons["clock.out"]
        XCTAssertTrue(clockIn.waitForExistence(timeout: 3))
        clockIn.tap()
        XCTAssertTrue(clockOut.waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["clock.elapsed"].exists)
        XCTAssertFalse(clockIn.exists)
        clockOut.tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["clock.elapsed"].waitForNonExistence(timeout: 2))
    }

    func testEmptyAndAdjacentMonthDaysOpenDetails() throws {
        let app = launch()
        let calendar = Calendar.current
        let today = Date()
        let month = try XCTUnwrap(calendar.dateInterval(of: .month, for: today))
        let firstDay = month.start
        let emptyDay = calendar.isDate(firstDay, inSameDayAs: today)
            ? try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: firstDay))
            : firstDay

        let emptyCell = app.buttons[calendarDayID(emptyDay)]
        XCTAssertTrue(emptyCell.waitForExistence(timeout: 3))
        emptyCell.tap()
        XCTAssertTrue(app.buttons["calendar.day.add"].waitForExistence(timeout: 2))
        app.navigationBars.buttons["Close"].tap()

        let nextMonthFirstDay = month.end
        let adjacentCell = app.buttons[calendarDayID(nextMonthFirstDay)]
        XCTAssertTrue(adjacentCell.waitForExistence(timeout: 3))
        adjacentCell.tap()
        XCTAssertTrue(app.descendants(matching: .any)["calendar.day.detail"].waitForExistence(timeout: 2))
    }

    func testConflictAndWageErrorsAppearInSummary() {
        let app = launch()
        app.buttons["shift.add"].tap()
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["form.error.summary"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["View conflicting shift"].exists)
        app.navigationBars.buttons["Cancel"].tap()

        app.tabBars.buttons.element(boundBy: 2).tap()
        app.buttons["job.add"].tap()
        let wage = app.textFields["job.field.wage"]
        XCTAssertTrue(wage.waitForExistence(timeout: 2))
        wage.tap()
        wage.clearText()
        wage.typeText("0")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["form.error.summary"].waitForExistence(timeout: 2))
    }

    func testP1LocalToolsAreReachableFromSettings() {
        let app = launch(locale: "zh-Hans")
        app.tabBars.buttons.element(boundBy: 3).tap()

        let credentials = app.buttons["证件与许可提醒"]
        for _ in 0..<6 where !credentials.isHittable { app.swipeUp() }
        XCTAssertTrue(credentials.waitForExistence(timeout: 3))
        let documents = app.buttons["工资与工作资料"]
        XCTAssertTrue(documents.exists)
        documents.tap()
        XCTAssertTrue(app.descendants(matching: .any)["工资单"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["document.type.payslip"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(credentials.waitForExistence(timeout: 3))
        credentials.tap()
        XCTAssertTrue(app.buttons["新增提醒"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let help = app.buttons["需要帮助"]
        XCTAssertTrue(help.waitForExistence(timeout: 3))
        help.tap()
        XCTAssertTrue(app.staticTexts["离线参考"].waitForExistence(timeout: 3))
        // The glossary header is below the fold of a lazy List on smaller screens.
        let glossary = app.staticTexts["工资单常见词汇"]
        for _ in 0..<4 where !glossary.exists { app.swipeUp() }
        XCTAssertTrue(glossary.exists)
    }
}

private func calendarDayID(_ date: Date) -> String {
    "calendar.day.\(date.formatted(.iso8601.year().month().day()))"
}

private extension XCUIElement {
    func clearText() {
        guard let value = value as? String else { return }
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count))
    }
}
