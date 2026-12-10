import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers
import PhotosUI

enum EarningsRange: String, CaseIterable, Identifiable {
    case day, week, month, payPeriod, year, custom
    var id: String { rawValue }
    static let primary: [EarningsRange] = [.day, .week, .month]
    static let more: [EarningsRange] = [.payPeriod, .year, .custom]
    var localizedTitle: String {
        localizedTitle(locale: .current)
    }

    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .day: AppLocalization.string("range.day", defaultValue: "Day", locale: locale)
        case .week: AppLocalization.string("range.week", defaultValue: "Week", locale: locale)
        case .month: AppLocalization.string("range.month", defaultValue: "Month", locale: locale)
        case .payPeriod: AppLocalization.string("range.payPeriod", defaultValue: "Pay period", locale: locale)
        case .year: AppLocalization.string("range.year", defaultValue: "Year", locale: locale)
        case .custom: AppLocalization.string("range.custom", defaultValue: "Custom", locale: locale)
        }
    }
}

enum TimeSource: String, CaseIterable, Identifiable {
    case scheduled, actual
    var id: String { rawValue }
    var localizedTitle: String {
        localizedTitle(locale: .current)
    }

    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .scheduled: AppLocalization.string("source.scheduled", defaultValue: "Scheduled", locale: locale)
        case .actual: AppLocalization.string("source.actual", defaultValue: "Actual", locale: locale)
        }
    }
}

