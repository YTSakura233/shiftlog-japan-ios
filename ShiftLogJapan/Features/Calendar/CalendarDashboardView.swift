import SwiftUI
import SwiftData

enum CalendarDisplay: String, CaseIterable, Identifiable {
    case month, week, day, year
    var id: String { rawValue }
    var titleKey: String { "calendar.\(rawValue)" }
    var localizedTitle: String {
        localizedTitle(locale: .current)
    }
    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .month: AppLocalization.string("calendar.month", defaultValue: "Month", locale: locale)
        case .week: AppLocalization.string("calendar.week", defaultValue: "Week", locale: locale)
        case .day: AppLocalization.string("calendar.day", defaultValue: "Day", locale: locale)
        case .year: AppLocalization.string("calendar.year", defaultValue: "Year", locale: locale)
        }
    }
}

struct CalendarDashboardView: View {
    @Environment(\.locale) private var locale
    @Query(sort: \Shift.scheduledStart) private var shifts: [Shift]
    @Query private var jobs: [Job]
    @Query private var breaks: [ShiftBreak]
    @Query private var settings: [UserSettings]
    @Query private var vacationPeriods: [VacationPeriod]
    @State private var display: CalendarDisplay = .month
    @State private var editingShift: Shift?
    @State private var showingDayDetail = false
    @State private var showingNewShift = false
    @State private var isWide = false
    @State private var clockMessage: String?
    @State private var clockFeedback = ClockFeedback()
    @State private var pager = PeriodPagerModel()
    @State private var showingImport = false
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// At accessibility text sizes rows of side-by-side values stack instead, so nothing is cut off.
    private var stacksRows: Bool { dynamicTypeSize.isAccessibilitySize }
    private var metricsLayout: AnyLayout {
        stacksRows ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
    }

    private var selectedDate: Date { pager.date }
    private var activeShifts: [Shift] { shifts.filter { !$0.isDeleted && $0.status != .cancelled } }

