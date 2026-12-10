import SwiftUI
import SwiftData

struct JobsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \Job.createdAt) private var jobs: [Job]
    @Query private var rates: [WageRate]
    @Query private var settings: [UserSettings]
    @State private var editingJob: Job?
    @State private var showingNew = false

    var body: some View {
        NavigationStack {
            Group {
                if jobs.isEmpty {
                    ContentUnavailableView("job.empty", systemImage: "briefcase", description: Text("job.empty.description"))
                } else {
                    GlassList(showsBackdrop: false) {
                        ForEach(jobs) { job in
                            Button { editingJob = job } label: {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(Color(hex: job.colorHex))
                                        .frame(width: 44, height: 44)
                                        .overlay(Image(systemName: "briefcase.fill").foregroundStyle(.white))
                                    VStack(alignment: .leading) {
                                        HStack {
                                            Text(job.displayName).font(.headline)
                                            if !job.isActive { Text("job.inactive").font(.caption).foregroundStyle(.secondary) }
                                        }
                                        Text(job.employerName.isEmpty ? job.locationName : job.employerName).font(.subheadline).foregroundStyle(.secondary)
                                        // At accessibility sizes the wage moves under the name so the amount isn't split across lines.
                                        if dynamicTypeSize.isAccessibilitySize {
                                            Text(money(currentRate(job.id))).font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                                        }
                                    }
                                    Spacer()
                                    if !dynamicTypeSize.isAccessibilitySize {
                                        Text(money(currentRate(job.id))).font(.subheadline.monospacedDigit()).lineLimit(1)
                                    }
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .appBackdrop()
            .navigationTitle("tab.jobs")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingNew = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("job.add")
                        .accessibilityIdentifier("job.add")
                }
            }
            .sheet(isPresented: $showingNew) { JobEditorView() }
            .sheet(item: $editingJob) { JobEditorView(job: $0) }
        }
    }

    private func currentRate(_ jobID: UUID) -> Decimal {
        ModelAdapters.wageRate(for: jobID, on: Date(), rates: rates)
    }

    private func money(_ amount: Decimal) -> String {
        CurrencyFormatter.string(
            amount,
            code: settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode,
            locale: locale
        )
    }
}

struct JobEditorView: View {
    private enum FieldID {
        static let name = "job.field.name"
        static let wage = "job.field.wage"
        static let errorSummary = "job.form.errorSummary"
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Query private var rates: [WageRate]
    @Query private var rules: [PremiumRule]
    @Query private var documents: [EmploymentDocument]
    @Query private var settings: [UserSettings]
    @Environment(\.appRegion) private var region
    let job: Job?

    @State private var name = ""
    @State private var employer = ""
    @State private var location = ""
    @State private var address = ""
    @State private var prefectureCode = ""
    @State private var minimumWageTier = 1
    @State private var colorHex = AppTheme.palette[0]
    @State private var hourlyText = "1,200"
    @State private var startHour = 9
    @State private var startMinute = 0
    @State private var endHour = 17
    @State private var endMinute = 0
    @State private var breakMinutes = 60
    @State private var transportKind = TransportKind.none
    @State private var transport: Decimal = 0
    @State private var transportCap: Decimal = 0
    @State private var roundingInterval = 1
    @State private var roundingDirection = RoundingDirection.nearest
    @State private var payClosingDay = 31
    @State private var payDay = 25
    @State private var payPeriodKind = PayPeriodKind.monthly
    @State private var payWeekStartDay = 2
    @State private var payWeekday = 6
    @State private var payPeriodAnchor = Date()
    @State private var payReminderEnabled = false
    @State private var payReminderDaysBefore = 1
    @State private var reminderMinutes = 60
    @State private var shiftEndReminderEnabled = true
    @State private var calendarSync = false
    @State private var deepNightPremium = true
    @State private var statutoryOvertime = true
    @State private var restWeekday = 0
    @State private var holidayPremium = false
    @State private var holidayPercent = 25
    @State private var notes = ""
    @State private var isActive = true
    @State private var issues: [FormIssue] = []
    @State private var pendingLargeWage: Decimal?
    @State private var scrollRequest = 0
    @State private var didLoadStoredValues = false
    @FocusState private var wageFieldFocused: Bool
    @AccessibilityFocusState private var errorSummaryFocused: Bool

    private var currencyCode: String {
        CurrencyCatalog.validated(settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode)
    }

    private func money(_ amount: Decimal) -> String {
        CurrencyFormatter.string(amount, code: currencyCode, locale: locale)
    }

    init(job: Job? = nil) {
        self.job = job
        guard let job else { return }
        _name = State(initialValue: job.displayName)
        _employer = State(initialValue: job.employerName)
        _location = State(initialValue: job.locationName)
        _address = State(initialValue: job.address)
        _prefectureCode = State(initialValue: job.prefectureCode)
        _minimumWageTier = State(initialValue: max(1, job.minimumWageTier))
        _colorHex = State(initialValue: job.colorHex)
        _startHour = State(initialValue: job.defaultStartHour)
        _startMinute = State(initialValue: job.defaultStartMinute)
        _endHour = State(initialValue: job.defaultEndHour)
        _endMinute = State(initialValue: job.defaultEndMinute)
        _breakMinutes = State(initialValue: job.defaultBreakMinutes)
        _transportKind = State(initialValue: job.transportKind)
        _transport = State(initialValue: job.transportAmount)
        _transportCap = State(initialValue: job.transportMonthlyCap)
        _roundingInterval = State(initialValue: min(max(job.roundingIntervalMinutes, 1), 60))
        _roundingDirection = State(initialValue: job.roundingDirection)
        _payClosingDay = State(initialValue: job.payClosingDay)
        _payDay = State(initialValue: job.payDay)
        _payPeriodKind = State(initialValue: job.payPeriodKind)
        _payWeekStartDay = State(initialValue: job.payWeekStartDay)
        _payWeekday = State(initialValue: job.payWeekday)
        _payPeriodAnchor = State(initialValue: job.payPeriodAnchor.timeIntervalSince1970 == 0 ? Date() : job.payPeriodAnchor)
        _payReminderEnabled = State(initialValue: job.payReminderEnabled)
        _payReminderDaysBefore = State(initialValue: job.payReminderDaysBefore)
        _reminderMinutes = State(initialValue: job.shiftReminderMinutes)
        _shiftEndReminderEnabled = State(initialValue: job.shiftEndReminderEnabled)
        _calendarSync = State(initialValue: job.calendarSyncEnabled)
        _notes = State(initialValue: job.notes)
        _isActive = State(initialValue: job.isActive)
        _statutoryOvertime = State(initialValue: job.statutoryOvertimeEnabled)
        _restWeekday = State(initialValue: (1...StatutoryRestDay.nationalCalendar).contains(job.statutoryRestWeekday) ? job.statutoryRestWeekday : 0)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                GlassForm {
                    if !issues.isEmpty {
                        Section {
                            FormErrorSummary(issues: issues)
                                .accessibilityFocused($errorSummaryFocused)
                        }
                        .id(FieldID.errorSummary)
                    }
                    Section("job.section.basic") {
                        TextField("job.name", text: $name).glassField()
                            .accessibilityIdentifier(FieldID.name)
                        if let issue = issue(for: FieldID.name) { InlineFieldError(message: issue.message) }
                        TextField("job.employer", text: $employer).glassField()
                        TextField("job.location", text: $location).glassField()
                        TextField("job.address", text: $address).glassField()
                        // Korea has one national minimum wage: nothing to choose.
                        if subdivisionChoices.count > 1 {
                            Picker(region.text("job.prefecture"), selection: $prefectureCode) {
                                Text("common.choose").tag("")
                                ForEach(subdivisionChoices) { prefecture in
                                    Text(prefecture.localizedName(locale: locale)).tag(prefecture.code)
                                }
                            }
                            .glassButton()
                            .accessibilityIdentifier("job.prefecture")
                            .onChange(of: prefectureCode) { _, _ in minimumWageTier = 1 }
                        }
                        let bands = MinimumWageCatalog().tiers(prefectureCode: prefectureCode)
                        if bands.count > 1 {
                            Picker("minimumWage.tier", selection: $minimumWageTier) {
                                ForEach(bands, id: \.tier) { band in
                                    Text(String(
                                        format: AppLocalization.string("minimumWage.tier.option", defaultValue: "Band %1$d · %2$@/h", locale: locale),
                                        locale: locale, band.tier, money(band.hourlyAmount)
                                    )).tag(band.tier)
                                }
                            }
                            .glassButton()
                            .accessibilityIdentifier("job.minimumWageTier")
                            Text("minimumWage.tier.note").font(.caption).foregroundStyle(.secondary)
                        }
                        HStack {
                            ForEach(AppTheme.palette, id: \.self) { hex in
                                Button { colorHex = hex } label: {
                                    Circle().fill(Color(hex: hex)).frame(width: 30, height: 30).overlay {
                                        if hex == colorHex { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) }
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                        Toggle("job.active", isOn: $isActive)
                    }
                    .id(FieldID.name)

                    Section("job.section.wage") {
                        HStack(spacing: 4) {
                            TextField("job.hourly.placeholder", text: $hourlyText)
                                .keyboardType(.decimalPad)
                                .focused($wageFieldFocused)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("job.hourly")
                                .accessibilityIdentifier(FieldID.wage)
                            Text(String(format: AppLocalization.string("job.hourly.unit.format"), currencyCode))
                                .foregroundStyle(.secondary)
                        }
                        .glassField()
                        if let issue = issue(for: FieldID.wage) { InlineFieldError(message: issue.message) }
                        minimumWageNotice
                        Toggle(region.text("job.deepNight"), isOn: $deepNightPremium)
                        Toggle(isOn: $statutoryOvertime) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("job.statutoryOvertime")
                                Text(region.text("job.statutoryOvertime.detail")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("job.statutoryOvertime")
                        if statutoryOvertime {
                            Picker(region.text("job.restDay"), selection: $restWeekday) {
                                Text("job.restDay.none").tag(0)
                                if region == .chinaMainland || restWeekday == StatutoryRestDay.nationalCalendar {
                                    Text("job.restDay.national").tag(StatutoryRestDay.nationalCalendar)
                                }
                                ForEach(1...7, id: \.self) { Text(weekdayName($0)).tag($0) }
                            }
                            .glassButton()
                            .accessibilityIdentifier("job.restDay")
                        }
                        Toggle(isOn: $holidayPremium) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("job.holidayPremium")
                                Text(region.text("job.holidayPremium.detail")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("job.holidayPremium")
                        if holidayPremium {
                            IntegerField("job.holidayPremium.percent", value: $holidayPercent, in: 1...200, unit: "%")
                                .accessibilityIdentifier("job.holidayPremium.percent")
                        }
                        // Any interval from 1 minute to 1 hour; 1 minute means no rounding.
                        DurationField("job.rounding.interval", minutes: $roundingInterval, in: 1...60)
                            .accessibilityIdentifier("job.rounding.interval")
                        Picker("job.rounding.direction", selection: $roundingDirection) {
                            Text("round.down").tag(RoundingDirection.down)
                            Text("round.nearest").tag(RoundingDirection.nearest)
                            Text("round.up").tag(RoundingDirection.up)
                        }
                        .glassButton()
                        if roundingDirection == .down && roundingInterval > 1 {
                            // Wages are owed for every minute worked; rounding each day's hours down
                            // is generally not allowed, so say so where it is chosen.
                            Label(region.text("job.rounding.down.warning"), systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(Color.statusCaution)
                                .accessibilityIdentifier("job.rounding.down.warning")
                        }
                    }
                    .id(FieldID.wage)

                    Section("job.section.defaults") {
                        TimeOfDayField("shift.start", hour: $startHour, minute: $startMinute)
                            .accessibilityIdentifier("job.default.start")
                        TimeOfDayField("shift.end", hour: $endHour, minute: $endMinute)
                            .accessibilityIdentifier("job.default.end")
                        DurationField("shift.break", minutes: $breakMinutes, in: 0...720)
                            .accessibilityIdentifier("job.default.break")
                    }
                    Section("job.section.transport") {
                        Picker("shift.transport", selection: $transportKind) {
                            Text("transport.none").tag(TransportKind.none)
                            Text("transport.perShift").tag(TransportKind.perShift)
                            Text("transport.manual").tag(TransportKind.manual)
                            Text("transport.commuterPass").tag(TransportKind.commuterPass)
                        }
                        .glassButton()
                        if transportKind == .perShift {
                            MoneyField("shift.transport", amount: $transport, currencyCode: currencyCode, maximum: 1_000_000, accessibilityID: "job.transport")
                        }
                        if transportKind == .commuterPass {
                            MoneyField("transport.pass.monthly", amount: $transport, currencyCode: currencyCode, maximum: 1_000_000, accessibilityID: "job.transport.pass")
                            Text("transport.pass.detail").font(.caption).foregroundStyle(.secondary)
                        }
                        if transportKind == .perShift || transportKind == .manual {
                            MoneyField("transport.cap", amount: $transportCap, currencyCode: currencyCode, maximum: 1_000_000, accessibilityID: "job.transport.cap")
                            Text("transport.cap.detail").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Section("job.section.pay") {
                        Picker("pay.period.kind", selection: $payPeriodKind) {
                            Text("pay.period.monthly").tag(PayPeriodKind.monthly)
                            Text("pay.period.weekly").tag(PayPeriodKind.weekly)
                            Text("pay.period.biweekly").tag(PayPeriodKind.biweekly)
                        }
                        .glassButton()
                        if payPeriodKind == .monthly {
                            IntegerField("job.closingDay", value: $payClosingDay, in: 1...31)
                                .accessibilityIdentifier("job.closingDay")
                            IntegerField("job.payDay", value: $payDay, in: 1...31)
                                .accessibilityIdentifier("job.payDay")
                        } else {
                            Picker("pay.period.weekStart", selection: $payWeekStartDay) {
                                ForEach(1...7, id: \.self) { Text(weekdayName($0)).tag($0) }
                            }
                            .glassButton()
                            if payPeriodKind == .biweekly {
                                DateField("pay.period.anchor", selection: $payPeriodAnchor)
                            }
                            Picker("job.payWeekday", selection: $payWeekday) {
                                ForEach(1...7, id: \.self) { Text(weekdayName($0)).tag($0) }
                            }
                            .glassButton()
                        }
                        Toggle("job.payReminder", isOn: $payReminderEnabled)
                        if payReminderEnabled {
                            IntegerField(
                                "job.payReminder.advance",
                                value: $payReminderDaysBefore,
                                in: 0...14,
                                unit: AppLocalization.string("common.days.unit", defaultValue: "days", locale: locale)
                            )
                            .accessibilityIdentifier("job.payReminder.advance")
                        }
                    }
                    Section("job.section.system") {
                        DurationField("job.reminder", minutes: $reminderMinutes, in: 0...1_440)
                            .accessibilityIdentifier("job.reminder")
                        Toggle("job.shiftEndReminder", isOn: $shiftEndReminderEnabled)
                        Toggle("job.calendarSync", isOn: $calendarSync)
                        if let job {
                            NavigationLink {
                                DocumentLibraryView(initialJobID: job.id)
                            } label: {
                                LabeledContent("document.library", value: "\(documents.filter { $0.jobID == job.id }.count)")
                            }
                        }
                    }
                    Section("shift.notes") { TextField("shift.notes.placeholder", text: $notes, axis: .vertical).glassField() }
                }
                .onChange(of: scrollRequest) { _, _ in
                    withAnimation { proxy.scrollTo(FieldID.errorSummary, anchor: .top) }
                    errorSummaryFocused = true
                }
            }
            .navigationTitle(job == nil ? "job.add" : "job.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { SheetConfirmButton { validateAndSave() } }
            }
            .numericKeyboardDoneButton { wageFieldFocused = false; formatWageIfValid() }
            .onAppear {
                // Load once: onAppear fires again after returning from the document library,
                // and reloading here would discard unsaved edits.
                guard !didLoadStoredValues else { return }
                didLoadStoredValues = true
                if job == nil {
                    // Defaults for a new job follow the region: statutory premiums and the late-night
                    // premium are Japanese rules; Chinese part-time work is mostly flat hourly pay.
                    statutoryOvertime = region.statutoryOvertimeOnForNewJobs
                    deepNightPremium = region.deepNightPremiumOnForNewJobs
                    restWeekday = region.defaultRestWeekdayForNewJobs
                    prefectureCode = MinimumWageCatalog.effectiveCode(prefectureCode, region: region)
                    hourlyText = WageInputParser.format(region.sampleHourlyWage, currencyCode: currencyCode, locale: locale)
                }
                if let job {
                    let current = ModelAdapters.wageRate(for: job.id, on: Date(), rates: rates)
                    hourlyText = WageInputParser.format(current, currencyCode: currencyCode, locale: locale)
                    deepNightPremium = rules.contains { $0.jobID == job.id && PremiumRuleNames.nightPremiums.contains($0.name) && $0.enabled && $0.effectiveTo == nil }
                    if let holiday = rules.first(where: { $0.jobID == job.id && $0.kind == .holiday && $0.enabled && $0.effectiveTo == nil }) {
                        holidayPremium = true
                        holidayPercent = NSDecimalNumber(decimal: holiday.percentage * 100).intValue
                    }
                }
            }
            .onChange(of: name) { _, _ in clearResolvedIssues() }
            .onChange(of: hourlyText) { _, _ in clearResolvedIssues() }
            .onChange(of: wageFieldFocused) { _, focused in if !focused { formatWageIfValid() } }
            .alert("job.hourly.large.title", isPresented: Binding(get: { pendingLargeWage != nil }, set: { if !$0 { pendingLargeWage = nil } })) {
                Button("common.cancel", role: .cancel) { pendingLargeWage = nil }
                Button("job.hourly.large.confirm") {
                    if let amount = pendingLargeWage { pendingLargeWage = nil; persist(hourlyAmount: amount) }
                }
            } message: { Text("job.hourly.large.message") }
        }
    }

    private func issue(for fieldID: String) -> FormIssue? { issues.first { $0.fieldID == fieldID } }

    private func weekdayName(_ weekday: Int) -> String {
        var calendar = Calendar.current
        calendar.locale = locale
        let symbols = calendar.weekdaySymbols
        return symbols[min(7, max(1, weekday)) - 1]
    }

    private func clearResolvedIssues() {
        issues.removeAll { issue in
            switch issue.id {
            case "job.name.required": return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case "job.wage.invalid": return (try? WageInputParser.parse(hourlyText, currencyCode: currencyCode)) != nil
            default: return false
            }
        }
    }

    private func validateAndSave() {
        wageFieldFocused = false
        var problems: [FormIssue] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append(FormIssue("job.name.required", message: AppLocalization.string("error.job.name.required"), fieldID: FieldID.name))
        }
        let amount: Decimal
        do { amount = try WageInputParser.parse(hourlyText, currencyCode: currencyCode) }
        catch {
            problems.append(FormIssue("job.wage.invalid", message: wageErrorMessage(error), fieldID: FieldID.wage))
            amount = 0
        }
        guard problems.isEmpty else { present(problems); return }
        if amount > 100_000 {
            pendingLargeWage = amount
            return
        }
        persist(hourlyAmount: amount)
    }

    private func wageErrorMessage(_ error: Error) -> String {
        switch error as? WageInputError {
        case .empty: AppLocalization.string("error.job.wage.required")
        case .nonPositive: AppLocalization.string("error.job.wage.positive")
        default: AppLocalization.string("error.job.wage.invalid")
        }
    }

    private func present(_ newIssues: [FormIssue]) {
        issues = newIssues
        scrollRequest += 1
    }

    private func formatWageIfValid() {
        guard let amount = try? WageInputParser.parse(hourlyText, currencyCode: currencyCode) else { return }
        hourlyText = WageInputParser.format(amount, currencyCode: currencyCode, locale: locale)
    }

    /// The region's places, plus the job's saved one if it belongs to another region (so switching
    /// region never silently clears it).
    private var subdivisionChoices: [PrefectureInfo] {
        var choices = MinimumWageCatalog.subdivisions(for: region)
        if let saved = MinimumWageCatalog.subdivision(code: prefectureCode), !choices.contains(saved) {
            choices.insert(saved, at: 0)
        }
        return choices
    }

    /// The currency the minimum wage table is in: the saved place's region, else the app's.
    private var minimumWageCurrency: String {
        (MinimumWageCatalog.subdivision(code: MinimumWageCatalog.effectiveCode(prefectureCode, region: region))?.region ?? region).defaultCurrencyCode
    }

    @ViewBuilder private var minimumWageNotice: some View {
        if currencyCode != minimumWageCurrency {
            Label(String(
                format: AppLocalization.string("minimumWage.currencyUnavailable.format", defaultValue: "The minimum wage reference is shown only when the currency is %@.", locale: locale),
                minimumWageCurrency
            ), systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if let amount = try? WageInputParser.parse(hourlyText, currencyCode: currencyCode) {
            switch MinimumWageCatalog().assess(prefectureCode: MinimumWageCatalog.effectiveCode(prefectureCode, region: region), tier: minimumWageTier, hourlyAmount: amount, on: Date()) {
            case .missingPrefecture:
                Label(region.text("minimumWage.selectPrefecture"), systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
            case .unavailable:
                Label("minimumWage.unavailable", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Color.statusCaution)
            case .stale(let record):
                VStack(alignment: .leading, spacing: 4) {
                    Label("minimumWage.stale", systemImage: "internaldrive")
                    minimumWageSourceDate(record)
                }.font(.caption).foregroundStyle(Color.statusCaution)
            case .below(let record):
                VStack(alignment: .leading, spacing: 4) {
                    Label(String(format: AppLocalization.string("minimumWage.below"), money(record.hourlyAmount)), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.statusDanger)
                    minimumWageSourceDate(record)
                }.font(.caption)
            case .compliant(let record):
                VStack(alignment: .leading, spacing: 4) {
                    Label(String(format: AppLocalization.string("minimumWage.reference"), money(record.hourlyAmount)), systemImage: "checkmark.circle")
                    minimumWageSourceDate(record)
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func minimumWageSourceDate(_ record: MinimumWageRecordValue) -> some View {
        let template = AppLocalization.string("minimumWage.offlineSource", defaultValue: "Bundled with the app · Last checked: %@", locale: locale)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        return Text(String(format: template, formatter.string(from: record.sourceCheckedAt)))
    }

    private func persist(hourlyAmount: Decimal) {
        let target = job ?? Job(displayName: name, hourlyAmount: hourlyAmount, colorHex: colorHex)
        if job == nil { context.insert(target) }
        target.displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.employerName = employer
        target.locationName = location
        target.address = address
        target.prefectureCode = prefectureCode
        target.minimumWageTier = minimumWageTier
        target.colorHex = colorHex
        target.defaultStartHour = startHour
        target.defaultStartMinute = startMinute
        target.defaultEndHour = endHour
        target.defaultEndMinute = endMinute
        target.defaultBreakMinutes = breakMinutes
        target.transportKindRaw = transportKind.rawValue
        target.transportAmount = transport
        target.transportMonthlyCap = (transportKind == .perShift || transportKind == .manual) ? transportCap : 0
        target.roundingIntervalMinutes = roundingInterval
        target.roundingDirectionRaw = roundingDirection.rawValue
        target.payClosingDay = payClosingDay
        target.payDay = payDay
        target.payPeriodKindRaw = payPeriodKind.rawValue
        target.payWeekStartDay = payWeekStartDay
        target.payWeekday = payWeekday
        target.payPeriodAnchor = payPeriodAnchor
        target.payReminderEnabled = payReminderEnabled
        target.payReminderDaysBefore = payReminderDaysBefore
        target.shiftReminderMinutes = reminderMinutes
        target.shiftEndReminderEnabled = shiftEndReminderEnabled
        target.calendarSyncEnabled = calendarSync
        target.notes = notes
        target.isActive = isActive
        target.statutoryOvertimeEnabled = statutoryOvertime
        target.statutoryRestWeekday = statutoryOvertime ? restWeekday : 0
        target.updatedAt = Date()

        let current = rates.filter { $0.jobID == target.id && $0.effectiveTo == nil }.sorted { $0.effectiveFrom > $1.effectiveFrom }.first
        if let current, current.hourlyAmount != hourlyAmount {
            let effectiveFrom = Date()
            current.effectiveTo = effectiveFrom
            context.insert(WageRate(jobID: target.id, hourlyAmount: hourlyAmount, effectiveFrom: effectiveFrom))
        } else if current == nil {
            context.insert(WageRate(jobID: target.id, hourlyAmount: hourlyAmount))
        }

        // The night premium is the region's (Japan 22:00–5:00 at 25%, Korea 22:00–6:00 at 50%). A rule
        // left from another region is closed rather than kept, so the two never add up.
        let night = region.nightPremium
        let openNightRules = rules.filter { $0.jobID == target.id && PremiumRuleNames.nightPremiums.contains($0.name) && $0.effectiveTo == nil }
        let now = Date()
        for rule in openNightRules where !deepNightPremium || rule.name != night.name { rule.effectiveTo = now }
        if deepNightPremium {
            if let current = openNightRules.first(where: { $0.name == night.name }) { current.enabled = true }
            else {
                let rule = PremiumRule(jobID: target.id, name: night.name, percentage: night.rate)
                rule.startMinutesFromMidnight = night.startMinutes
                rule.endMinutesFromMidnight = night.endMinutes
                rule.stackable = true
                rule.priority = 100
                context.insert(rule)
            }
        }

        // Holiday premium: one open-ended rule per job. A changed percentage closes the old rule and
        // starts a new one, so shifts already worked keep the rate that applied to them.
        let holiday = rules.first { $0.jobID == target.id && $0.kind == .holiday && $0.effectiveTo == nil }
        let holidayRate = Decimal(holidayPercent) / 100
        if holidayPremium {
            if let holiday, holiday.percentage == holidayRate { holiday.enabled = true }
            else {
                let now = Date()
                holiday?.effectiveTo = now
                let rule = PremiumRule(jobID: target.id, name: PremiumRuleNames.holiday, percentage: holidayRate)
                rule.kindRaw = PremiumKind.holiday.rawValue
                rule.startMinutesFromMidnight = 0
                rule.endMinutesFromMidnight = 1_440
                rule.stackable = true
                rule.priority = 90
                rule.effectiveFrom = holiday == nil ? Date.distantPast : now
                context.insert(rule)
            }
        } else {
            holiday?.effectiveTo = Date()
        }
        do {
            try context.save()
            schedulePayReminder(for: target)
            dismiss()
        }
        catch { present([FormIssue("save.failed", message: String(format: AppLocalization.string("error.save.failed"), error.localizedDescription))]) }
    }

    private func schedulePayReminder(for job: Job) {
        NotificationRescheduler.schedulePayReminder(for: job, locale: locale)
    }
}
