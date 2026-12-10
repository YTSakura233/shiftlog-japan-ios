import SwiftUI
import SwiftData

/// How a new shift repeats. Copies keep the same clock times and land every `weeks` weeks until
/// (and including) the chosen end date.
enum ShiftRepeatRule: String, CaseIterable, Identifiable {
    case none, weekly, biweekly, everyFourWeeks
    var id: String { rawValue }

    var weeks: Int {
        switch self {
        case .none: 0
        case .weekly: 1
        case .biweekly: 2
        case .everyFourWeeks: 4
        }
    }

    var titleKey: LocalizedStringKey {
        switch self {
        case .none: "shift.repeat.none"
        case .weekly: "shift.repeat.weekly"
        case .biweekly: "shift.repeat.biweekly"
        case .everyFourWeeks: "shift.repeat.every4"
        }
    }

    /// Number of shifts from `start` up to the day of `until`, the first included, at most 53.
    func occurrenceCount(start: Date, until: Date, calendar: Calendar = .current) -> Int {
        guard weeks > 0 else { return 1 }
        let lastDay = calendar.startOfDay(for: until)
        var count = 1
        while count < 53,
              let next = calendar.date(byAdding: .weekOfYear, value: count * weeks, to: start),
              calendar.startOfDay(for: next) <= lastDay {
            count += 1
        }
        return count
    }
}

private struct BreakDraft: Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date

    var interval: BreakInterval { BreakInterval(start: start, end: end) }
}

struct ShiftEditorView: View {
    private enum FieldID {
        static let job = "shift.field.job"
        static let schedule = "shift.field.schedule"
        static let actual = "shift.field.actual"
        static let errorSummary = "shift.form.errorSummary"
    }

    private enum ConfirmationKind {
        case saveSeries, deleteSeries
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \Job.createdAt) private var jobs: [Job]
    @Query private var allShifts: [Shift]
    @Query private var allBreaks: [ShiftBreak]
    @Query private var rates: [WageRate]
    @Query private var premiumRules: [PremiumRule]
    @Query private var settings: [UserSettings]
    @Query private var vacationPeriods: [VacationPeriod]

    let shift: Shift?
    let confirmationMode: Bool
    @State private var jobID: UUID?
    @State private var status: ShiftStatus = .scheduled
    @State private var start: Date
    @State private var end: Date
    @State private var scheduledBreakDrafts: [BreakDraft] = []
    @State private var actualConfirmed = false
    @State private var actualStart: Date
    @State private var actualEnd: Date
    @State private var actualBreakDrafts: [BreakDraft] = []
    @State private var transportAmount: Decimal = 0
    @State private var bonusAmount: Decimal = 0
    @State private var deductionAmount: Decimal = 0
    @State private var notes = ""
    @State private var repeatRule = ShiftRepeatRule.none
    @State private var repeatUntil: Date
    @State private var issues: [FormIssue] = []
    @State private var conflictShift: Shift?
    @State private var riskMessage: String?
    @State private var showingCopy = false
    @State private var viewingConflict: Shift?
    @State private var confirmationKind: ConfirmationKind?
    @State private var showingConfirmation = false
    @State private var showingDeleteAlert = false
    @State private var schedulePickerRevision = 0
    @State private var isHydrating = true
    @State private var didHydrate = false
    @State private var scrollRequest = 0
    @AccessibilityFocusState private var errorSummaryFocused: Bool

    private var currencyCode: String {
        CurrencyCatalog.validated(settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode)
    }

    private func money(_ amount: Decimal) -> String {
        CurrencyFormatter.string(amount, code: currencyCode, locale: locale)
    }

    init(shift: Shift? = nil, copying: Bool = false, initialDate: Date = Date(), confirmationMode: Bool = false) {
        self.shift = copying ? nil : shift
        self.confirmationMode = confirmationMode && !copying && shift != nil
        let calendar = Calendar.current
        let defaultRange = ShiftDateLinker.defaultRange(for: initialDate, calendar: calendar)
        let defaultStart = defaultRange.start
        let defaultEnd = defaultRange.end
        let sourceStart = shift?.scheduledStart ?? defaultStart
        let sourceEnd = shift?.scheduledEnd ?? defaultEnd
        _start = State(initialValue: sourceStart)
        _end = State(initialValue: sourceEnd)
        _repeatUntil = State(initialValue: calendar.date(byAdding: .weekOfYear, value: 4, to: sourceStart) ?? sourceStart)
        _actualStart = State(initialValue: shift?.actualStart ?? sourceStart)
        _actualEnd = State(initialValue: shift?.actualEnd ?? sourceEnd)
        if let shift {
            _jobID = State(initialValue: shift.jobID)
            _status = State(initialValue: shift.status)
            _actualConfirmed = State(initialValue: confirmationMode || shift.actualConfirmed)
            _transportAmount = State(initialValue: shift.transportAmount)
            _bonusAmount = State(initialValue: shift.bonusAmount)
            _deductionAmount = State(initialValue: shift.deductionAmount)
            _notes = State(initialValue: shift.notes)
        }
    }

    var body: some View {
        NavigationStack {
            editorPresented
        }
    }