struct EarningsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var jobs: [Job]
    @Query(sort: \Shift.scheduledStart) private var shifts: [Shift]
    @Query private var breaks: [ShiftBreak]
    @Query private var rates: [WageRate]
    @Query private var premiumRules: [PremiumRule]
    @Query(sort: \Payment.periodStart, order: .reverse) private var payments: [Payment]
    @Query private var settings: [UserSettings]
    @State private var anchor = Date()
    @State private var range = EarningsRange.month
    @State private var customStart = Date().startOfMonth
    @State private var customEnd = Date()
    @State private var source = TimeSource.scheduled
    @State private var selectedJobID: UUID?
    @State private var showingPayment = false
    @State private var sensitiveContentUnlocked = false
    @State private var exportingMonthlyReport = false
    @State private var monthlyReportDocument: MonthlyReportDocument?
    @State private var monthlyReportFilename = "ShiftLog-Monthly.pdf"
    @State private var reportMessage: String?
    @State private var isWide = false
    @Namespace private var rangeSelection

    private var currencyCode: String {
        CurrencyCatalog.validated(settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode)
    }

    private func money(_ amount: Decimal) -> String {
        CurrencyFormatter.string(amount, code: currencyCode, locale: locale)
    }

    private var interval: DateInterval {
        let calendar = Calendar.current.withFirstWeekday(settings.first?.weekStartDay ?? 2)
        switch range {
        case .day:
            let start = calendar.startOfDay(for: anchor)
            return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start)!)
        case .week: return calendar.dateInterval(of: .weekOfYear, for: anchor)!
        case .month: return DateInterval(start: anchor.startOfMonth, end: anchor.endOfMonth)
        case .payPeriod:
            guard let job = jobs.first(where: { $0.id == selectedJobID }) else {
                return DateInterval(start: anchor.startOfMonth, end: anchor.endOfMonth)
            }
            let period = PayPeriodEngine.period(
                containing: anchor, kind: job.payPeriodKind,
                closingDay: job.payClosingDay, payDay: job.payDay,
                weekStartDay: job.payWeekStartDay, anchor: job.payPeriodAnchor,
                payWeekday: job.payWeekday
            )
            return DateInterval(start: period.start, end: period.end)
        case .year:
            let start = calendar.date(from: calendar.dateComponents([.year], from: anchor))!
            return DateInterval(start: start, end: calendar.date(byAdding: .year, value: 1, to: start)!)
        case .custom: return DateInterval(start: calendar.startOfDay(for: customStart), end: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: customEnd))!)
        }
    }

    private var calculations: [(Shift, WageCalculation)] {
        WageBatch.calculate(batchData, interval: interval, source: source, jobID: selectedJobID)
    }

    private var batchData: WageBatch.Data {
        WageBatch.Data(
            jobs: jobs, shifts: shifts, breaks: breaks, rates: rates, premiumRules: premiumRules,
            weekStartDay: settings.first?.weekStartDay ?? 2,
            currencyFractionDigits: CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale),
            locale: locale,
            region: settings.first?.region ?? .japan
        )
    }

    private var periodHeading: PeriodHeading {
        switch range {
        case .day:
            PeriodHeadingFormatter.day(anchor, locale: locale)
        case .week:
            PeriodHeadingFormatter.week(containing: anchor, interval: interval, locale: locale)
        case .month, .payPeriod:
            PeriodHeadingFormatter.month(anchor, locale: locale)
        case .year:
            PeriodHeadingFormatter.year(anchor, locale: locale)
        case .custom:
            PeriodHeading(title: "", subtitle: nil)
        }
    }

    var body: some View {
        Group {
            if settings.first?.biometricLockEnabled == true && !sensitiveContentUnlocked {
                SensitiveAccessGate { sensitiveContentUnlocked = true }
            } else {
                earningsContent
            }
        }
        .onDisappear { sensitiveContentUnlocked = false }
    }

    private var earningsContent: some View {
        NavigationStack {
            ScrollView {
                if isWide {
                    // Two columns when there's room (iPhone Duo inner screen, landscape): the range
                    // and totals on the left, the per-shift detail and payments on the right.
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 16) {
                            controls
                            totals
                            IncomeWallCard()
                            if !calculations.isEmpty { jobChart }
                        }
                        .frame(maxWidth: .infinity)
                        VStack(spacing: 16) {
                            if !calculations.isEmpty { details } else { emptyState }
                            paymentsSection
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding()
                } else {
                    VStack(spacing: 16) {
                        controls
                        totals
                        IncomeWallCard()
                        if !calculations.isEmpty { jobChart; details } else { emptyState }
                        paymentsSection
                    }.padding()
                }
            }
            .appBackdrop()
            .onGeometryChange(for: Bool.self) { $0.size.width >= AdaptiveLayout.wideMinWidth } action: { isWide = $0 }
            .navigationTitle("tab.earnings")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { exportMonthlyReport() } label: { Image(systemName: "doc.richtext") }
                        .accessibilityLabel("report.exportPDF")
                        .accessibilityIdentifier("report.exportPDF")
                    Button { showingPayment = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("payment.add")
                }
            }
            .sheet(isPresented: $showingPayment) { PaymentEditorView(defaultInterval: interval, selectedJobID: selectedJobID) }
            .fileExporter(
                isPresented: $exportingMonthlyReport,
                document: monthlyReportDocument,
                contentType: .pdf,
                defaultFilename: monthlyReportFilename
            ) { result in
                if case .failure(let error) = result { reportMessage = error.localizedDescription }
            }
            .alert("report.failed", isPresented: Binding(
                get: { reportMessage != nil },
                set: { if !$0 { reportMessage = nil } }
            )) {
                Button("common.ok") { reportMessage = nil }
            } message: {
                Text(reportMessage ?? "")
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            rangeSelector
            if range == .custom {
                VStack(spacing: 12) {
                    DateField("range.start", selection: $customStart)
                        .onChange(of: customStart) { _, newStart in if customEnd < newStart { customEnd = newStart } }
                    DateField("range.end", selection: $customEnd, in: customStart...Date.distantFuture)
                }
                .frostedCard()
            } else {
                HStack {
                    PeriodStepButton(systemImage: "chevron.left") { move(-1) }
                    Spacer()
                    VStack(spacing: 3) {
                        Text(periodHeading.title)
                            .font(.headline)
                            .rollsDigits(interval.start.timeIntervalSinceReferenceDate)
                            .accessibilityIdentifier("earnings.period.title")
                        if let subtitle = periodHeading.subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .accessibilityIdentifier("earnings.period.subtitle")
                        }
                    }
                    Spacer()
                    PeriodStepButton(systemImage: "chevron.right") { move(1) }
                }
            }
            sourceAndJob
        }
    }

    /// Scheduled or actual hours, with the job filter at the end of the same row.
    private var sourceAndJob: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Picker("earnings.source", selection: $source) {
                ForEach(TimeSource.allCases) { Text($0.localizedTitle(locale: locale)).tag($0) }
            }.pickerStyle(.segmented)
            Menu {
                Picker("earnings.job", selection: $selectedJobID) {
                    Text("common.allJobs").tag(nil as UUID?)
                    ForEach(jobs) { Text($0.displayName).tag(Optional($0.id)) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(selectedJobName).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                }
                .font(.subheadline)
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 42)
                // A long name is cut rather than squeezing the segments.
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 170)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                .glassControl(in: Capsule())
            }
            .accessibilityLabel(Text("earnings.job"))
            .accessibilityValue(selectedJobName)
            .accessibilityIdentifier("earnings.job")
        }
    }

    private var selectedJobName: String {
        jobs.first { $0.id == selectedJobID }?.displayName ?? AppLocalization.string("common.allJobs", defaultValue: "All jobs", locale: locale)
    }

    /// Day / week / month as a segmented control, and the less common ranges in a "More" menu, so the
    /// row fits on every width (six capsules overflowed and cut "Custom" off on phones).
    private var rangeSelector: some View {
        // At accessibility text sizes the menu goes under the segments so its title isn't cut to "…".
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(spacing: 2) {
                ForEach(EarningsRange.primary) { option in
                    Button { select(option) } label: {
                        Text(option.localizedTitle(locale: locale))
                            .font(.subheadline.weight(range == option ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .matchedGeometryEffect(id: option, in: rangeSelection)
                            .foregroundStyle(range == option ? .white : .primary)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(range == option ? .isSelected : [])
                    .accessibilityIdentifier("earnings.range.\(option.rawValue)")
                }
            }
            // One capsule that moves between the options, as in the system segmented control.
            .background {
                if EarningsRange.primary.contains(range) {
                    Capsule().fill(Color.accentColor)
                        .matchedGeometryEffect(id: range, in: rangeSelection, isSource: false)
                }
            }
            .padding(3)
            .glassSurface(in: Capsule())

            Menu {
                ForEach(EarningsRange.more) { option in
                    Button { select(option) } label: {
                        if range == option {
                            Label(option.localizedTitle(locale: locale), systemImage: "checkmark")
                        } else {
                            Text(option.localizedTitle(locale: locale))
                        }
                    }
                    .accessibilityIdentifier("earnings.range.\(option.rawValue)")
                }
            } label: {
                HStack(spacing: 4) {
                    Text(EarningsRange.more.contains(range)
                         ? range.localizedTitle(locale: locale)
                         : AppLocalization.string("range.more", defaultValue: "More", locale: locale))
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(EarningsRange.more.contains(range) ? .semibold : .regular))
                .padding(.horizontal, 14)
                .frame(minHeight: 42)
                .foregroundStyle(EarningsRange.more.contains(range) ? .white : .primary)
                .glassControl(tint: EarningsRange.more.contains(range) ? .accentColor : nil, in: Capsule())
            }
            .accessibilityIdentifier("earnings.range.more")
        }
        .animation(reduceMotion ? nil : AppMotion.selection, value: range)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("earnings.range")
    }

    private func select(_ option: EarningsRange) {
        range = option
        if option == .payPeriod, selectedJobID == nil { selectedJobID = jobs.first?.id }
    }

    private var emptyState: some View {
        ContentUnavailableView("earnings.empty", systemImage: "banknote", description: Text("earnings.empty.description"))
    }

    private var totals: some View {
        // `calculations` recomputes every shift's wage, so read it once per render.
        let rows = calculations
        let total = rows.reduce(Decimal.zero) { $0 + $1.1.total }
        let labor = rows.reduce(Decimal.zero) { $0 + $1.1.baseWage + $1.1.premiumWage }
        let transport = rows.reduce(Decimal.zero) { $0 + $1.1.transport }
        let minutes = rows.reduce(0) { $0 + $1.1.effectiveMinutes }
        return VStack(alignment: .leading, spacing: 12) {
            Text(source == .scheduled ? "earnings.estimated" : "earnings.actualEstimate").font(.caption).foregroundStyle(.secondary)
            Text(money(total)).font(.system(.largeTitle, design: .rounded).bold().monospacedDigit())
                .rollsDigits(NSDecimalNumber(decimal: total).doubleValue)
            // Side by side when the values fit on one line, stacked at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack { earningMetric("earnings.labor", money(labor), amount: NSDecimalNumber(decimal: labor).doubleValue); earningMetric("shift.transport", money(transport), amount: NSDecimalNumber(decimal: transport).doubleValue); earningMetric("earnings.hours", DurationFormatter.string(minutes: minutes), amount: Double(minutes)) }
                VStack(alignment: .leading, spacing: 8) { earningMetric("earnings.labor", money(labor), amount: NSDecimalNumber(decimal: labor).doubleValue); earningMetric("shift.transport", money(transport), amount: NSDecimalNumber(decimal: transport).doubleValue); earningMetric("earnings.hours", DurationFormatter.string(minutes: minutes), amount: Double(minutes)) }
            }
            if (settings.first?.region ?? .japan).hasWeeklyHolidayAllowance, range != .day {
                weeklyHolidayAllowance(total: total)
            }
            Text("disclaimer.estimate").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).appCard()
    }

    /// Korea's weekly holiday allowance (주휴수당) for the weeks ending in the range, shown beside the
    /// total rather than in it: whether it is owed depends on attendance the app can't see.
    @ViewBuilder private func weeklyHolidayAllowance(total: Decimal) -> some View {
        let weeks = WageBatch.weeklyHolidayAllowances(batchData, interval: interval, source: source, jobID: selectedJobID)
        let amount = weeks.reduce(Decimal.zero) { $0 + $1.amount }
        Divider()
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("earnings.weeklyAllowance.kr").font(.subheadline.weight(.semibold))
                Spacer()
                Text(money(amount)).font(.subheadline.bold().monospacedDigit())
                    .accessibilityIdentifier("earnings.weeklyAllowance.amount")
            }
            if amount > 0 {
                Text(String(
                    format: AppLocalization.string("earnings.weeklyAllowance.withTotal.kr", defaultValue: "%1$d weeks · with the allowance: %2$@", locale: locale),
                    locale: locale, weeks.count, money(total + amount)
                ))
                .font(.caption).foregroundStyle(.secondary)
            }
            Text("earnings.weeklyAllowance.note.kr").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("earnings.weeklyAllowance")
    }

    private func earningMetric(_ key: String, _ value: String, amount: Double) -> some View {
        VStack(alignment: .leading) { Text(LocalizedStringKey(key)).font(.caption2).foregroundStyle(.secondary); Text(value).font(.subheadline.bold().monospacedDigit()).rollsDigits(amount) }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var jobChart: some View {
        let totalsByJob = Dictionary(grouping: calculations, by: \.0.jobID)
            .mapValues { $0.reduce(Decimal.zero) { $0 + $1.1.total } }
        let data = jobs.compactMap { job -> (Job, Decimal)? in
            let value = totalsByJob[job.id] ?? 0
            return value == 0 ? nil : (job, value)
        }
        return Chart(data, id: \.0.id) { item in
            BarMark(x: .value("Job", item.0.displayName), y: .value("Amount", NSDecimalNumber(decimal: item.1).doubleValue)).foregroundStyle(Color(hex: item.0.colorHex))
        }.frame(height: 180).appCard().accessibilityLabel("earnings.byJob")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("earnings.detail").font(.headline)
            ForEach(calculations, id: \.0.id) { shift, calc in
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Text(jobs.first { $0.id == shift.jobID }?.displayName ?? AppLocalization.string("job.unknown")); Spacer(); Text(money(calc.total)).font(.headline.monospacedDigit()) }
                    Text(shift.scheduledStart, format: .dateTime.month().day().hour().minute()).font(.subheadline)
                    Text(String(format: AppLocalization.string("earnings.breakdown"), money(calc.baseWage), money(calc.premiumWage), money(calc.transport))).font(.caption).foregroundStyle(.secondary)
                    if !calc.appliedRuleNames.isEmpty { Label(calc.appliedRuleNames.map { PremiumRuleNames.display($0, locale: locale) }.formatted(.list(type: .and).locale(locale)), systemImage: "plus.forwardslash.minus").font(.caption).foregroundStyle(.secondary) }
                }.padding(.vertical, 7)
                Divider()
            }
        }.appCard()
    }

    private var paymentsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("payment.records").font(.headline); Spacer(); Button("payment.add") { showingPayment = true } }
            let visible = payments.filter { selectedJobID == nil || $0.jobID == selectedJobID }
            if visible.isEmpty { Text("payment.empty").foregroundStyle(.secondary) }
            ForEach(visible.prefix(6)) { payment in
                HStack {
                    VStack(alignment: .leading) { Text(jobs.first { $0.id == payment.jobID }?.displayName ?? AppLocalization.string("job.unknown")); Text(payment.periodStart...payment.periodEnd).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Text(payment.receivedAmount.map(money) ?? "—").font(.headline.monospacedDigit())
                }.padding(.vertical, 5)
            }
        }.appCard()
    }

    private func move(_ amount: Int) {
        if range == .payPeriod {
            anchor = amount < 0 ? interval.start.addingTimeInterval(-1) : interval.end.addingTimeInterval(1)
            return
        }
        let component: Calendar.Component = switch range {
        case .day: .day
        case .week: .weekOfYear
        case .month, .custom, .payPeriod: .month
        case .year: .year
        }
        anchor = Calendar.current.date(byAdding: component, value: amount, to: anchor) ?? anchor
    }

    private func exportMonthlyReport() {
        let report = MonthlyReportService.makeReport(
            month: anchor,
            source: source,
            locale: locale,
            jobs: jobs,
            shifts: shifts,
            breaks: breaks,
            rates: rates,
            premiumRules: premiumRules,
            payments: payments,
            currencyCode: currencyCode,
            weekStartDay: settings.first?.weekStartDay ?? 2,
            region: settings.first?.region ?? .japan
        )
        let data = MonthlyReportService.render(report)
        guard !data.isEmpty else {
            reportMessage = AppLocalization.string("report.renderFailed")
            return
        }
        monthlyReportDocument = MonthlyReportDocument(data: data)
        monthlyReportFilename = MonthlyReportService.filename(for: report.month)
        exportingMonthlyReport = true
    }
}

