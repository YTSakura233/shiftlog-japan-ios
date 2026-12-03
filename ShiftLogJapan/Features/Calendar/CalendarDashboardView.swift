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
        case .month: String(localized: "calendar.month", defaultValue: "Month", locale: locale)
        case .week: String(localized: "calendar.week", defaultValue: "Week", locale: locale)
        case .day: String(localized: "calendar.day", defaultValue: "Day", locale: locale)
        case .year: String(localized: "calendar.year", defaultValue: "Year", locale: locale)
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
    @State private var selectedDate = Date()
    @State private var display: CalendarDisplay = .month
    @State private var editingShift: Shift?
    @State private var showingDayDetail = false
    @State private var showingNewShift = false

    private var activeShifts: [Shift] { shifts.filter { !$0.isDeleted && $0.status != .cancelled } }

    var body: some View {
        let breaches = workLimitBreaches
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    summary
                    Picker("calendar.view", selection: $display) {
                        ForEach(CalendarDisplay.allCases) { Text($0.localizedTitle(locale: locale)).tag($0) }
                    }.pickerStyle(.segmented)
                    periodHeader
                    if !breaches.isEmpty { exceededRangeLegend(breaches) }
                    switch display {
                    case .month:
                        MonthGridView(month: selectedDate, shifts: activeShifts, jobs: jobs, breaches: breaches, selectedDate: $selectedDate) { date in
                            selectedDate = date
                            showingDayDetail = true
                        }
                    case .week: weekView(breaches: breaches)
                    case .day: dayView(breaches: breaches)
                    case .year: YearHeatView(year: selectedDate, shifts: activeShifts, breaks: breaks, breaches: breaches, selectedDate: $selectedDate, display: $display)
                    }
                }.padding()
            }
            .contentMargins(.bottom, 88, for: .scrollContent)
            .simultaneousGesture(periodSwipeGesture)
            .overlay(alignment: .bottomTrailing) {
                addShiftButton
                    .padding(.trailing, 20)
                    .padding(.bottom, 16)
            }
            .navigationTitle("app.name")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("calendar.today") { selectedDate = Date() } } }
            .sheet(item: $editingShift) { ShiftEditorView(shift: $0) }
            .sheet(isPresented: $showingDayDetail) { DayDetailView(date: selectedDate) }
            .sheet(isPresented: $showingNewShift) { ShiftEditorView(initialDate: selectedDate) }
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
        let intervals = monthShifts.map(interval(for:))
        let minutes = intervals.reduce(0) { $0 + $1.effectiveMinutes }
        let currentRisk = risk(containing: Date())
        let next = activeShifts.first { $0.scheduledEnd > Date() }
        return VStack(alignment: .leading, spacing: 12) {
            if let next, let job = job(next.jobID) {
                Label("summary.next", systemImage: "clock.badge.checkmark").font(.caption).foregroundStyle(.secondary)
                HStack { Circle().fill(Color(hex: job.colorHex)).frame(width: 10); Text(job.displayName).font(.headline); Spacer(); Text(next.scheduledStart, format: .dateTime.weekday().hour().minute()) }
            } else { Label("summary.noNext", systemImage: "calendar.badge.plus") }
            Divider()
            HStack {
                metric("summary.monthHours", DurationFormatter.string(minutes: minutes))
                metric("summary.workDays", "\(Set(monthShifts.map { Calendar.current.startOfDay(for: $0.scheduledStart) }).count)")
                metric("summary.weekRisk", DurationFormatter.string(minutes: currentRisk.minutes), color: riskColor(currentRisk.level))
            }
            if currentRisk.level != .safe {
                Label(riskText(currentRisk), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(riskColor(currentRisk.level))
            }
        }.appCard()
    }

    private func metric(_ key: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading) { Text(LocalizedStringKey(key)).font(.caption).foregroundStyle(.secondary); Text(value).font(.headline.monospacedDigit()).foregroundStyle(color) }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var periodHeader: some View {
        HStack {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            VStack(spacing: 3) {
                Text(periodHeading.title)
                    .font(.title3.bold())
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
            Button { move(1) } label: { Image(systemName: "chevron.right") }
        }.buttonStyle(.bordered)
    }

    private func weekView(breaches: [WorkLimitBreach]) -> some View {
        let interval = workWeekCalendar.dateInterval(of: .weekOfYear, for: selectedDate)!
        let weekShifts = activeShifts.filter { $0.scheduledStart < interval.end && $0.scheduledEnd > interval.start }
        return VStack(spacing: 10) {
            let currentRisk = weeklyRisk(containing: selectedDate)
            HStack {
                metric("summary.scheduled", DurationFormatter.string(minutes: currentRisk.minutes))
                metric(
                    currentRisk.level == .exceeded ? "summary.exceeded" : "summary.remaining",
                    DurationFormatter.string(minutes: currentRisk.level == .exceeded ? currentRisk.exceededMinutes : currentRisk.remainingMinutes),
                    color: riskColor(currentRisk.level)
                )
            }
            .appCard()
            ForEach(0..<7, id: \.self) { offset in
                let date = Calendar.current.date(byAdding: .day, value: offset, to: interval.start)!
                daySection(date, shifts: weekShifts.filter { Calendar.current.isDate($0.scheduledStart, inSameDayAs: date) }, isExceeded: isExceeded(date, in: breaches))
            }
        }
    }

    private func dayView(breaches: [WorkLimitBreach]) -> some View {
        let dayShifts = activeShifts.filter { Calendar.current.isDate($0.scheduledStart, inSameDayAs: selectedDate) }
        return daySection(selectedDate, shifts: dayShifts, isExceeded: isExceeded(selectedDate, in: breaches))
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

    private func interval(for shift: Shift) -> ShiftInterval {
        let relevant = breaks.filter { $0.shiftID == shift.id && !$0.isActual }
        let minutes = relevant.reduce(0) { $0 + max(0, Int($1.end.timeIntervalSince($1.start) / 60)) }
        let breakIntervals = relevant.map { BreakInterval(start: $0.start, end: $0.end) }
        return ShiftInterval(id: shift.id, jobID: shift.jobID, start: shift.scheduledStart, end: shift.scheduledEnd, breakMinutes: minutes, breaks: breakIntervals, isCancelled: shift.status == .cancelled)
    }

    private func risk(containing date: Date) -> WorkRisk {
        let value = settings.first ?? UserSettings()
        let intervals = activeShifts.map(interval(for:))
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
        let intervals = activeShifts.map(interval(for:))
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
        switch level { case .safe: .green; case .caution: .orange; case .warning: .orange; case .exceeded: .red }
    }

    private var workLimitBreaches: [WorkLimitBreach] {
        let value = settings.first ?? UserSettings()
        let intervals = activeShifts.map(interval(for:))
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

    private var visibleRange: DateInterval {
        let calendar = Calendar.current
        switch display {
        case .year:
            return calendar.dateInterval(of: .year, for: selectedDate)!
        case .month:
            return calendar.monthGridInterval(containing: selectedDate)
        case .week:
            return workWeekCalendar.dateInterval(of: .weekOfYear, for: selectedDate)!
        case .day:
            return calendar.dateInterval(of: .day, for: selectedDate)!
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
                        .foregroundStyle(.orange)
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

    private var periodSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let horizontal = value.translation.width
                guard abs(horizontal) > abs(value.translation.height), abs(horizontal) >= 50 else { return }
                withAnimation(.easeInOut(duration: 0.2)) { move(horizontal < 0 ? 1 : -1) }
            }
    }

    private func move(_ amount: Int) {
        let component: Calendar.Component = switch display { case .year: .year; case .month: .month; case .week: .weekOfYear; case .day: .day }
        selectedDate = Calendar.current.date(byAdding: component, value: amount, to: selectedDate) ?? selectedDate
    }
}

struct MonthGridView: View {
    @Environment(\.locale) private var locale
    let month: Date
    let shifts: [Shift]
    let jobs: [Job]
    let breaches: [WorkLimitBreach]
    @Binding var selectedDate: Date
    let onSelect: (Date) -> Void
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        let calendar = Calendar.current
        let monthStart = month.startOfMonth
        let gridStart = calendar.monthGridInterval(containing: month).start
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(calendar.veryShortWeekdaySymbols, id: \.self) { Text($0).font(.caption2).foregroundStyle(.secondary) }
            ForEach(0..<42, id: \.self) { index in
                let date = calendar.date(byAdding: .day, value: index, to: gridStart)!
                let dayShifts = shifts.filter { calendar.isDate($0.scheduledStart, inSameDayAs: date) }
                let isCurrentMonth = calendar.isDate(date, equalTo: monthStart, toGranularity: .month)
                let dayInterval = calendar.dateInterval(of: .day, for: date)!
                let isExceeded = breaches.contains { $0.overlaps(dayInterval) }
                let preferredBreach = WorkLimitEngine.preferredBreach(containing: date, in: breaches, calendar: calendar)
                Button { selectedDate = date; onSelect(date) } label: {
                    VStack(spacing: 3) {
                        Text("\(calendar.component(.day, from: date))").font(.subheadline.bold())
                        HStack(spacing: 2) {
                            ForEach(dayShifts.prefix(3)) { shift in Circle().fill(Color(hex: jobs.first { $0.id == shift.jobID }?.colorHex ?? "999999")).frame(width: 6, height: 6) }
                        }
                        Text(dayShifts.isEmpty ? " " : DurationFormatter.string(minutes: dayShifts.reduce(0) { $0 + Int($1.scheduledEnd.timeIntervalSince($1.scheduledStart) / 60) }))
                            .font(.system(size: 8)).lineLimit(1)
                        Text(preferredBreach.map { exceededAmountText($0.exceededMinutes) } ?? " ")
                            .font(.system(size: 8, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.orange.opacity(0.9))
                            .lineLimit(1)
                    }
                    .opacity(isCurrentMonth ? 1 : 0.45)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .contentShape(Rectangle())
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(calendar.isDate(date, inSameDayAs: selectedDate) ? Color.accentColor.opacity(0.15) : (calendar.isDateInToday(date) ? Color.secondary.opacity(0.10) : Color.clear))
                            .overlay {
                                if isExceeded {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.orange.opacity(0.07))
                                }
                            }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accessibilityLabel(for: date, shiftCount: dayShifts.count, breach: preferredBreach, isExceeded: isExceeded))
                .accessibilityIdentifier("calendar.day.\(date.formatted(.iso8601.year().month().day()))")
            }
        }
    }

    private func exceededAmountText(_ minutes: Int) -> String {
        let format = AppLocalization.string("calendar.limit.exceeded.amount.short", defaultValue: "+%@", locale: locale)
        return String(format: format, locale: locale, arguments: [DurationFormatter.string(minutes: minutes)])
    }

    private func accessibilityLabel(for date: Date, shiftCount: Int, breach: WorkLimitBreach?, isExceeded: Bool) -> String {
        let dateText = date.formatted(.dateTime.year().month(.wide).day().locale(locale))
        let shiftCountFormat = AppLocalization.string("calendar.shift.count", defaultValue: "%d shifts", locale: locale)
        var label = "\(dateText), \(String(format: shiftCountFormat, locale: locale, arguments: [shiftCount]))"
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

struct YearHeatView: View {
    let year: Date; let shifts: [Shift]; let breaks: [ShiftBreak]; let breaches: [WorkLimitBreach]
    @Binding var selectedDate: Date
    @Binding var display: CalendarDisplay
    let columns = Array(repeating: GridItem(.flexible()), count: 3)

    var body: some View {
        LazyVGrid(columns: columns) {
            ForEach(1...12, id: \.self) { month in
                let date = Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: year), month: month, day: 1))!
                let minutes = shifts.filter { Calendar.current.isDate($0.scheduledStart, equalTo: date, toGranularity: .month) }.reduce(0) { $0 + Int($1.scheduledEnd.timeIntervalSince($1.scheduledStart) / 60) }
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

private extension Calendar {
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
                Text(job?.displayName ?? String(localized: "job.unknown")).font(.headline)
                Text("\(shift.scheduledStart.formatted(date: .omitted, time: .shortened)) – \(shift.scheduledEnd.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline.monospacedDigit())
                if !breaks.isEmpty { Text(String(format: String(localized: "shift.break.minutes"), breaks.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) })).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(shift.status.localizedTitle(locale: locale)).font(.caption).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }.padding(12).background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct DayDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Query(sort: \Shift.scheduledStart) private var allShifts: [Shift]
    @Query private var jobs: [Job]
    @Query private var breaks: [ShiftBreak]
    @Query private var rates: [WageRate]
    @Query private var premiumRules: [PremiumRule]
    @Query private var settings: [UserSettings]
    @Query private var vacationPeriods: [VacationPeriod]
    let date: Date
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
        dayShifts.filter { $0.status != .cancelled }.reduce(Decimal.zero) { total, shift in
            guard let job = jobs.first(where: { $0.id == shift.jobID }) else { return total }
            let result = try? CalculationEngine.calculate(
                start: shift.scheduledStart,
                end: shift.scheduledEnd,
                breaks: ModelAdapters.breaks(for: shift.id, actual: false, all: breaks),
                hourlyRate: ModelAdapters.wageRate(for: shift.jobID, on: shift.scheduledStart, rates: rates),
                premiums: ModelAdapters.premiumSpecs(for: shift.jobID, on: shift.scheduledStart, rules: premiumRules),
                transport: shift.transportAmount,
                bonus: shift.bonusAmount,
                deduction: shift.deductionAmount,
                roundingInterval: job.roundingIntervalMinutes,
                roundingDirection: job.roundingDirection,
                wageRoundingUnit: job.wageRoundingUnit,
                currencyFractionDigits: CurrencyFormatter.fractionDigits(
                    code: settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode,
                    locale: locale
                )
            )
            return total + (result?.total ?? 0)
        }
    }

    private var exceededPeriodSummary: ExceededPeriodSummary? {
        let value = settings.first ?? UserSettings()
        let intervals = allShifts
            .filter { !$0.isDeleted && $0.status != .cancelled }
            .map { shift in
                let scheduledBreaks = breaks.filter { $0.shiftID == shift.id && !$0.isActual }
                return ShiftInterval(
                    id: shift.id,
                    jobID: shift.jobID,
                    start: shift.scheduledStart,
                    end: shift.scheduledEnd,
                    breakMinutes: scheduledBreaks.reduce(0) { $0 + max(0, Int($1.end.timeIntervalSince($1.start) / 60)) },
                    breaks: scheduledBreaks.map { BreakInterval(start: $0.start, end: $0.end) },
                    isCancelled: false
                )
            }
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
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(date, format: .dateTime.year().month(.wide).day().weekday(.wide)).font(.title2.bold())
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
                                .foregroundStyle(.orange)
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
                                weekMetric("calendar.limit.week.exceeded", minutes: period.exceededMinutes, identifier: "calendar.week.limit.exceeded", color: .orange)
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
            .navigationTitle("calendar.day.detail.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton { dismiss() } } }
            .sheet(isPresented: $showingNewShift) { ShiftEditorView(initialDate: date) }
            .sheet(item: $editingShift) { ShiftEditorView(shift: $0) }
        }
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