    private var editorChrome: some View {
        editorScrollContainer
            .navigationTitle(confirmationMode ? "shift.confirm.title" : (shift == nil ? "shift.add" : "shift.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { SheetConfirmButton { validateAndSave() } }
            }
            .numericKeyboardDoneButton()
            .onAppear { hydrateDefaults() }
    }

    private var editorObservedSchedule: some View {
        editorChrome
            .onChange(of: jobID) { oldValue, newValue in
                clearResolvedIssues()
                guard oldValue != newValue, !isHydrating, shift == nil,
                      let newValue, let job = jobs.first(where: { $0.id == newValue }) else { return }
                applyJobDefaults(job)
            }
            .onChange(of: status) { _, _ in clearResolvedIssues() }
            .onChange(of: scheduledBreakDrafts) { _, _ in clearResolvedIssues() }
    }

    private var editorObservedActual: some View {
        editorObservedSchedule
            .onChange(of: actualConfirmed) { _, confirmed in
                // Start the actual record from the current schedule instead of stale defaults captured on open.
                if confirmed, !isHydrating, shift?.actualConfirmed != true {
                    actualStart = start
                    actualEnd = end
                    actualBreakDrafts = scheduledBreakDrafts
                }
                clearResolvedIssues()
            }
            .onChange(of: actualStart) { _, _ in clearResolvedIssues() }
            .onChange(of: actualEnd) { _, _ in clearResolvedIssues() }
            .onChange(of: actualBreakDrafts) { _, _ in clearResolvedIssues() }
    }

    private var editorAlerts: some View {
        editorObservedActual
            .alert("risk.title", isPresented: riskAlertPresented) {
                Button("common.back", role: .cancel) { riskMessage = nil }
                Button("risk.saveAnyway") { riskMessage = nil; requestPersist() }
            } message: { Text(riskMessage ?? "") }
            .confirmationDialog(confirmationTitle, isPresented: $showingConfirmation, titleVisibility: .visible) {
                confirmationActions
            }
    }

    private var editorPresented: some View {
        editorAlerts
            .sheet(isPresented: $showingCopy) { ShiftEditorView(shift: shift, copying: true) }
            .sheet(item: $viewingConflict) { ShiftEditorView(shift: $0) }
    }

    private var confirmationTitle: LocalizedStringKey {
        switch confirmationKind {
        case .saveSeries: "shift.series.edit.title"
        case .deleteSeries: "shift.series.delete.title"
        case nil: "common.notice"
        }
    }

    @ViewBuilder private var confirmationActions: some View {
        switch confirmationKind {
        case .saveSeries:
            Button("shift.series.this") { persist(scope: .thisOccurrence) }
            Button("shift.series.future") { persist(scope: .thisAndFuture) }
            Button("shift.series.all") { persist(scope: .entireSeries) }
            Button("common.cancel", role: .cancel) {}
        case .deleteSeries:
            Button("shift.series.this", role: .destructive) { deleteShift(scope: .thisOccurrence) }
            Button("shift.series.future", role: .destructive) { deleteShift(scope: .thisAndFuture) }
            Button("shift.series.all", role: .destructive) { deleteShift(scope: .entireSeries) }
            Button("common.cancel", role: .cancel) {}
        case nil:
            EmptyView()
        }
    }

    private func presentConfirmation(_ kind: ConfirmationKind) {
        confirmationKind = kind
        showingConfirmation = true
    }

    private var editorScrollContainer: some View {
        ScrollViewReader { proxy in
            editorForm(proxy: proxy)
                .onAppear {
                    guard confirmationMode else { return }
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(FieldID.actual, anchor: .top)
                        }
                    }
                }
                .onChange(of: scrollRequest) { _, _ in
                    withAnimation { proxy.scrollTo(FieldID.errorSummary, anchor: .top) }
                    errorSummaryFocused = true
                }
        }
    }

    private func editorForm(proxy: ScrollViewProxy) -> some View {
        GlassForm {
            errorContent(proxy: proxy)
            if jobs.isEmpty {
                ContentUnavailableView("job.empty", systemImage: "briefcase", description: Text("job.empty.description"))
            }
            scheduleSection
            actualSection
            Section("shift.section.money") {
                MoneyField("shift.transport", amount: $transportAmount, currencyCode: currencyCode, maximum: 1_000_000, accessibilityID: "shift.money.transport")
                MoneyField("shift.bonus", amount: $bonusAmount, currencyCode: currencyCode, maximum: 10_000_000, accessibilityID: "shift.money.bonus")
                MoneyField("shift.deduction", amount: $deductionAmount, currencyCode: currencyCode, maximum: 10_000_000, accessibilityID: "shift.money.deduction")
            }
            Section("shift.notes") {
                TextField("shift.notes.placeholder", text: $notes, axis: .vertical).lineLimit(2...6).glassField()
            }
            if shift != nil {
                Section {
                    Button { showingCopy = true } label: { Label("common.copy", systemImage: "doc.on.doc") }
                    Button("common.delete", role: .destructive) { requestDelete() }
                        .accessibilityIdentifier("shift.delete")
                        .alert("shift.delete.confirm", isPresented: $showingDeleteAlert) {
                            Button("common.delete", role: .destructive) { deleteShift(scope: .thisOccurrence) }
                                .accessibilityIdentifier("shift.delete.confirmAction")
                            Button("common.cancel", role: .cancel) {}
                        }
                }
            }
        }
        // Hours and pay stay visible while the form scrolls, instead of sitting below the fold.
        .safeAreaInset(edge: .bottom, spacing: 0) { estimateBar }
    }

    @ViewBuilder private func errorContent(proxy: ScrollViewProxy) -> some View {
        if !issues.isEmpty {
            Section {
                FormErrorSummary(issues: issues)
                    .accessibilityFocused($errorSummaryFocused)
                if let conflictShift {
                    Button { viewingConflict = conflictShift } label: {
                        Label("error.shift.viewConflict", systemImage: "calendar.badge.exclamationmark")
                    }
                    Button("common.back") { scrollToField(FieldID.schedule, proxy: proxy) }
                }
            }
            .id(FieldID.errorSummary)
        }
    }

    private var scheduleSection: some View {
        Section("shift.section.schedule") {
            Picker("shift.job", selection: $jobID) {
                Text("common.choose").tag(nil as UUID?)
                ForEach(jobs.filter(\.isActive)) { Text($0.displayName).tag(Optional($0.id)) }
            }
            .glassButton()
            .accessibilityIdentifier(FieldID.job)
            if let issue = issue(for: FieldID.job) { InlineFieldError(message: issue.message) }
            // A new shift is always planned; the status only matters once it exists.
            if shift != nil {
                Picker("shift.status", selection: $status) {
                    ForEach(ShiftStatus.allCases) { Text($0.localizedTitle(locale: locale)).tag($0) }
                }
                .glassButton()
                .accessibilityIdentifier("shift.status")
            }
            DateTimeField("shift.start", selection: linkedStart)
                .id("shift.start.\(schedulePickerRevision)")
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("shift.start")
            // The end is always the first time after the start: 22:00 → 03:00 ends the next day,
            // so there is no separate "overnight" switch to remember.
            DateTimeField(endsNextDay(start, end) ? "shift.end.nextDay" : "shift.end", selection: linkedEnd, showsDate: false)
                .id("shift.end.\(schedulePickerRevision)")
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("shift.end")
            if let issue = issue(for: FieldID.schedule) {
                InlineFieldError(message: issue.message)
            } else if let liveConflict = liveConflictShift {
                InlineFieldError(message: conflictDescription(liveConflict))
            }
            breakEditor(
                drafts: $scheduledBreakDrafts,
                rangeStart: start,
                rangeEnd: end,
                prefix: "scheduled",
                onAdd: { scheduledBreakDrafts = appendingBreak(to: scheduledBreakDrafts, rangeStart: start, rangeEnd: end) }
            )
            if shift == nil {
                Picker("shift.repeat", selection: $repeatRule) {
                    ForEach(ShiftRepeatRule.allCases) { rule in
                        Text(rule.titleKey).tag(rule)
                    }
                }
                .glassButton()
                .accessibilityIdentifier("shift.repeat")
                if repeatRule != .none {
                    DateField(
                        "shift.repeat.until",
                        selection: $repeatUntil,
                        in: start...(Calendar.current.date(byAdding: .year, value: 1, to: start) ?? start)
                    )
                    .accessibilityIdentifier("shift.repeat.until")
                    Text(repeatLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("shift.repeat.summary")
                }
            }
        }
        .id(FieldID.schedule)
    }

    @ViewBuilder private var estimateBar: some View {
        if let preview = livePreview {
            let hours = VStack(alignment: .leading, spacing: 2) {
                Text("earnings.hours").font(.caption).foregroundStyle(.secondary)
                Text(DurationFormatter.string(minutes: preview.effectiveMinutes)).font(.headline.monospacedDigit())
            }
            let total = Text(money(preview.total)).font(.title3.bold().monospacedDigit())
            // At accessibility text sizes the labels are dropped and both values share one line, so
            // the bar doesn't cover most of the form. VoiceOver still hears both labels.
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .firstTextBaseline) {
                        Label(DurationFormatter.string(minutes: preview.effectiveMinutes), systemImage: "clock")
                            .font(.headline.monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityLabel(Text("earnings.hours"))
                            .accessibilityValue(DurationFormatter.string(minutes: preview.effectiveMinutes))
                        Spacer()
                        total
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityLabel(Text("shift.preview"))
                            .accessibilityValue(money(preview.total))
                    }
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        hours
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("shift.preview").font(.caption).foregroundStyle(.secondary)
                            total
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            // Floats above the form, which scrolls behind it.
            .glassSurface(in: RoundedRectangle(cornerRadius: GlassMetrics.cardRadius, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("shift.estimate")
        }
    }

    private var actualSection: some View {
        Section("shift.section.actual") {
            Toggle("shift.actual.confirmed", isOn: $actualConfirmed)
                .accessibilityIdentifier("shift.actual.confirmed")
            if actualConfirmed {
                DateTimeField("shift.actual.start", selection: linkedActualStart)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("shift.actual.start")
                DateTimeField(endsNextDay(actualStart, actualEnd) ? "shift.actual.end.nextDay" : "shift.actual.end", selection: linkedActualEnd, showsDate: false)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("shift.actual.end")
                if let issue = issue(for: FieldID.actual) { InlineFieldError(message: issue.message) }
                breakEditor(
                    drafts: $actualBreakDrafts,
                    rangeStart: actualStart,
                    rangeEnd: actualEnd,
                    prefix: "actual",
                    onAdd: { actualBreakDrafts = appendingBreak(to: actualBreakDrafts, rangeStart: actualStart, rangeEnd: actualEnd) }
                )
            }
        }
        .id(FieldID.actual)
    }

    private var repeatLabel: String {
        repeatCount == 1
            ? AppLocalization.string("shift.repeat.none", defaultValue: "Does not repeat", locale: locale)
            : String(format: AppLocalization.string("shift.repeat.count", defaultValue: "%d shifts in total", locale: locale), repeatCount)
    }

    /// Shifts this save creates, the first included.
    private var repeatCount: Int {
        repeatRule.occurrenceCount(start: start, until: repeatUntil)
    }

    private func occurrenceStart(_ index: Int, from date: Date) -> Date? {
        Calendar.current.date(byAdding: .weekOfYear, value: index * repeatRule.weeks, to: date)
    }

    private var liveConflictShift: Shift? {
        guard let jobID, end > start, status != .cancelled else { return nil }
        let proposed = ShiftInterval(id: shift?.id ?? UUID(), jobID: jobID, start: start, end: end, breakMinutes: scheduledBreakMinutes, breaks: scheduledBreaks, isCancelled: false)
        let existing = existingIntervals
        guard let conflict = ConflictDetector.firstConflict(for: proposed, among: existing) else { return nil }
        return allShifts.first { $0.id == conflict.existingID }
    }

    private var riskAlertPresented: Binding<Bool> {
        Binding(
            get: { riskMessage != nil },
            set: { value in if !value { riskMessage = nil } }
        )
    }

    private var linkedStart: Binding<Date> {
        Binding(
            get: { start },
            set: { newValue in
                let delta = newValue.timeIntervalSince(start)
                start = newValue
                shiftBreakDrafts(&scheduledBreakDrafts, by: delta)
                end = ShiftDateLinker.normalizedEnd(start: newValue, end: end)
                clearResolvedIssues()
            }
        )
    }

    private var linkedActualStart: Binding<Date> {
        Binding(
            get: { actualStart },
            set: { newValue in
                let delta = newValue.timeIntervalSince(actualStart)
                actualStart = newValue
                shiftBreakDrafts(&actualBreakDrafts, by: delta)
                actualEnd = ShiftDateLinker.normalizedEnd(start: newValue, end: actualEnd)
                clearResolvedIssues()
            }
        )
    }

    private var linkedActualEnd: Binding<Date> {
        Binding(
            get: { actualEnd },
            set: { newValue in
                actualEnd = ShiftDateLinker.normalizedEnd(start: actualStart, end: newValue)
                clearResolvedIssues()
            }
        )
    }

    private func endsNextDay(_ start: Date, _ end: Date) -> Bool {
        !Calendar.current.isDate(start, inSameDayAs: end)
    }

    private var linkedEnd: Binding<Date> {
        Binding(
            get: { end },
            set: { newValue in
                end = ShiftDateLinker.normalizedEnd(start: start, end: newValue)
                clearResolvedIssues()
            }
        )
    }

    private var livePreview: WageCalculation? {
        guard let jobID, let job = jobs.first(where: { $0.id == jobID }), end > start else { return nil }
        return try? CalculationEngine.calculate(
            start: start,
            end: end,
            breaks: scheduledBreaks,
            hourlyRate: ModelAdapters.wageRate(for: jobID, on: start, rates: rates),
            premiums: ModelAdapters.premiumSpecs(for: jobID, on: start, rules: premiumRules),
            transport: transportAmount,
            bonus: bonusAmount,
            deduction: deductionAmount,
            roundingInterval: job.roundingIntervalMinutes,
            roundingDirection: job.roundingDirection,
            wageRoundingUnit: job.wageRoundingUnit,
            currencyFractionDigits: CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale),
            overtime: WageBatch.overtimeContext(batchData, job: job, start: start, excluding: shift?.id),
            region: settings.first?.region ?? .japan
        )
    }

    private var batchData: WageBatch.Data {
        WageBatch.Data(
            jobs: jobs, shifts: allShifts, breaks: allBreaks, rates: rates, premiumRules: premiumRules,
            weekStartDay: settings.first?.weekStartDay ?? 2,
            currencyFractionDigits: CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale),
            locale: locale,
            region: settings.first?.region ?? .japan
        )
    }

    private var existingIntervals: [ShiftInterval] {
        let breaksByShift = ModelAdapters.breaksByShift(allBreaks)
        return allShifts.filter { !$0.isDeleted }.map { ModelAdapters.workInterval(for: $0, breaksByShift: breaksByShift) }
    }

    private var scheduledBreaks: [BreakInterval] {
        scheduledBreakDrafts.map(\.interval).sorted { $0.start < $1.start }
    }

    private var actualBreaks: [BreakInterval] {
        actualBreakDrafts.map(\.interval).sorted { $0.start < $1.start }
    }

    private var scheduledBreakMinutes: Int {
        scheduledBreaks.reduce(0) { $0 + max(0, Int($1.end.timeIntervalSince($1.start) / 60)) }
    }

    private var actualBreakMinutes: Int {
        actualBreaks.reduce(0) { $0 + max(0, Int($1.end.timeIntervalSince($1.start) / 60)) }
    }

    private func issue(for fieldID: String) -> FormIssue? { issues.first { $0.fieldID == fieldID } }

    private func breakEditor(
        drafts: Binding<[BreakDraft]>,
        rangeStart: Date,
        rangeEnd: Date,
        prefix: String,
        onAdd: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(drafts.wrappedValue.enumerated()), id: \.element.id) { index, draft in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(String(format: AppLocalization.string("shift.break.number"), index + 1)).font(.subheadline.bold())
                        Spacer()
                        Button(role: .destructive) {
                            var updated = drafts.wrappedValue
                            updated.removeAll { $0.id == draft.id }
                            drafts.wrappedValue = updated
                        } label: {
                            Image(systemName: "trash")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("common.delete")
                    }
                    DateTimeField(
                        "shift.break.start",
                        selection: Binding(
                            get: { drafts.wrappedValue.first(where: { $0.id == draft.id })?.start ?? draft.start },
                            set: { newValue in
                                var updated = drafts.wrappedValue
                                guard let target = updated.firstIndex(where: { $0.id == draft.id }) else { return }
                                updated[target].start = newValue
                                drafts.wrappedValue = updated
                            }
                        ),
                        in: rangeStart...max(rangeStart, rangeEnd),
                        showsDate: false
                    )
                    DateTimeField(
                        "shift.break.end",
                        selection: Binding(
                            get: { drafts.wrappedValue.first(where: { $0.id == draft.id })?.end ?? draft.end },
                            set: { newValue in
                                var updated = drafts.wrappedValue
                                guard let target = updated.firstIndex(where: { $0.id == draft.id }) else { return }
                                updated[target].end = newValue
                                drafts.wrappedValue = updated
                            }
                        ),
                        in: rangeStart...max(rangeStart, rangeEnd),
                        showsDate: false
                    )
                }
                .accessibilityIdentifier("shift.break.\(prefix).\(index)")
            }
            Button(action: onAdd) {
                Label("shift.break.add", systemImage: "plus.circle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("shift.break.add.\(prefix)")
            LabeledContent("shift.break.total", value: DurationFormatter.string(minutes: totalBreakMinutes(drafts.wrappedValue)))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func appendingBreak(to drafts: [BreakDraft], rangeStart: Date, rangeEnd: Date) -> [BreakDraft] {
        guard rangeEnd.timeIntervalSince(rangeStart) >= 15 * 60 else { return drafts }
        let duration = min(30 * 60, rangeEnd.timeIntervalSince(rangeStart))
        let sorted = drafts.sorted { $0.end < $1.end }
        let proposedStart = sorted.last?.end.addingTimeInterval(15 * 60)
            ?? rangeStart.addingTimeInterval(max(0, (rangeEnd.timeIntervalSince(rangeStart) - duration) / 2))
        let start = min(proposedStart, rangeEnd.addingTimeInterval(-duration))
        var updated = drafts
        updated.append(BreakDraft(start: start, end: start.addingTimeInterval(duration)))
        return updated
    }

    private func totalBreakMinutes(_ drafts: [BreakDraft]) -> Int {
        drafts.reduce(0) { $0 + max(0, Int($1.end.timeIntervalSince($1.start) / 60)) }
    }

    private func breakDrafts(shiftID: UUID, actual: Bool) -> [BreakDraft] {
        allBreaks
            .filter { $0.shiftID == shiftID && $0.isActual == actual }
            .sorted { $0.start < $1.start }
            .map { BreakDraft(id: $0.id, start: $0.start, end: $0.end) }
    }

    private func shiftBreakDrafts(_ drafts: inout [BreakDraft], by interval: TimeInterval) {
        guard interval != 0 else { return }
        for index in drafts.indices {
            drafts[index].start = drafts[index].start.addingTimeInterval(interval)
            drafts[index].end = drafts[index].end.addingTimeInterval(interval)
        }
    }

    private func hydrateDefaults() {
        guard !didHydrate else { return }
        didHydrate = true
        if jobID == nil, let first = jobs.first(where: \.isActive) {
            jobID = first.id
            applyJobDefaults(first)
        }
        if let shift {
            scheduledBreakDrafts = breakDrafts(shiftID: shift.id, actual: false)
            actualBreakDrafts = breakDrafts(shiftID: shift.id, actual: true)
            if confirmationMode, !shift.actualConfirmed, actualBreakDrafts.isEmpty {
                actualBreakDrafts = scheduledBreakDrafts
            }
        } else {
            actualStart = start
            actualEnd = end
            actualBreakDrafts = scheduledBreakDrafts
        }
        Task { @MainActor in await Task.yield(); isHydrating = false }
    }

    private func applyJobDefaults(_ job: Job) {
        let range = ShiftDateLinker.defaultRange(
            for: start,
            startHour: job.defaultStartHour,
            startMinute: job.defaultStartMinute,
            endHour: job.defaultEndHour,
            endMinute: job.defaultEndMinute
        )
        start = range.start
        end = range.end
        scheduledBreakDrafts = defaultBreakDrafts(start: start, end: end, minutes: job.defaultBreakMinutes)
        transportAmount = job.transportKind == .perShift ? job.transportAmount : 0
        if !actualConfirmed {
            actualStart = start
            actualEnd = end
            actualBreakDrafts = scheduledBreakDrafts
        }
        resetSchedulePickers()
    }

    private func resetSchedulePickers() {
        schedulePickerRevision += 1
    }

    private func clearResolvedIssues() {
        issues.removeAll { issue in
            switch issue.id {
            case "job.required": return jobID != nil
            case "schedule.invalid": return (try? CalculationEngine.validate(start: start, end: end, breaks: scheduledBreaks)) != nil
            case "shift.conflict": return liveConflictShift == nil
            case "actual.invalid":
                return !actualConfirmed || (try? CalculationEngine.validate(start: actualStart, end: actualEnd, breaks: actualBreaks)) != nil
            default: return false
            }
        }
        if liveConflictShift == nil { conflictShift = nil }
    }

    private func validateAndSave() {
        var problems: [FormIssue] = []
        conflictShift = nil
        guard let jobID else {
            present([FormIssue("job.required", message: AppLocalization.string("error.job.required"), fieldID: FieldID.job)])
            return
        }
        do { try CalculationEngine.validate(start: start, end: end, breaks: scheduledBreaks) }
        catch { problems.append(FormIssue("schedule.invalid", message: error.localizedDescription, fieldID: FieldID.schedule)) }
        if actualConfirmed {
            do { try CalculationEngine.validate(start: actualStart, end: actualEnd, breaks: actualBreaks) }
            catch { problems.append(FormIssue("actual.invalid", message: error.localizedDescription, fieldID: FieldID.actual)) }
        }
        let proposed = ShiftInterval(id: shift?.id ?? UUID(), jobID: jobID, start: start, end: end, breakMinutes: scheduledBreakMinutes, breaks: scheduledBreaks, isCancelled: status == .cancelled)
        if problems.isEmpty,
           let conflict = ConflictDetector.firstConflict(for: proposed, among: existingIntervals),
           let item = allShifts.first(where: { $0.id == conflict.existingID }) {
            conflictShift = item
            problems.append(FormIssue("shift.conflict", message: conflictDescription(item), fieldID: FieldID.schedule))
        }
        guard problems.isEmpty else { present(problems); return }

        let proposals = limitCheckProposals(jobID: jobID, firstID: proposed.id)
        let proposalIDs = Set(proposals.map(\.id))
        let intervals = existingIntervals.filter { !proposalIDs.contains($0.id) } + proposals
        // Every week a repeat would create is checked, not only the first one.
        let proposedRange = DateInterval(
            start: proposals.map(\.start).min() ?? start,
            end: max(proposals.map(\.end).max() ?? end, start)
        )
        let value = settings.first ?? UserSettings()
        let standardBreaches = value.workLimitEnabled
            ? WorkLimitEngine.exceededIntervals(
                overlapping: proposedRange,
                shifts: intervals,
                limitMinutes: value.weeklyLimitMinutes,
                weekStartDay: value.weekStartDay,
                includeRollingSevenDays: value.rollingSevenDayCheckEnabled
            )
            : []
        let breaches = WorkLimitEngine.applyingVacationOverrides(
            to: standardBreaches,
            overlapping: proposedRange,
            shifts: intervals,
            vacations: vacationLimits
        )
        if let vacationBreach = breaches
            .filter({ $0.kind == .vacationRollingSevenDays })
            .max(by: { $0.exceededMinutes < $1.exceededMinutes }) {
            riskMessage = String(
                format: AppLocalization.string("risk.vacation.save.message"),
                DurationFormatter.string(minutes: vacationBreach.minutes),
                DurationFormatter.string(minutes: vacationBreach.limitMinutes)
            )
            return
        }
        if let standardBreach = breaches.max(by: { $0.exceededMinutes < $1.exceededMinutes }) {
            riskMessage = String(
                format: (settings.first?.region ?? .japan).string("risk.save.message", defaultValue: "This week would be %@, above your setting of %@.", locale: locale),
                DurationFormatter.string(minutes: standardBreach.minutes),
                DurationFormatter.string(minutes: standardBreach.limitMinutes)
            )
            return
        }
        requestPersist()
    }

    /// The shifts this save would create or change, as they count towards work-hour limits: the
    /// confirmed actual times for the edited shift, the plan for repeated copies (which never carry
    /// actual times), and nothing for cancelled or absent shifts. Copies that would be skipped
    /// because of a conflict are left out.
    private func limitCheckProposals(jobID: UUID, firstID: UUID) -> [ShiftInterval] {
        let countsAsWork = status != .cancelled && status != .absent
        let first: ShiftInterval
        if actualConfirmed {
            first = ShiftInterval(id: firstID, jobID: jobID, start: actualStart, end: actualEnd, breakMinutes: actualBreakMinutes, breaks: actualBreaks, isCancelled: !countsAsWork)
        } else {
            first = ShiftInterval(id: firstID, jobID: jobID, start: start, end: end, breakMinutes: scheduledBreakMinutes, breaks: scheduledBreaks, isCancelled: !countsAsWork)
        }
        guard shift?.recurrenceSeriesID == nil, repeatCount > 1 else { return [first] }
        let copyStatus = Self.repeatedCopyStatus(status)
        var proposals = [first]
        for index in 1..<repeatCount {
            guard let itemStart = occurrenceStart(index, from: start),
                  let itemEnd = occurrenceStart(index, from: end) else { continue }
            let offset = itemStart.timeIntervalSince(start)
            let candidate = ShiftInterval(
                id: UUID(), jobID: jobID, start: itemStart, end: itemEnd,
                breakMinutes: scheduledBreakMinutes,
                breaks: scheduledBreaks.map { BreakInterval(start: $0.start.addingTimeInterval(offset), end: $0.end.addingTimeInterval(offset)) },
                isCancelled: copyStatus == .cancelled
            )
            if ConflictDetector.firstConflict(for: candidate, among: existingIntervals) == nil { proposals.append(candidate) }
        }
        return proposals
    }

    /// Future copies of a repeated shift start out planned: they haven't been worked (or missed) yet.
    static func repeatedCopyStatus(_ status: ShiftStatus) -> ShiftStatus {
        status == .completed || status == .absent ? .scheduled : status
    }

    private var vacationLimits: [VacationLimitInterval] {
        let calendar = Calendar.current
        return vacationPeriods.compactMap { period in
            let start = calendar.startOfDay(for: period.startDate)
            let finalDay = calendar.startOfDay(for: period.endDate)
            guard let end = calendar.date(byAdding: .day, value: 1, to: finalDay), end > start else { return nil }
            return VacationLimitInterval(
                id: period.id,
                interval: DateInterval(start: start, end: end),
                allowedMinutesPerSevenDays: period.allowedMinutesPerSevenDays
            )
        }
    }

    private func present(_ newIssues: [FormIssue]) {
        issues = newIssues
        scrollRequest += 1
    }

    private func conflictDescription(_ item: Shift) -> String {
        let name = jobs.first { $0.id == item.jobID }?.displayName ?? AppLocalization.string("job.unknown")
        return String(
            format: AppLocalization.string("error.shift.conflict"),
            name,
            item.scheduledStart.formatted(date: .abbreviated, time: .shortened),
            item.scheduledEnd.formatted(date: .omitted, time: .shortened)
        )
    }

    private func scrollToField(_ fieldID: String, proxy: ScrollViewProxy) {
        withAnimation { proxy.scrollTo(fieldID, anchor: .center) }
    }

    private func requestPersist() {
        if shift?.recurrenceSeriesID != nil { presentConfirmation(.saveSeries) }
        else { persist(scope: .thisOccurrence) }
    }

    private func persist(scope: RecurrenceEditScope) {
        guard let jobID, let job = jobs.first(where: { $0.id == jobID }) else { return }
        if let shift, let seriesID = shift.recurrenceSeriesID {
            persistSeries(source: shift, seriesID: seriesID, scope: scope, jobID: jobID, job: job)
            return
        }
        let seriesID = repeatCount > 1 ? UUID() : nil
        var skipped = 0
        var saved: [Shift] = []
        for index in 0..<repeatCount {
            guard let itemStart = occurrenceStart(index, from: start),
                  let itemEnd = occurrenceStart(index, from: end) else { continue }
            let target: Shift
            if index == 0, let shift { target = shift }
            else {
                let candidate = ShiftInterval(id: UUID(), jobID: jobID, start: itemStart, end: itemEnd, breakMinutes: scheduledBreakMinutes, isCancelled: status == .cancelled)
                if ConflictDetector.firstConflict(for: candidate, among: existingIntervals) != nil { skipped += 1; continue }
                target = Shift(jobID: jobID, scheduledStart: itemStart, scheduledEnd: itemEnd, status: status)
                context.insert(target)
            }
            // Only the shift being edited carries actual times; future weeks haven't been worked
            // yet, so copying them would inflate "actual" earnings and hours.
            let isFirst = index == 0
            target.jobID = jobID
            target.scheduledStart = itemStart
            target.scheduledEnd = itemEnd
            target.status = isFirst ? status : Self.repeatedCopyStatus(status)
            target.actualConfirmed = isFirst && actualConfirmed
            target.actualStart = target.actualConfirmed ? actualStart : nil
            target.actualEnd = target.actualConfirmed ? actualEnd : nil
            target.transportAmount = transportAmount
            target.bonusAmount = bonusAmount
            target.deductionAmount = deductionAmount
            target.notes = notes
            target.recurrenceSeriesID = seriesID
            target.updatedAt = Date()
            replaceBreaks(for: target, occurrenceOffset: itemStart.timeIntervalSince(start))
            snapshot(target, job: job)
            saved.append(target)
        }
        do {
            try context.save()
            // Reminders and calendar events only after the save succeeded, so a failed save
            // doesn't leave reminders pointing at shifts that don't exist.
            saved.forEach { scheduleSystemServices(for: $0, job: job) }
            if skipped > 0 {
                present([FormIssue("repeat.skipped", message: String(format: AppLocalization.string("shift.repeat.skipped"), skipped))])
            } else {
                dismiss()
            }
        } catch {
            present([FormIssue("save.failed", message: String(format: AppLocalization.string("error.save.failed"), error.localizedDescription))])
        }
    }

    private func persistSeries(
        source: Shift,
        seriesID: UUID,
        scope: RecurrenceEditScope,
        jobID: UUID,
        job: Job
    ) {
        let series = allShifts.filter { !$0.isDeleted && $0.recurrenceSeriesID == seriesID }
        let occurrences = series.map { RecurrenceOccurrence(id: $0.id, start: $0.scheduledStart) }
        let targetIDs = Set(RecurrenceSeriesEngine.targetIDs(occurrences: occurrences, anchorID: source.id, scope: scope))
        let targets = series.filter { targetIDs.contains($0.id) }
        let outsideIntervals = existingIntervals.filter { !targetIDs.contains($0.id) }
        let originalSourceStart = source.scheduledStart

        for target in targets {
            let offset = target.scheduledStart.timeIntervalSince(originalSourceStart)
            let candidateStart = start.addingTimeInterval(offset)
            let candidateEnd = end.addingTimeInterval(offset)
            let candidateBreaks = scheduledBreaks.map {
                BreakInterval(start: $0.start.addingTimeInterval(offset), end: $0.end.addingTimeInterval(offset))
            }
            do { try CalculationEngine.validate(start: candidateStart, end: candidateEnd, breaks: candidateBreaks) }
            catch {
                present([FormIssue("schedule.invalid", message: error.localizedDescription, fieldID: FieldID.schedule)])
                return
            }
            let candidate = ShiftInterval(
                id: target.id, jobID: jobID, start: candidateStart, end: candidateEnd,
                breakMinutes: scheduledBreakMinutes, breaks: candidateBreaks,
                isCancelled: status == .cancelled
            )
            if let conflict = ConflictDetector.firstConflict(for: candidate, among: outsideIntervals),
               let item = allShifts.first(where: { $0.id == conflict.existingID }) {
                conflictShift = item
                present([FormIssue("shift.conflict", message: conflictDescription(item), fieldID: FieldID.schedule)])
                return
            }
        }

        let splitSeriesID = scope == .thisAndFuture ? UUID() : seriesID
        for target in targets {
            let offset = target.scheduledStart.timeIntervalSince(originalSourceStart)
            target.jobID = jobID
            target.scheduledStart = start.addingTimeInterval(offset)
            target.scheduledEnd = end.addingTimeInterval(offset)
            target.status = status
            target.transportAmount = transportAmount
            target.bonusAmount = bonusAmount
            target.deductionAmount = deductionAmount
            target.notes = notes
            if scope == .thisOccurrence { target.recurrenceSeriesID = nil }
            else if scope == .thisAndFuture { target.recurrenceSeriesID = splitSeriesID }
            target.updatedAt = Date()
            replaceScheduledBreaks(for: target, occurrenceOffset: offset)
            if target.id == source.id {
                target.actualConfirmed = actualConfirmed
                target.actualStart = actualConfirmed ? actualStart : nil
                target.actualEnd = actualConfirmed ? actualEnd : nil
                replaceActualBreaks(for: target, occurrenceOffset: 0)
            }
            if target.id == source.id || !target.actualConfirmed { snapshot(target, job: job) }
        }
        do {
            try context.save()
            targets.forEach { scheduleSystemServices(for: $0, job: job) }
            dismiss()
        }
        catch { present([FormIssue("save.failed", message: String(format: AppLocalization.string("error.save.failed"), error.localizedDescription))]) }
    }

    private func scheduleSystemServices(for target: Shift, job: Job) {
        let isCancelled = target.status == .cancelled
        NotificationRescheduler.scheduleShift(target, job: job, locale: locale)
        if job.calendarSyncEnabled {
            Task { @MainActor in
                if isCancelled, let eventID = target.calendarEventID {
                    try? CalendarService.shared.delete(eventIdentifier: eventID)
                    target.calendarEventID = nil
                } else {
                    target.calendarEventID = try? await CalendarService.shared.upsert(shift: target, job: job)
                }
                context.saveReportingFailure(locale: locale)
            }
        }
    }

    private func snapshot(_ shift: Shift, job: Job) {
        let useActual = shift.actualConfirmed && shift.actualStart != nil && shift.actualEnd != nil
        let calcStart = useActual ? shift.actualStart! : shift.scheduledStart
        let calcEnd = useActual ? shift.actualEnd! : shift.scheduledEnd
        let offset = shift.scheduledStart.timeIntervalSince(start)
        let calcBreaks = (useActual ? actualBreaks : scheduledBreaks).map {
            BreakInterval(start: $0.start.addingTimeInterval(offset), end: $0.end.addingTimeInterval(offset))
        }
        let rate = ModelAdapters.wageRate(for: shift.jobID, on: calcStart, rates: rates)
        let overtime = WageBatch.overtimeContext(batchData, job: job, start: calcStart, excluding: shift.id)
        if let result = try? CalculationEngine.calculate(start: calcStart, end: calcEnd, breaks: calcBreaks, hourlyRate: rate, premiums: ModelAdapters.premiumSpecs(for: shift.jobID, on: calcStart, rules: premiumRules), transport: shift.transportAmount, bonus: shift.bonusAmount, deduction: shift.deductionAmount, roundingInterval: job.roundingIntervalMinutes, roundingDirection: job.roundingDirection, wageRoundingUnit: job.wageRoundingUnit, currencyFractionDigits: CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale), overtime: overtime, region: settings.first?.region ?? .japan) {
            shift.snapshotHourlyRate = rate
            shift.snapshotBaseWage = result.baseWage
            shift.snapshotPremiumWage = result.premiumWage
            shift.snapshotTotal = result.total
        }
    }

    private func replaceBreaks(for shift: Shift, occurrenceOffset: TimeInterval) {
        replaceScheduledBreaks(for: shift, occurrenceOffset: occurrenceOffset)
        replaceActualBreaks(for: shift, occurrenceOffset: occurrenceOffset)
    }

    private func replaceScheduledBreaks(for shift: Shift, occurrenceOffset: TimeInterval) {
        allBreaks.filter { $0.shiftID == shift.id && !$0.isActual }.forEach(context.delete)
        scheduledBreaks.forEach {
            context.insert(ShiftBreak(shiftID: shift.id, isActual: false, start: $0.start.addingTimeInterval(occurrenceOffset), end: $0.end.addingTimeInterval(occurrenceOffset)))
        }
    }

    private func replaceActualBreaks(for shift: Shift, occurrenceOffset: TimeInterval) {
        allBreaks.filter { $0.shiftID == shift.id && $0.isActual }.forEach(context.delete)
        if shift.actualStart != nil, shift.actualEnd != nil {
            actualBreaks.forEach {
                context.insert(ShiftBreak(shiftID: shift.id, isActual: true, start: $0.start.addingTimeInterval(occurrenceOffset), end: $0.end.addingTimeInterval(occurrenceOffset)))
            }
        }
    }

    private func defaultBreakDrafts(start: Date, end: Date, minutes: Int) -> [BreakDraft] {
        guard minutes > 0, end > start else { return [] }
        let duration = end.timeIntervalSince(start)
        let breakDuration = min(Double(minutes * 60), max(0, duration - 60))
        guard breakDuration > 0 else { return [] }
        let breakStart = start.addingTimeInterval((duration - breakDuration) / 2)
        return [BreakDraft(start: breakStart, end: breakStart.addingTimeInterval(breakDuration))]
    }

    private func breakDuration(shiftID: UUID, actual: Bool) -> Int {
        allBreaks.filter { $0.shiftID == shiftID && $0.isActual == actual }.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) }
    }

    private func requestDelete() {
        if shift?.recurrenceSeriesID != nil { presentConfirmation(.deleteSeries) }
        else { showingDeleteAlert = true }
    }

    private func deleteShift(scope: RecurrenceEditScope) {
        guard let shift else { return }
        let targets: [Shift]
        if let seriesID = shift.recurrenceSeriesID {
            let series = allShifts.filter { !$0.isDeleted && $0.recurrenceSeriesID == seriesID }
            let occurrences = series.map { RecurrenceOccurrence(id: $0.id, start: $0.scheduledStart) }
            let ids = Set(RecurrenceSeriesEngine.targetIDs(occurrences: occurrences, anchorID: shift.id, scope: scope))
            targets = series.filter { ids.contains($0.id) }
        } else {
            targets = [shift]
        }
        let removed = targets.map { (id: $0.id, eventID: $0.calendarEventID) }
        for target in targets {
            let targetID = target.id
            allBreaks.filter { $0.shiftID == targetID }.forEach(context.delete)
            context.delete(target)
        }
        do {
            try context.save()
            // Reminders and calendar events go only once the shifts are really gone.
            for item in removed {
                let targetID = item.id
                Task { await NotificationService.shared.cancelShiftReminder(shiftID: targetID) }
                if let eventID = item.eventID { try? CalendarService.shared.delete(eventIdentifier: eventID) }
            }
            dismiss()
        }
        catch { present([FormIssue("delete.failed", message: String(format: AppLocalization.string("error.save.failed"), error.localizedDescription))]) }
    }
}