enum PaymentDeduction: String, CaseIterable, Identifiable, Hashable {
    case incomeTax, employmentInsurance, healthInsurance, pension, residentTax, housingFund, other
    var id: String { rawValue }
    /// Income tax and employment insurance are what most part-time payslips in Japan show
    /// (see `AppRegion.deductionsShownByDefault` for other regions).
    static let shownByDefault: Set<PaymentDeduction> = AppRegion.japan.deductionsShownByDefault

    /// The payslip line's name in the region: the same stored field is 雇用保険 in Japan and
    /// 失业保险 in China, for example.
    func titleKey(region: AppRegion) -> LocalizedStringKey {
        LocalizedStringKey(localizationKey(region: region))
    }

    func localizationKey(region: AppRegion) -> String {
        let base: String = switch self {
        case .incomeTax: "payment.incomeTax"
        case .employmentInsurance: "payment.employmentInsurance"
        case .healthInsurance: "payment.healthInsurance"
        case .pension: "payment.pension"
        case .residentTax: "payment.residentTax"
        case .housingFund: "payment.housingFund"
        case .other: "payment.otherDeductions"
        }
        switch (region, self) {
        case (.chinaMainland, .incomeTax), (.chinaMainland, .employmentInsurance), (.chinaMainland, .healthInsurance), (.chinaMainland, .pension):
            return region.key(base)
        case (.korea, .incomeTax), (.korea, .employmentInsurance), (.korea, .healthInsurance), (.korea, .pension), (.korea, .residentTax):
            return region.key(base)
        default:
            return base
        }
    }
}