    var body: some View {
        let breaches = workLimitBreaches(around: selectedDate)
        NavigationStack {
            Group {
                if isWide { wideLayout(breaches: breaches) } else { compactLayout(breaches: breaches) }
            }
            // Width, not device model: the iPhone Duo's inner screen, landscape on large phones and
            // split-screen windows all get the two-column layout when there is room for it.
            .onGeometryChange(for: Bool.self) { $0.size.width >= AdaptiveLayout.wideMinWidth } action: { isWide = $0 }
            .overlay(alignment: .bottomTrailing) {
                // In two columns the day detail has its own add button right beside the calendar.
                if !isWide {
                    addShiftButton
                        .padding(.trailing, 20)
                        .padding(.bottom, 16)
                }
            }
            .navigationTitle("app.name")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingImport = true } label: { Image(systemName: "doc.text.viewfinder") }
                        .accessibilityLabel("import.title")
                        .accessibilityIdentifier("calendar.import")
                }
                ToolbarItem(placement: .topBarTrailing) { Button("calendar.today") { show(Date()) } }
            }
            .sheet(isPresented: $showingImport) { ScheduleImportView() }
            .sheet(item: $editingShift) { ShiftEditorView(shift: $0) }
            .sheet(isPresented: $showingDayDetail) { DayDetailView(date: selectedDate) }
            .sheet(isPresented: $showingNewShift) { ShiftEditorView(initialDate: selectedDate) }
        }
    }

    private func compactLayout(breaches: [WorkLimitBreach]) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                summary
                calendarContent(breaches: breaches)
            }.padding()
        }
        .appBackdrop()
        .contentMargins(.bottom, 88, for: .scrollContent)
        // The note about exceeded hours pushes the calendar down when it appears.
        .animation(AppMotion.page, value: breaches.count)
    }

    /// Calendar on the left, the selected day and the week's hours on the right. Tapping a day
    /// selects it in place instead of opening a sheet.
    private func wideLayout(breaches: [WorkLimitBreach]) -> some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 16) { calendarContent(breaches: breaches) }.padding()
            }
            .contentMargins(.bottom, 88, for: .scrollContent)
            // The note about exceeded hours pushes the calendar down when it appears.
            .animation(AppMotion.page, value: breaches.count)
            .frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                summary.padding([.horizontal, .top])
                DayDetailView(date: selectedDate, embedded: true)
            }
            .frame(width: 360)
            .accessibilityIdentifier("calendar.wide.detail")
        }
        .appBackdrop()
    }

    @ViewBuilder private func calendarContent(breaches: [WorkLimitBreach]) -> some View {
        Picker("calendar.view", selection: $display) {
            ForEach(CalendarDisplay.allCases) { Text($0.localizedTitle(locale: locale)).tag($0) }
        }.pickerStyle(.segmented)
        VStack(spacing: 16) {
            periodHeader
            if !breaches.isEmpty { exceededRangeLegend(breaches) }
            PeriodPager(model: pager, periodID: periodStart, neighbour: { date(periodsAway: $0) }) { date in
                periodPage(date, breaches: workLimitBreaches(around: date))
            }
            // Switching between month, week, day and year starts a new strip of pages.
            .id(display)
            .glassPanel()
        }
        // Only a swipe on the calendar itself turns the page, including the gaps between its parts;
        // the summary card and the view picker above don't.
        .contentShape(Rectangle())
        .gesture(periodPanGesture)
    }

    @ViewBuilder private func periodPage(_ date: Date, breaches: [WorkLimitBreach]) -> some View {
        switch display {
        case .month:
            MonthGridView(month: date, weekStartDay: workWeekCalendar.firstWeekday, shifts: activeShifts, breaks: breaks, jobs: jobs, breaches: breaches, selectedDate: date) { date in
                show(date)
                if !isWide { showingDayDetail = true }
            }
        case .week: weekView(date, breaches: breaches)
        case .day: dayView(date, breaches: breaches)
        case .year: YearHeatView(year: date, shifts: activeShifts, breaks: breaks, breaches: breaches, selectedDate: $pager.date, display: $display)
        }
    }

    /// Floating add button. Lives inside the calendar tab's safe area so it always clears the tab bar,
    /// and uses Liquid Glass on iOS 26 and later.
    @ViewBuilder private var addShiftButton: some View {
        let button = Button { showingNewShift = true } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .frame(width: 32, height: 32)
        }
        if #available(iOS 26.0, *) {
            button
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .controlSize(.extraLarge)
                .accessibilityLabel("shift.add")
                .accessibilityIdentifier("shift.add")
        } else {
            button
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                .accessibilityLabel("shift.add")
                .accessibilityIdentifier("shift.add")
        }
    }

    private var summary: some View {
        let monthShifts = activeShifts.filter { $0.scheduledStart >= selectedDate.startOfMonth && $0.scheduledStart < selectedDate.endOfMonth }
        let intervals = workIntervals(for: monthShifts)
        let minutes = intervals.reduce(0) { $0 + $1.effectiveMinutes }
        let currentRisk = risk(containing: Date())
        // Shifts already worked or in progress (shown by the clock row) aren't "next".
        let next = activeShifts.first { $0.scheduledEnd > Date() && $0.status != .absent && $0.status != .completed && $0.actualStart == nil }
        let limitEnabled = settings.first?.workLimitEnabled ?? true
        return VStack(alignment: .leading, spacing: 12) {
            if let next, let job = job(next.jobID) {
                Label("summary.next", systemImage: "clock.badge.checkmark").font(.caption).foregroundStyle(.secondary)
                HStack { Circle().fill(Color(hex: job.colorHex)).frame(width: 10); Text(job.displayName).font(.headline); Spacer(); Text(next.scheduledStart, format: .dateTime.weekday().hour().minute()) }
            } else { Label("summary.noNext", systemImage: "calendar.badge.plus") }
            Divider()
            metricsLayout {
                let workDays = Set(monthShifts.filter { $0.status != .absent }.map { Calendar.current.startOfDay(for: $0.scheduledStart) }).count
                metric("summary.monthHours", DurationFormatter.string(minutes: minutes), amount: minutes)
                metric("summary.workDays", "\(workDays)", amount: workDays)
                metric("summary.weekRisk", weekHoursText(currentRisk, limitEnabled: limitEnabled), amount: currentRisk.minutes, color: riskColor(currentRisk.level))
            }
            if limitEnabled, currentRisk.limitMinutes > 0 {
                weekLimitBar(currentRisk)
            }
            if currentRisk.level != .safe {
                Label {
                    Text(riskText(currentRisk))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? false : currentRisk.level == .exceeded)
                }
                .font(.footnote)
                .foregroundStyle(riskColor(currentRisk.level))
                .transition(.opacity)
            }
            Divider()
            clockRow
        }
        .appCard()
        .animation(AppMotion.state, value: currentRisk.level)
        // Only when the week goes over the limit, not each time hours are added above it.
        .sensoryFeedback(.warning, trigger: currentRisk.level) { old, new in old < .exceeded && new == .exceeded }
    }

    /// One-tap clock in / out. Clocking in uses the shift that's on now (or about to start), or
    /// starts one for the most recent job; clocking out confirms the actual times.
    @ViewBuilder private var clockRow: some View {
        let open = ClockService.openShift(in: shifts)
        let layout = stacksRows ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        let since = open?.actualStart
        let isWorking = since != nil
        layout {
            if let since {
                VStack(alignment: .leading, spacing: 2) {
                    Label {
                        Text("clock.working")
                    } icon: {
                        Image(systemName: "record.circle").symbolEffect(.pulse, isActive: !reduceMotion)
                    }
                    .font(.caption)
                    .foregroundStyle(Color.statusGood)
                    Text(timerInterval: since...Date.distantFuture, countsDown: false)
                        .font(.headline.monospacedDigit())
                        .accessibilityIdentifier("clock.elapsed")
                }
                .replacesInPlace()
            } else if let clockMessage {
                Text(clockMessage).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    .replacesInPlace()
            }
            if !stacksRows { Spacer() }
            // One button for both states, so it changes colour and symbol in place.
            Button {
                clock { isWorking ? ClockService.clockOut(context: context) : ClockService.clockIn(context: context) }
            } label: {
                Label(isWorking ? "clock.out.button" : "clock.in.button", systemImage: isWorking ? "figure.walk.departure" : "figure.walk.arrival")
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            }
            .glassButton(prominent: true)
            .tint(isWorking ? Color.orange : Color.accentColor)
            .accessibilityIdentifier(isWorking ? "clock.out" : "clock.in")
        }
        .animation(AppMotion.state, value: isWorking)
        .animation(AppMotion.state, value: clockMessage)
        .sensoryFeedback(trigger: clockFeedback) { _, new in new.succeeded ? .success : .error }
    }

    /// Counts presses, so the same result twice in a row is still felt twice.
    private struct ClockFeedback: Equatable {
        var presses = 0
        var succeeded = true
    }

    private func clock(_ action: () -> ClockService.Outcome) {
        let outcome = action()
        clockMessage = ClockService.message(for: outcome, locale: locale)
        let succeeded = switch outcome {
        case .clockedIn, .clockedOut: true
        case .alreadyClockedIn, .notClockedIn, .noJob, .failed: false
        }
        clockFeedback = ClockFeedback(presses: clockFeedback.presses + 1, succeeded: succeeded)
        ClockService.afterChange(outcome, context: context)
    }

    /// "25h / 28h" while a limit applies, so it is clear how much room is left this week.
    private func weekHoursText(_ risk: WorkRisk, limitEnabled: Bool) -> String {
        let worked = DurationFormatter.string(minutes: risk.minutes)
        guard limitEnabled, risk.limitMinutes > 0 else { return worked }
        return "\(worked) / \(DurationFormatter.string(minutes: risk.limitMinutes))"
    }

    private func weekLimitBar(_ risk: WorkRisk) -> some View {
        let fraction = min(1, Double(risk.minutes) / Double(max(1, risk.limitMinutes)))
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(riskColor(risk.level))
                        .frame(width: max(risk.minutes > 0 ? 6 : 0, proxy.size.width * fraction))
                }
            }
            .frame(height: 8)
            .animation(AppMotion.meter, value: risk)
            Text(risk.level == .exceeded
                 ? String(format: AppLocalization.string("summary.week.over", defaultValue: "%@ over the limit", locale: locale), DurationFormatter.string(minutes: risk.exceededMinutes))
                 : String(format: AppLocalization.string("summary.week.left", defaultValue: "%@ left this week", locale: locale), DurationFormatter.string(minutes: risk.remainingMinutes)))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .rollsDigits(Double(risk.minutes))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("summary.weekRisk"))
        .accessibilityValue(Text(weekHoursText(risk, limitEnabled: true)))
        .accessibilityIdentifier("summary.week.progress")
    }

    private func metric(_ key: String, _ value: String, amount: Int, color: Color = .primary) -> some View {
        VStack(alignment: .leading) { Text(LocalizedStringKey(key)).font(.caption).foregroundStyle(.secondary); Text(value).font(.headline.monospacedDigit()).foregroundStyle(color).rollsDigits(Double(amount)) }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var periodHeader: some View {
        HStack {
            PeriodStepButton(systemImage: "chevron.left") { move(-1) }
            Spacer()
            VStack(spacing: 3) {
                Text(periodHeading.title)
                    .font(.title3.bold())
                    .rollsDigits(periodStart(selectedDate).timeIntervalSinceReferenceDate)
                    .accessibilityIdentifier("calendar.period.title")
                if let subtitle = periodHeading.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("calendar.period.subtitle")
                }
            }
            Spacer()
            PeriodStepButton(systemImage: "chevron.right") { move(1) }
        }
    }

    private func weekView(_ date: Date, breaches: [WorkLimitBreach]) -> some View {
        let interval = workWeekCalendar.dateInterval(of: .weekOfYear, for: date)!
        let weekShifts = activeShifts.filter { $0.scheduledStart < interval.end && $0.scheduledEnd > interval.start }
        return VStack(spacing: 10) {
            let currentRisk = weeklyRisk(containing: date)
            HStack {
                metric("summary.scheduled", DurationFormatter.string(minutes: currentRisk.minutes), amount: currentRisk.minutes)
                metric(
                    currentRisk.level == .exceeded ? "summary.exceeded" : "summary.remaining",
                    DurationFormatter.string(minutes: currentRisk.level == .exceeded ? currentRisk.exceededMinutes : currentRisk.remainingMinutes),
                    amount: currentRisk.minutes,
                    color: riskColor(currentRisk.level)
                )
            }
            .padding(12)
            .insetBlock()
            ForEach(0..<7, id: \.self) { offset in
                let date = Calendar.current.date(byAdding: .day, value: offset, to: interval.start)!
                daySection(date, shifts: weekShifts.filter { Calendar.current.isDate($0.scheduledStart, inSameDayAs: date) }, isExceeded: isExceeded(date, in: breaches))
            }
        }
    }

    private func dayView(_ date: Date, breaches: [WorkLimitBreach]) -> some View {
        let dayShifts = activeShifts.filter { Calendar.current.isDate($0.scheduledStart, inSameDayAs: date) }
        return daySection(date, shifts: dayShifts, isExceeded: isExceeded(date, in: breaches))
    }

    @ViewBuilder private func daySection(_ date: Date, shifts: [Shift], isExceeded: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(date, format: .dateTime.weekday(.wide).month().day()).font(.headline)
            if shifts.isEmpty {
                ContentUnavailableView("calendar.empty.day", systemImage: "calendar")
                    .accessibilityIdentifier("calendar.day.empty")
            }
            ForEach(shifts) { shift in
                Button { editingShift = shift } label: { ShiftRow(shift: shift, job: job(shift.jobID), breaks: breaks.filter { $0.shiftID == shift.id }) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("calendar.day.shift")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isExceeded ? Color.orange.opacity(0.065) : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if isExceeded {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.orange.opacity(0.16), lineWidth: 1)
            }
        }
        .accessibilityValue(isExceeded ? Text("calendar.limit.exceeded.accessibility") : Text(""))
    }

    /// Work-limit intervals for the given shifts, grouping the breaks once per call.
    private func workIntervals(for shifts: [Shift]) -> [ShiftInterval] {
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        return shifts.map { ModelAdapters.workInterval(for: $0, breaksByShift: breaksByShift) }
    }

    private func risk(containing date: Date) -> WorkRisk {
        let value = settings.first ?? UserSettings()
        let intervals = workIntervals(for: activeShifts)
        if let vacationRisk = WorkLimitEngine.vacationRollingSevenDayRisk(
            containing: date,
            shifts: intervals,
            vacations: vacationLimits,
            standardLimitMinutes: value.weeklyLimitMinutes,
            standardCautionMinutes: value.cautionMinutes,
            standardWarningMinutes: value.warningMinutes
        ) {
            return vacationRisk
        }
        let weekly = weeklyRisk(containing: date)
        guard value.workLimitEnabled else { return WorkRisk(minutes: weekly.minutes, limitMinutes: weekly.limitMinutes, level: .safe) }
        guard value.rollingSevenDayCheckEnabled else { return weekly }
        let rolling = WorkLimitEngine.rollingSevenDayRisk(endingAt: date, shifts: intervals, limitMinutes: value.weeklyLimitMinutes, cautionMinutes: value.cautionMinutes, warningMinutes: value.warningMinutes)
        return rolling.level > weekly.level || (rolling.level == weekly.level && rolling.minutes > weekly.minutes) ? rolling : weekly
    }

    private func weeklyRisk(containing date: Date) -> WorkRisk {
        let value = settings.first ?? UserSettings()
        let intervals = workIntervals(for: activeShifts)
        if let vacationRisk = WorkLimitEngine.vacationRollingSevenDayRisk(
            containing: date,
            shifts: intervals,
            vacations: vacationLimits,
            standardLimitMinutes: value.weeklyLimitMinutes,
            standardCautionMinutes: value.cautionMinutes,
            standardWarningMinutes: value.warningMinutes
        ) {
            return vacationRisk
        }
        let risk = WorkLimitEngine.weeklyRisk(
            containing: date,
            shifts: intervals,
            limitMinutes: value.weeklyLimitMinutes,
            cautionMinutes: value.cautionMinutes,
            warningMinutes: value.warningMinutes,
            weekStartDay: value.weekStartDay
        )
        guard value.workLimitEnabled else {
            return WorkRisk(minutes: risk.minutes, limitMinutes: risk.limitMinutes, level: .safe)
        }
        return risk
    }

    private func riskText(_ risk: WorkRisk) -> LocalizedStringKey {
        risk.level == .exceeded ? "risk.exceeded" : "risk.approaching"
    }

    private func riskColor(_ level: RiskLevel) -> Color {
        switch level { case .safe: .statusGood; case .caution: .statusCaution; case .warning: .statusCaution; case .exceeded: .statusDanger }
    }

    /// Periods over the limit on the calendar page that shows `date`.
    private func workLimitBreaches(around date: Date) -> [WorkLimitBreach] {
        let visibleRange = visibleRange(around: date)
        let value = settings.first ?? UserSettings()
        let intervals = workIntervals(for: activeShifts)
        let standardBreaches = value.workLimitEnabled
            ? WorkLimitEngine.exceededIntervals(
                overlapping: visibleRange,
                shifts: intervals,
                limitMinutes: value.weeklyLimitMinutes,
                weekStartDay: value.weekStartDay,
                includeRollingSevenDays: value.rollingSevenDayCheckEnabled
            )
            : []
        return WorkLimitEngine.applyingVacationOverrides(
            to: standardBreaches,
            overlapping: visibleRange,
            shifts: intervals,
            vacations: vacationLimits
        )
    }

    private func visibleRange(around date: Date) -> DateInterval {
        let calendar = Calendar.current
        switch display {
        case .year:
            return calendar.dateInterval(of: .year, for: date)!
        case .month:
            return workWeekCalendar.monthGridInterval(containing: date)
        case .week:
            return workWeekCalendar.dateInterval(of: .weekOfYear, for: date)!
        case .day:
            return calendar.dateInterval(of: .day, for: date)!
        }
    }

    private func isExceeded(_ date: Date, in breaches: [WorkLimitBreach]) -> Bool {
        guard let day = Calendar.current.dateInterval(of: .day, for: date) else { return false }
        return breaches.contains { $0.overlaps(day) }
    }

    private func exceededRangeLegend(_ breaches: [WorkLimitBreach]) -> some View {
        let summaries = representativeBreaches(from: breaches)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Capsule()
                    .fill(Color.orange.opacity(0.28))
                    .frame(width: 18, height: 4)
                Text("calendar.limit.exceeded.legend")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            ForEach(Array(summaries.enumerated()), id: \.offset) { _, breach in
                HStack(spacing: 8) {
                    Text("\(breachKindText(breach.kind)) \(PeriodHeadingFormatter.range(breach.interval, locale: locale, calendar: workWeekCalendar))")
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(exceededAmountText(breach.exceededMinutes))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.statusCaution)
                        .accessibilityIdentifier("calendar.limit.exceeded.amount")
                }
                .font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("calendar.limit.exceeded.legend")
    }

    private func exceededAmountText(_ minutes: Int) -> String {
        let format = AppLocalization.string("calendar.limit.exceeded.amount", defaultValue: "Over %@", locale: locale)
        return String(format: format, locale: locale, arguments: [DurationFormatter.string(minutes: minutes)])
    }

    private func breachKindText(_ kind: WorkLimitIntervalKind) -> String {
        switch kind {
        case .calendarWeek:
            AppLocalization.string("calendar.limit.kind.week", defaultValue: "Week", locale: locale)
        case .rollingSevenDays:
            AppLocalization.string("calendar.limit.kind.rolling", defaultValue: "Rolling 7 days", locale: locale)
        case .vacationRollingSevenDays:
            AppLocalization.string("calendar.limit.kind.vacation", defaultValue: "Vacation · rolling 7 days", locale: locale)
        }
    }

    private func representativeBreaches(from breaches: [WorkLimitBreach]) -> [WorkLimitBreach] {
        var summaries = breaches.filter { $0.kind == .calendarWeek }

        for kind in [WorkLimitIntervalKind.rollingSevenDays, .vacationRollingSevenDays] {
            var group: [WorkLimitBreach] = []
            let rolling = breaches.filter { $0.kind == kind }.sorted { $0.interval.start < $1.interval.start }

            func appendRepresentative() {
                if let representative = group.max(by: { $0.exceededMinutes < $1.exceededMinutes }) {
                    summaries.append(representative)
                }
            }

            for breach in rolling {
                if let last = group.last, breach.interval.start < last.interval.end {
                    group.append(breach)
                } else {
                    appendRepresentative()
                    group = [breach]
                }
            }
            appendRepresentative()
        }
        return summaries.sorted { $0.interval.start < $1.interval.start }
    }

    private var vacationLimits: [VacationLimitInterval] { ModelAdapters.vacationLimits(vacationPeriods) }

    private var workWeekCalendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = settings.first?.weekStartDay ?? 2
        return calendar
    }

    private func job(_ id: UUID) -> Job? { jobs.first { $0.id == id } }
    private var periodHeading: PeriodHeading {
        switch display {
        case .year:
            PeriodHeadingFormatter.year(selectedDate, locale: locale)
        case .month:
            PeriodHeadingFormatter.month(selectedDate, locale: locale)
        case .week:
            PeriodHeadingFormatter.week(
                containing: selectedDate,
                interval: workWeekCalendar.dateInterval(of: .weekOfYear, for: selectedDate)!,
                locale: locale,
                calendar: workWeekCalendar
            )
        case .day:
            PeriodHeadingFormatter.day(selectedDate, locale: locale)
        }
    }

    private var periodPanGesture: PeriodPanGesture {
        PeriodPanGesture(model: pager, followsFinger: !reduceMotion, onTurn: move)
    }

    private var periodComponent: Calendar.Component {
        switch display { case .year: .year; case .month: .month; case .week: .weekOfYear; case .day: .day }
    }

    /// Start of the year, month, week or day on screen: the same for all dates on one page.
    private func periodStart(_ date: Date) -> Date {
        workWeekCalendar.dateInterval(of: periodComponent, for: date)?.start ?? date
    }

    private func date(periodsAway amount: Int) -> Date {
        Calendar.current.date(byAdding: periodComponent, value: amount, to: selectedDate) ?? selectedDate
    }

    private func move(_ amount: Int) { show(date(periodsAway: amount)) }

    /// Selects `date`, sliding to its page (later dates come in from the right) when it isn't on the
    /// current one.
    private func show(_ date: Date) {
        let target = periodStart(date)
        if reduceMotion || periodStart(selectedDate) == target {
            withAnimation(AppMotion.selection) { pager.date = date }
        } else {
            pager.turn(to: date) { periodStart($0) == target }
        }
    }
}

