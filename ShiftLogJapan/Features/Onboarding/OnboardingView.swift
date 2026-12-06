import SwiftUI
import SwiftData

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    let existingSettings: UserSettings?
    @State private var step = 0
    @State private var localeCode: String
    @State private var region: AppRegion
    @State private var purpose: String
    @State private var limitEnabled: Bool
    @State private var weeklyLimitMinutes: Int
    @State private var rollingCheck = true
    @State private var jobName = ""
    @State private var hourlyText: String
    @State private var issues: [FormIssue] = []
    @State private var importingBackup = false
    @State private var restoreError: String?
    @FocusState private var wageFieldFocused: Bool

    init(existingSettings: UserSettings?) {
        self.existingSettings = existingSettings
        let localeCode = existingSettings?.localeCode ?? Self.preferredLocaleCode()
        _localeCode = State(initialValue: localeCode)
        let region = existingSettings.map { AppRegion(code: $0.regionCode) } ?? AppRegion.preferred()
        _region = State(initialValue: region)
        let purpose = region.purposes[0]
        _purpose = State(initialValue: purpose.id)
        _limitEnabled = State(initialValue: purpose.weeklyLimitMinutes != nil)
        _weeklyLimitMinutes = State(initialValue: purpose.weeklyLimitMinutes ?? 28 * 60)
        _hourlyText = State(initialValue: WageInputParser.format(region.sampleHourlyWage, currencyCode: region.defaultCurrencyCode, locale: Locale(identifier: localeCode)))
    }

    private static let lastStep = 4

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ProgressView(value: Double(step + 1), total: Double(Self.lastStep + 1)).padding(.horizontal, 40)
                ScrollView {
                    Group {
                        switch step {
                        case 0: languageStep
                        case 1: regionStep
                        case 2: purposeStep
                        case 3: ruleStep
                        default: firstJobStep
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Side padding sits inside the scroll view so controls that draw slightly past
                    // their frame (switches) aren't clipped at the scroll view's edge, which showed
                    // on narrow screens such as the iPhone Duo outer display.
                    .padding(.horizontal, 24)
                }
                // On short screens a step can need scrolling; flash the indicator so that's visible.
                .scrollIndicatorsFlash(onAppear: true)
                .scrollIndicatorsFlash(trigger: step)
                Spacer()
                Button(step == Self.lastStep ? "onboarding.finish" : "common.continue") {
                    if step < Self.lastStep { step += 1 } else { finish() }
                }
                .accessibilityIdentifier("onboarding.continue")
                .buttonStyle(.borderedProminent).controlSize(.large)
                if step == 0 {
                    // New phone or reinstall: start from an exported backup instead of the questions.
                    Button { importingBackup = true } label: {
                        Label("onboarding.restore", systemImage: "square.and.arrow.down")
                            .multilineTextAlignment(.center)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint(Text("onboarding.restore.hint"))
                    .accessibilityIdentifier("onboarding.restore")
                }
            }
            .padding(.vertical, 24).navigationTitle("app.name").navigationBarTitleDisplayMode(.inline)
            .numericKeyboardDoneButton { wageFieldFocused = false; formatWageIfValid() }
            .fileImporter(isPresented: $importingBackup, allowedContentTypes: [.json]) { result in
                restoreBackup(result)
            }
            .alert("onboarding.restore.failed", isPresented: Binding(get: { restoreError != nil }, set: { if !$0 { restoreError = nil } })) {
                Button("common.ok") { restoreError = nil }
            } message: {
                Text(restoreError ?? "")
            }
        }
        .environment(\.locale, selectedLocale)
        .environment(\.appRegion, region)
    }

    private var languageStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "globe.asia.australia.fill").font(.system(size: 56)).foregroundStyle(.tint)
            Text("onboarding.language.title").font(.largeTitle.bold())
                .accessibilityIdentifier("onboarding.language.title")
            VStack(spacing: 10) {
                ForEach(AppLanguage.allCases) { language in
                    Button {
                        localeCode = language.rawValue
                    } label: {
                        HStack {
                            Text(language.nativeName)
                                .font(.body.weight(.medium))
                            Spacer()
                            if localeCode == language.rawValue {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.tint)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                        .background(
                            localeCode == language.rawValue
                                ? Color.accentColor.opacity(0.12)
                                : Color.secondary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(localeCode == language.rawValue ? Color.accentColor.opacity(0.45) : .clear)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(localeCode == language.rawValue ? .isSelected : [])
                }
            }
            Text("onboarding.language.note").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Where the user works decides holidays, statutory premiums, minimum wages, income thresholds
    /// and the default currency.
    private var regionStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "map").font(.system(size: 52)).foregroundStyle(.tint)
            Text("onboarding.region.title").font(.largeTitle.bold())
                .accessibilityIdentifier("onboarding.region.title")
            VStack(spacing: 10) {
                ForEach(AppRegion.allCases) { option in
                    choiceRow(
                        Text(verbatim: option.localizedName(locale: selectedLocale)),
                        // An interpolated LocalizedStringKey looks up "onboarding.region.detail.%@", not the
                        // finished key, so build the key first and resolve it in the chosen language.
                        detail: Text(verbatim: regionDetail(option)),
                        isSelected: region == option,
                        identifier: "onboarding.region.\(option.rawValue)"
                    ) { select(option) }
                }
            }
            Text("onboarding.region.note").font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var purposeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "person.text.rectangle").font(.system(size: 52)).foregroundStyle(.tint)
            Text("onboarding.purpose.title").font(.largeTitle.bold())
                .accessibilityIdentifier("onboarding.purpose.title")
            VStack(spacing: 10) {
                ForEach(region.purposes) { option in
                    choiceRow(
                        Text(LocalizedStringKey(option.titleKey)),
                        detail: option.detailKey.map { Text(LocalizedStringKey($0)) },
                        isSelected: purpose == option.id,
                        identifier: "onboarding.purpose.\(option.id)"
                    ) { select(option) }
                }
            }
            Label("disclaimer.short", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func regionDetail(_ option: AppRegion) -> String {
        let key = "onboarding.region.detail.\(option.keySuffix)"
        return AppLocalization.string(key, defaultValue: key, locale: selectedLocale)
    }

    private func select(_ newRegion: AppRegion) {
        guard newRegion != region else { return }
        let previousSample = WageInputParser.format(region.sampleHourlyWage, currencyCode: region.defaultCurrencyCode, locale: selectedLocale)
        region = newRegion
        select(newRegion.purposes[0])
        // Only replace the wage if it is still the previous region's example.
        if hourlyText == previousSample || hourlyText.isEmpty {
            hourlyText = WageInputParser.format(newRegion.sampleHourlyWage, currencyCode: newRegion.defaultCurrencyCode, locale: selectedLocale)
        }
    }

    private func select(_ option: WorkPurpose) {
        purpose = option.id
        limitEnabled = option.weeklyLimitMinutes != nil
        if let minutes = option.weeklyLimitMinutes { weeklyLimitMinutes = minutes }
    }

    private var selectedPurpose: WorkPurpose? { region.purposes.first { $0.id == purpose } }

    private var ruleStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 52)).foregroundStyle(.orange)
            Text("onboarding.rule.title").font(.largeTitle.bold())
            Toggle("settings.limit.enabled", isOn: $limitEnabled)
            if limitEnabled {
                DurationField("settings.weekly.limit", minutes: $weeklyLimitMinutes, in: 60...4_800)
                    .accessibilityIdentifier("onboarding.weeklyLimit")
                Toggle("settings.rolling", isOn: $rollingCheck)
            }
            Text(region.text("disclaimer.full")).font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var firstJobStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !issues.isEmpty { FormErrorSummary(issues: issues) }
            Image(systemName: "briefcase.fill").font(.system(size: 52)).foregroundStyle(.teal)
            Text("onboarding.job.title").font(.largeTitle.bold())
            TextField("job.name", text: $jobName)
                .accessibilityIdentifier("onboarding.job.name")
                .textFieldStyle(.roundedBorder)
                .onChange(of: jobName) { _, _ in clearResolvedIssues() }
            if let issue = issues.first(where: { $0.fieldID == "job.field.name" }) { InlineFieldError(message: issue.message) }
            HStack {
                TextField("job.hourly.placeholder", text: $hourlyText)
                    .keyboardType(CurrencyFormatter.fractionDigits(code: region.defaultCurrencyCode) > 0 ? .decimalPad : .numberPad)
                    .focused($wageFieldFocused)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: hourlyText) { _, _ in clearResolvedIssues() }
                Text(String(format: AppLocalization.string("job.hourly.unit.format", defaultValue: "%@/hour", locale: selectedLocale), region.defaultCurrencyCode))
                    .foregroundStyle(.secondary)
            }
            if let issue = issues.first(where: { $0.fieldID == "job.field.wage" }) { InlineFieldError(message: issue.message) }
            Text("onboarding.job.note").font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finish() {
        var problems: [FormIssue] = []
        if jobName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append(FormIssue("job.name.required", message: AppLocalization.string("error.job.name.required", defaultValue: "error.job.name.required", locale: selectedLocale), fieldID: "job.field.name"))
        }
        let hourlyAmount: Decimal
        do { hourlyAmount = try WageInputParser.parse(hourlyText, currencyCode: region.defaultCurrencyCode) }
        catch {
            let message: String = switch error as? WageInputError {
            case .empty: AppLocalization.string("error.job.wage.required", defaultValue: "error.job.wage.required", locale: selectedLocale)
            case .nonPositive: AppLocalization.string("error.job.wage.positive", defaultValue: "error.job.wage.positive", locale: selectedLocale)
            default: AppLocalization.string("error.job.wage.invalid", defaultValue: "error.job.wage.invalid", locale: selectedLocale)
            }
            problems.append(FormIssue("job.wage.invalid", message: message, fieldID: "job.field.wage"))
            hourlyAmount = 0
        }
        guard problems.isEmpty else { issues = problems; return }
        let settings = existingSettings ?? UserSettings()
        settings.localeCode = localeCode
        settings.region = region
        settings.currencyCode = region.defaultCurrencyCode
        settings.workLimitEnabled = limitEnabled
        settings.weeklyLimitMinutes = weeklyLimitMinutes
        let thresholds = LimitThresholds.defaults(forLimit: weeklyLimitMinutes)
        settings.cautionMinutes = thresholds.caution
        settings.warningMinutes = thresholds.warning
        settings.rollingSevenDayCheckEnabled = rollingCheck
        settings.disclaimerAcceptedAt = Date()
        settings.onboardingCompleted = true
        settings.updatedAt = Date()
        if existingSettings == nil { context.insert(settings) }
        let job = Job(displayName: jobName, hourlyAmount: hourlyAmount, colorHex: AppTheme.palette[0])
        job.statutoryOvertimeEnabled = selectedPurpose?.statutoryOvertime ?? region.statutoryOvertimeOnForNewJobs
        if job.statutoryOvertimeEnabled {
            job.statutoryRestWeekday = region.defaultRestWeekdayForNewJobs
        }
        job.prefectureCode = MinimumWageCatalog.effectiveCode(job.prefectureCode, region: region)
        context.insert(job)
        context.insert(WageRate(jobID: job.id, hourlyAmount: hourlyAmount))
        do {
            try context.save()
        } catch {
            // Undo the partial insert and stay on this step with the typed values intact.
            context.rollback()
            issues = [FormIssue(
                "save.failed",
                message: String(format: AppLocalization.string("error.save.failed", defaultValue: "error.save.failed", locale: selectedLocale), error.localizedDescription)
            )]
        }
    }

    /// Restores an exported backup. On success the restored settings are marked as set up, so the
    /// root view switches straight to the main screens with the backup's own language.
    private func restoreBackup(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
            defer { url.stopAccessingSecurityScopedResource() }
            let payload = try BackupService.decode(Data(contentsOf: url))
            try BackupRestoreService.restore(payload, into: context, completingOnboarding: true, fallbackLocaleCode: localeCode)
            NotificationRescheduler.replaceAll(from: context)
        } catch {
            restoreError = BackupRestoreService.message(for: error, locale: selectedLocale)
        }
    }

    private func clearResolvedIssues() {
        issues.removeAll { issue in
            switch issue.id {
            case "job.name.required": !jobName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case "job.wage.invalid": (try? WageInputParser.parse(hourlyText, currencyCode: region.defaultCurrencyCode)) != nil
            default: false
            }
        }
    }

    private func formatWageIfValid() {
        guard let amount = try? WageInputParser.parse(hourlyText, currencyCode: region.defaultCurrencyCode) else { return }
        hourlyText = WageInputParser.format(amount, currencyCode: region.defaultCurrencyCode, locale: selectedLocale)
    }

    private var selectedLocale: Locale { Locale(identifier: localeCode) }

    private func choiceRow(_ title: Text, detail: Text?, isSelected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    title.font(.body.weight(.medium))
                    if let detail {
                        detail.font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.tint)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 50)
            .background(
                isSelected
                    ? Color.accentColor.opacity(0.12)
                    : Color.secondary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? Color.accentColor.opacity(0.45) : .clear)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private static func preferredLocaleCode(_ locale: Locale = .current) -> String {
        AppLanguage.preferred(for: locale).rawValue
    }
}