struct PaymentEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Query private var jobs: [Job]
    @Query private var shifts: [Shift]
    @Query private var settings: [UserSettings]
    let defaultInterval: DateInterval
    @State private var jobID: UUID?
    @State private var start: Date
    @State private var end: Date
    @State private var gross: Decimal = 0
    @State private var incomeTax: Decimal = 0
    @State private var employmentInsurance: Decimal = 0
    @State private var healthInsurance: Decimal = 0
    @State private var pension: Decimal = 0
    @State private var residentTax: Decimal = 0
    @State private var housingFund: Decimal = 0
    @State private var otherDeductions: Decimal = 0
    @State private var received: Decimal = 0
    @State private var receivedDate = Date()
    @State private var notes = ""
    @State private var issues: [FormIssue] = []
    /// Nil until the user adds a deduction or a payslip fills one: then the region's usual ones.
    @State private var addedDeductions: Set<PaymentDeduction>?

    private var region: AppRegion { settings.first?.region ?? .japan }

    private var shownDeductions: Set<PaymentDeduction> {
        addedDeductions ?? region.deductionsShownByDefault
    }

    private func showDeduction(_ kind: PaymentDeduction) {
        addedDeductions = shownDeductions.union([kind])
    }
    @State private var payslipPhoto: PhotosPickerItem?
    @State private var readingPayslip = false
    @State private var payslipMessage: String?
    @Query private var documents: [EmploymentDocument]

    private var currencyCode: String {
        CurrencyCatalog.validated(settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode)
    }

    private func money(_ amount: Decimal) -> String {
        CurrencyFormatter.string(amount, code: currencyCode, locale: locale)
    }

    private func deductionBinding(_ kind: PaymentDeduction) -> Binding<Decimal> {
        switch kind {
        case .incomeTax: $incomeTax
        case .employmentInsurance: $employmentInsurance
        case .healthInsurance: $healthInsurance
        case .pension: $pension
        case .residentTax: $residentTax
        case .housingFund: $housingFund
        case .other: $otherDeductions
        }
    }

    init(defaultInterval: DateInterval, selectedJobID: UUID?) {
        self.defaultInterval = defaultInterval
        _jobID = State(initialValue: selectedJobID); _start = State(initialValue: defaultInterval.start); _end = State(initialValue: defaultInterval.end.addingTimeInterval(-1))
    }

    var body: some View {
        NavigationStack {
            GlassForm {
                if !issues.isEmpty { Section { FormErrorSummary(issues: issues) } }
                Picker("shift.job", selection: $jobID) { Text("common.choose").tag(nil as UUID?); ForEach(jobs) { Text($0.displayName).tag(Optional($0.id)) } }
                .glassButton()
                if let issue = issues.first(where: { $0.fieldID == "payment.field.job" }) { InlineFieldError(message: issue.message) }
                DateField("range.start", selection: $start)
                DateField("range.end", selection: $end, in: start...Date.distantFuture)
                Section {
                    PhotosPicker(selection: $payslipPhoto, matching: .images) {
                        Label("payslip.scan", systemImage: "doc.text.viewfinder")
                    }
                    .accessibilityIdentifier("payslip.scan")
                    let scanned = documents.filter { $0.type == .payslip && !$0.recognizedText.isEmpty }
                    if !scanned.isEmpty {
                        Menu {
                            ForEach(scanned) { document in
                                Button(document.originalFileName) { applyPayslip(document.recognizedText) }
                            }
                        } label: {
                            Label("payslip.fromLibrary", systemImage: "folder")
                        }
                    }
                    if readingPayslip { ProgressView() }
                    if let payslipMessage { Text(payslipMessage).font(.caption).foregroundStyle(.secondary) }
                } footer: {
                    Text(region.text("payslip.footer"))
                }
                MoneyField("payment.gross", amount: $gross, currencyCode: currencyCode, accessibilityID: "payment.gross")
                    .id("gross.\(formRevision)")
                Section("payment.deductions") {
                    // Only the usual part-time deductions are shown at first; the rest are added on
                    // demand so the form isn't six empty money fields long.
                    ForEach(region.deductionKinds.filter(shownDeductions.contains)) { kind in
                        MoneyField(kind.titleKey(region: region), amount: deductionBinding(kind), currencyCode: currencyCode, accessibilityID: "payment.deduction.\(kind.rawValue)")
                            .id("\(kind.rawValue).\(formRevision)")
                    }
                    let hidden = region.deductionKinds.filter { !shownDeductions.contains($0) }
                    if !hidden.isEmpty {
                        Menu {
                            ForEach(hidden) { kind in
                                Button(kind.titleKey(region: region)) { showDeduction(kind) }
                            }
                        } label: {
                            Label("payment.deduction.add", systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("payment.deduction.add")
                    }
                    LabeledContent("payment.deductions", value: money(totalDeductions))
                }
                MoneyField("payment.received", amount: $received, currencyCode: currencyCode, accessibilityID: "payment.received")
                    .id("received.\(formRevision)")
                DateField("payment.receivedDate", selection: $receivedDate)
                TextField("shift.notes", text: $notes, axis: .vertical).glassField()
                LabeledContent("payment.estimated", value: money(estimatedLabor + estimatedTransport))
                LabeledContent("payment.includedShifts", value: "\(includedShifts.count)")
                if gross > 0, received > 0 { LabeledContent("payment.difference", value: money(received - (gross - totalDeductions))) }
                Text("disclaimer.payment").font(.caption).foregroundStyle(.secondary)
            }
            .navigationTitle("payment.add").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { SheetConfirmButton { save() } }
            }
            .numericKeyboardDoneButton()
            .onAppear { if jobID == nil { jobID = jobs.first?.id } }
            .onChange(of: start) { _, newStart in if end < newStart { end = newStart } }
            .onChange(of: jobID) { _, value in if value != nil { issues.removeAll { $0.fieldID == "payment.field.job" } } }
            .onChange(of: payslipPhoto) { _, item in
                guard let item else { return }
                Task { await readPayslip(item) }
            }
        }
    }

    /// MoneyField keeps its own text while shown; bumping this redraws the fields after a payslip
    /// fills them in.
    @State private var formRevision = 0

    private func readPayslip(_ item: PhotosPickerItem) async {
        readingPayslip = true
        defer { readingPayslip = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
            let rows = try await Task.detached(priority: .userInitiated) { try DeviceOCRService.recognizeRows(in: data) }.value
            applyPayslip(rows.joined(separator: "\n"))
        } catch {
            payslipMessage = error.localizedDescription
        }
    }

    /// Fills only the fields found on the payslip and shows the deductions it filled; nothing is
    /// saved until the user taps Save.
    private func applyPayslip(_ text: String) {
        let fields = PayslipFieldMapper.map(text)
        guard !fields.isEmpty else {
            payslipMessage = AppLocalization.string("payslip.none", defaultValue: "No payslip amounts were found.", locale: locale)
            return
        }
        if let value = fields.gross { gross = value }
        if let value = fields.received { received = value }
        let deductions: [(PaymentDeduction, Decimal?)] = [
            (.incomeTax, fields.incomeTax), (.employmentInsurance, fields.employmentInsurance),
            (.healthInsurance, fields.healthInsurance), (.pension, fields.pension), (.residentTax, fields.residentTax),
            (.housingFund, fields.housingFund)
        ]
        var filled = [fields.gross, fields.received].compactMap { $0 }.count
        for (kind, value) in deductions {
            guard let value else { continue }
            deductionBinding(kind).wrappedValue = value
            showDeduction(kind)
            filled += 1
        }
        formRevision += 1
        payslipMessage = String(format: AppLocalization.string("payslip.filled", defaultValue: "Filled %d fields. Check them against the payslip.", locale: locale), filled)
    }

    private var includedShifts: [Shift] {
        guard let jobID else { return [] }
        let inclusiveEnd = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end)) ?? end
        let period = DateInterval(start: Calendar.current.startOfDay(for: start), end: max(inclusiveEnd, start))
        return shifts.filter {
            !$0.isDeleted && $0.status != .cancelled && $0.status != .absent && $0.jobID == jobID &&
            ModelAdapters.shiftBelongs(start: $0.scheduledStart, to: period)
        }
    }

    private var estimatedLabor: Decimal {
        includedShifts.reduce(0) { result, shift in
            result + (shift.snapshotBaseWage ?? 0) + (shift.snapshotPremiumWage ?? 0) + shift.bonusAmount - shift.deductionAmount
        }
    }

    private var estimatedTransport: Decimal {
        includedShifts.reduce(0) { $0 + $1.transportAmount }
    }

    private var totalDeductions: Decimal {
        incomeTax + employmentInsurance + healthInsurance + pension + residentTax + housingFund + otherDeductions
    }

    private func save() {
        guard let jobID else {
            issues = [FormIssue("payment.job.required", message: AppLocalization.string("error.job.required"), fieldID: "payment.field.job")]
            return
        }
        let payment = Payment(jobID: jobID, periodStart: start, periodEnd: end)
        payment.estimatedLabor = estimatedLabor
        payment.transportAmount = estimatedTransport
        payment.grossAmount = gross > 0 ? gross : nil
        payment.incomeTax = incomeTax
        payment.employmentInsurance = employmentInsurance
        payment.healthInsurance = healthInsurance
        payment.pension = pension
        payment.residentTax = residentTax
        payment.housingFund = housingFund
        payment.otherDeductions = otherDeductions
        payment.deductions = totalDeductions
        payment.includedShiftIDsCSV = includedShifts.map { $0.id.uuidString }.joined(separator: ",")
        // An empty received amount means "not received yet", shown as "—" in the list.
        payment.receivedAmount = received > 0 ? received : nil
        payment.receivedDate = received > 0 ? receivedDate : nil
        payment.notes = notes
        context.insert(payment)
        do { try context.save(); dismiss() }
        catch { issues = [FormIssue("save.failed", message: String(format: AppLocalization.string("error.save.failed"), error.localizedDescription))] }
    }
}