struct MonthGridView: View {
    @Environment(\.locale) private var locale
    @Environment(\.appRegion) private var region
    let month: Date
    /// Same 1...7 (Sunday = 1) value as `UserSettings.weekStartDay`, so the grid rows
    /// line up with the weekly hours summary and limit checks.
    var weekStartDay: Int = 2
    let shifts: [Shift]
    /// Used for the hours under each day, which follow the same rules as the weekly total
    /// (actual times once confirmed, breaks deducted).
    var breaks: [ShiftBreak] = []
    let jobs: [Job]
    let breaches: [WorkLimitBreach]
    let selectedDate: Date
    let onSelect: (Date) -> Void

    var body: some View {
        let calendar = Calendar.current.withFirstWeekday(weekStartDay)
        let monthStart = month.startOfMonth
        let gridStart = calendar.monthGridInterval(containing: month).start
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        // Not a lazy grid: all 42 days are needed at once while the month slides in, and a lazy grid
        // only estimates its height until they exist.
        Grid(horizontalSpacing: 4, verticalSpacing: 6) {
            GridRow {
                // Very short symbols repeat in some languages (English "S", "T"), so they can't be IDs.
                let symbols = calendar.orderedVeryShortWeekdaySymbols(locale: locale)
                ForEach(symbols.indices, id: \.self) { index in
                    Text(symbols[index]).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            ForEach(0..<6, id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { column in
                        let index = row * 7 + column
                        let date = calendar.date(byAdding: .day, value: index, to: gridStart)!
                        let dayShifts = shifts.filter { calendar.isDate($0.scheduledStart, inSameDayAs: date) }
                        let isCurrentMonth = calendar.isDate(date, equalTo: monthStart, toGranularity: .month)
                        let dayInterval = calendar.dateInterval(of: .day, for: date)!
                        let isExceeded = breaches.contains { $0.overlaps(dayInterval) }
                        let preferredBreach = WorkLimitEngine.preferredBreach(containing: date, in: breaches, calendar: calendar)
                        let dayNote = region.dayNote(for: date, locale: locale, calendar: calendar)
                        Button { onSelect(date) } label: {
                            VStack(spacing: 3) {
                                Text("\(calendar.component(.day, from: date))").font(.subheadline.bold())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                HStack(spacing: 2) {
                                    ForEach(dayShifts.prefix(3)) { shift in Circle().fill(Color(hex: jobs.first { $0.id == shift.jobID }?.colorHex ?? "999999")).frame(width: 6, height: 6) }
                                }
                                Text(dayShifts.isEmpty ? " " : DurationFormatter.string(minutes: dayShifts.reduce(0) { $0 + ModelAdapters.workInterval(for: $1, breaksByShift: breaksByShift).effectiveMinutes }))
                                    .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                                Text(preferredBreach.map { exceededAmountText($0.exceededMinutes) } ?? " ")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.statusCaution)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            // Days of the next/previous month are dimmed, but kept above 4.5:1 contrast.
                            .opacity(isCurrentMonth ? 1 : 0.6)
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .overlay(alignment: .topTrailing) {
                                if let dayNote { DayNoteBadge(note: dayNote).padding(3).opacity(isCurrentMonth ? 1 : 0.6) }
                            }
                            .contentShape(Rectangle())
                            .background {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(calendar.isDate(date, inSameDayAs: selectedDate) ? Color.accentColor.opacity(0.24) : (calendar.isDateInToday(date) ? Color.secondary.opacity(0.10) : Color.clear))
                                    .overlay {
                                        if isExceeded {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(Color.orange.opacity(0.07))
                                        }
                                    }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(accessibilityLabel(for: date, shiftCount: dayShifts.count, breach: preferredBreach, isExceeded: isExceeded, note: dayNote))
                        .accessibilityIdentifier("calendar.day.\(date.formatted(.iso8601.year().month().day()))")
                        .accessibilityShowsLargeContentViewer {
                            Text("\(calendar.component(.day, from: date))")
                        }
                    }
                }
            }
        }
        // Seven columns can't grow with the largest text sizes: cap the grid and let a long press
        // show the day in the large content viewer. VoiceOver reads the full label either way.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func exceededAmountText(_ minutes: Int) -> String {
        let format = AppLocalization.string("calendar.limit.exceeded.amount.short", defaultValue: "+%@", locale: locale)
        return String(format: format, locale: locale, arguments: [DurationFormatter.string(minutes: minutes)])
    }

    private func accessibilityLabel(for date: Date, shiftCount: Int, breach: WorkLimitBreach?, isExceeded: Bool, note: RegionDayNote?) -> String {
        let dateText = date.formatted(.dateTime.year().month(.wide).day().locale(locale))
        let shiftCountFormat = AppLocalization.string("calendar.shift.count", defaultValue: "%d shifts", locale: locale)
        var label = "\(dateText), \(String(format: shiftCountFormat, locale: locale, arguments: [shiftCount]))"
        if let note { label += ", \(DayNoteBadge.description(note, locale: locale))" }
        if let breach {
            let format = AppLocalization.string(
                "calendar.limit.exceeded.accessibility.amount",
                defaultValue: "This date is within a period above your hour setting by %@",
                locale: locale
            )
            label += ", \(String(format: format, locale: locale, arguments: [DurationFormatter.string(minutes: breach.exceededMinutes)]))"
        } else if isExceeded {
            label += ", \(AppLocalization.string("calendar.limit.exceeded.accessibility", defaultValue: "This date is within a period above your hour setting", locale: locale))"
        }
        return label
    }
}

/// The small "off" / "work" mark on a month grid day: a public holiday or break day, or a weekend
/// day worked to make up for a break (China's 调休).
struct DayNoteBadge: View {
    @Environment(\.locale) private var locale
    let note: RegionDayNote

    var body: some View {
        let isWork = note.kind == .makeupWorkday
        Text(AppLocalization.string(isWork ? "calendar.badge.work" : "calendar.badge.off", defaultValue: isWork ? "W" : "Off", locale: locale))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(isWork ? Color.primary : Color.statusDanger)
            .padding(.horizontal, 2)
            .background(
                (isWork ? Color.secondary : Color.red).opacity(0.12),
                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
            )
            .accessibilityHidden(true)
    }

    static func description(_ note: RegionDayNote, locale: Locale) -> String {
        let key: String = switch note.kind {
        case .holiday: "calendar.dayNote.holiday"
        case .dayOff: "calendar.dayNote.dayOff"
        case .makeupWorkday: "calendar.dayNote.makeupWorkday"
        }
        let format = AppLocalization.string(key, defaultValue: "%@", locale: locale)
        return String(format: format, locale: locale, note.title)
    }
}

struct YearHeatView: View {
    let year: Date; let shifts: [Shift]; let breaks: [ShiftBreak]; let breaches: [WorkLimitBreach]
    @Binding var selectedDate: Date
    @Binding var display: CalendarDisplay
    let columns = Array(repeating: GridItem(.flexible()), count: 3)

    var body: some View {
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        LazyVGrid(columns: columns) {
            ForEach(1...12, id: \.self) { month in
                let date = Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: year), month: month, day: 1))!
                let minutes = shifts.filter { Calendar.current.isDate($0.scheduledStart, equalTo: date, toGranularity: .month) }
                    .reduce(0) { $0 + ModelAdapters.workInterval(for: $1, breaksByShift: breaksByShift).effectiveMinutes }
                let monthInterval = Calendar.current.dateInterval(of: .month, for: date)!
                let isExceeded = breaches.contains { $0.overlaps(monthInterval) }
                Button { selectedDate = date; display = .month } label: {
                    VStack { Text(date, format: .dateTime.month(.abbreviated)); Text(DurationFormatter.string(minutes: minutes)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                        .frame(maxWidth: .infinity, minHeight: 70)
                        .background(Color.accentColor.opacity(min(0.55, 0.07 + Double(minutes) / 12_000)), in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            if isExceeded {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.orange.opacity(0.28), lineWidth: 1)
                            }
                        }
                }.buttonStyle(.plain)
                    .accessibilityValue(isExceeded ? Text("calendar.limit.exceeded.accessibility") : Text(""))
            }
        }
    }
}

extension Calendar {
    /// A copy whose weeks start on `weekday` (1 = Sunday ... 7 = Saturday); out-of-range values are clamped.
    func withFirstWeekday(_ weekday: Int) -> Calendar {
        var calendar = self
        calendar.firstWeekday = Swift.min(7, Swift.max(1, weekday))
        return calendar
    }

    /// Weekday header labels in the app language, starting from `firstWeekday`.
    func orderedVeryShortWeekdaySymbols(locale: Locale) -> [String] {
        var calendar = self
        calendar.locale = locale
        let symbols = calendar.veryShortWeekdaySymbols
        guard !symbols.isEmpty else { return [] }
        let first = Swift.min(Swift.max(firstWeekday, 1), symbols.count) - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    func monthGridInterval(containing month: Date) -> DateInterval {
        let monthStart = dateInterval(of: .month, for: month)?.start ?? startOfDay(for: month)
        let leading = (component(.weekday, from: monthStart) - firstWeekday + 7) % 7
        let start = date(byAdding: .day, value: -leading, to: monthStart) ?? monthStart
        let end = date(byAdding: .day, value: 42, to: start) ?? start
        return DateInterval(start: start, end: end)
    }
}

struct ShiftRow: View {
    @Environment(\.locale) private var locale
    let shift: Shift; let job: Job?; let breaks: [ShiftBreak]
    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: job?.colorHex ?? "999999")).frame(width: 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(job?.displayName ?? AppLocalization.string("job.unknown")).font(.headline)
                Text("\(shift.scheduledStart.formatted(date: .omitted, time: .shortened)) – \(shift.scheduledEnd.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline.monospacedDigit())
                if !breaks.isEmpty { Text(String(format: AppLocalization.string("shift.break.minutes"), breaks.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) })).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(shift.status.localizedTitle(locale: locale)).font(.caption).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }.padding(12).insetBlock()
    }
}

struct DayDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.appRegion) private var region
    @Query(sort: \Shift.scheduledStart) private var allShifts: [Shift]
    @Query private var jobs: [Job]
    @Query private var breaks: [ShiftBreak]
    @Query private var rates: [WageRate]
    @Query private var premiumRules: [PremiumRule]
    @Query private var settings: [UserSettings]
    @Query private var vacationPeriods: [VacationPeriod]
    let date: Date
    /// Shown as the right-hand column of the wide calendar instead of in its own sheet.
    var embedded = false
    @State private var showingNewShift = false
    @State private var editingShift: Shift?

    private struct ExceededPeriodSummary {
        let interval: DateInterval
        let workedMinutes: Int
        let exceededMinutes: Int
        let kind: WorkLimitIntervalKind
    }

    private var dayShifts: [Shift] {
        allShifts.filter { !$0.isDeleted && Calendar.current.isDate($0.scheduledStart, inSameDayAs: date) }
    }

    private var totalMinutes: Int {
        dayShifts.filter { $0.status != .cancelled }.reduce(0) { result, shift in
            let breakMinutes = breaks.filter { $0.shiftID == shift.id && !$0.isActual }.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) }
            return result + max(0, Int(shift.scheduledEnd.timeIntervalSince(shift.scheduledStart) / 60) - breakMinutes)
        }
    }

    private var estimatedTotal: Decimal {
        guard let day = Calendar.current.dateInterval(of: .day, for: date) else { return 0 }
        let currencyCode = settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode
        let data = WageBatch.Data(
            jobs: jobs, shifts: allShifts, breaks: breaks, rates: rates, premiumRules: premiumRules,
            weekStartDay: settings.first?.weekStartDay ?? 2,
            currencyFractionDigits: CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale),
            locale: locale,
            region: settings.first?.region ?? .japan
        )
        return WageBatch.calculate(data, interval: day, source: .scheduled)
            .reduce(Decimal.zero) { $0 + $1.1.total }
    }

    private var exceededPeriodSummary: ExceededPeriodSummary? {
        let value = settings.first ?? UserSettings()
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        let intervals = allShifts
            .filter { !$0.isDeleted && $0.status != .cancelled }
            .map { ModelAdapters.workInterval(for: $0, breaksByShift: breaksByShift) }
        guard let day = Calendar.current.dateInterval(of: .day, for: date) else { return nil }
        let standardBreaches = value.workLimitEnabled
            ? WorkLimitEngine.exceededIntervals(
                overlapping: day,
                shifts: intervals,
                limitMinutes: value.weeklyLimitMinutes,
                weekStartDay: value.weekStartDay,
                includeRollingSevenDays: value.rollingSevenDayCheckEnabled
            )
            : []
        let breaches = WorkLimitEngine.applyingVacationOverrides(
            to: standardBreaches,
            overlapping: day,
            shifts: intervals,
            vacations: vacationLimits
        )
        guard let breach = WorkLimitEngine.preferredBreach(containing: date, in: breaches) else { return nil }
        return ExceededPeriodSummary(
            interval: breach.interval,
            workedMinutes: breach.minutes,
            exceededMinutes: breach.exceededMinutes,
            kind: breach.kind
        )
    }

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack {
                content
                    .navigationTitle("calendar.day.detail.title")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton { dismiss() } } }
            }
        }
    }

    private var content: some View {
            GlassList(showsBackdrop: !embedded) {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(date, format: .dateTime.year().month(.wide).day().weekday(.wide)).font(.title2.bold())
                        if let note = region.dayNote(for: date, locale: locale) {
                            Label(DayNoteBadge.description(note, locale: locale), systemImage: note.kind == .makeupWorkday ? "briefcase" : "sun.max")
                                .font(.subheadline)
                                .foregroundStyle(note.kind == .makeupWorkday ? Color.primary : Color.statusDanger)
                                .accessibilityIdentifier("calendar.day.note")
                        }
                        if region == .chinaMainland,
                           !ChineseHolidays.hasOfficialSchedule(for: Calendar.current.component(.year, from: date)) {
                            Text(String(
                                format: AppLocalization.string("calendar.schedule.missing", defaultValue: "The %d holiday arrangement isn't bundled yet: only statutory holidays and weekends are shown.", locale: locale),
                                Calendar.current.component(.year, from: date)
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        HStack {
                            LabeledContent("earnings.hours", value: DurationFormatter.string(minutes: totalMinutes))
                            Spacer()
                            Text(CurrencyFormatter.string(
                                estimatedTotal,
                                code: settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode,
                                locale: locale
                            )).font(.headline.monospacedDigit())
                        }
                    }
                    .accessibilityIdentifier("calendar.day.detail")
                }
                if let period = exceededPeriodSummary {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(LocalizedStringKey(limitTitleKey(period.kind)), systemImage: "clock.badge.exclamationmark")
                                .font(.headline)
                                .foregroundStyle(Color.statusCaution)
                                .accessibilityIdentifier("calendar.week.limit.detail")
                            Text(PeriodHeadingFormatter.range(period.interval, locale: locale, calendar: workWeekCalendar))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("calendar.week.limit.range")
                            HStack(spacing: 24) {
                                weekMetric(
                                    limitWorkedKey(period.kind),
                                    minutes: period.workedMinutes,
                                    identifier: "calendar.week.limit.worked"
                                )
                                weekMetric("calendar.limit.week.exceeded", minutes: period.exceededMinutes, identifier: "calendar.week.limit.exceeded", color: .statusCaution)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section("calendar.day.shifts") {
                    if dayShifts.isEmpty {
                        ContentUnavailableView("calendar.empty.day", systemImage: "calendar")
                            .accessibilityIdentifier("calendar.day.empty")
                    }
                    ForEach(dayShifts) { shift in
                        Button { editingShift = shift } label: {
                            ShiftRow(shift: shift, job: jobs.first { $0.id == shift.jobID }, breaks: breaks.filter { $0.shiftID == shift.id })
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("calendar.day.shift")
                    }
                }
                Section {
                    Button { showingNewShift = true } label: {
                        Label("calendar.day.add", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("calendar.day.add")
                }
            }
            .sheet(isPresented: $showingNewShift) { ShiftEditorView(initialDate: date) }
            .sheet(item: $editingShift) { ShiftEditorView(shift: $0) }
    }

    private func weekMetric(_ key: String, minutes: Int, identifier: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(key))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(DurationFormatter.string(minutes: minutes))
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var workWeekCalendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = settings.first?.weekStartDay ?? 2
        return calendar
    }

    private func limitTitleKey(_ kind: WorkLimitIntervalKind) -> String {
        switch kind {
        case .calendarWeek: "calendar.limit.week.title"
        case .rollingSevenDays: "calendar.limit.rolling.title"
        case .vacationRollingSevenDays: "calendar.limit.vacation.title"
        }
    }

    private func limitWorkedKey(_ kind: WorkLimitIntervalKind) -> String {
        switch kind {
        case .calendarWeek: "calendar.limit.week.worked"
        case .rollingSevenDays: "calendar.limit.rolling.worked"
        case .vacationRollingSevenDays: "calendar.limit.vacation.worked"
        }
    }

    private var vacationLimits: [VacationLimitInterval] {
        let calendar = Calendar.current
        return vacationPeriods.compactMap { period in
            let start = calendar.startOfDay(for: period.startDate)
            let endDay = calendar.startOfDay(for: period.endDate)
            guard let end = calendar.date(byAdding: .day, value: 1, to: endDay), end > start else { return nil }
            return VacationLimitInterval(
                id: period.id,
                interval: DateInterval(start: start, end: end),
                allowedMinutesPerSevenDays: period.allowedMinutesPerSevenDays
            )
        }
    }
}
