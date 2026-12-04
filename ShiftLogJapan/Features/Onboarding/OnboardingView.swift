import SwiftUI
import SwiftData

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    let existingSettings: UserSettings?
    @State private var step = 0
    @State private var localeCode: String
    @State private var purpose = "student"
    @State private var limitEnabled = true
    @State private var weeklyLimitMinutes = 28 * 60
    @State private var rollingCheck = true
    @State private var jobName = ""
    @State private var hourlyText = "1,200"
    @State private var issues: [FormIssue] = []
    @State private var importingBackup = false
    @State private var restoreError: String?
    @FocusState private var wageFieldFocused: Bool

    init(existingSettings: UserSettings?) {
        self.existingSettings = existingSettings
        _localeCode = State(initialValue: existingSettings?.localeCode ?? Self.preferredLocaleCode())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ProgressView(value: Double(step + 1), total: 4).padding(.horizontal, 40)
                ScrollView {
                    Group {
                        switch step {
                        case 0: languageStep
                        case 1: purposeStep
                        case 2: ruleStep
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
                Button(step == 3 ? "onboarding.finish" : "common.continue") {
                    if step < 3 { step += 1 } else { finish() }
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

    private var purposeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "person.text.rectangle").font(.system(size: 52)).foregroundStyle(.tint)
            Text("onboarding.purpose.title").font(.largeTitle.bold())
                .accessibilityIdentifier("onboarding.purpose.title")
            VStack(spacing: 10) {
                choiceButton("purpose.student", value: "student")
                choiceButton("purpose.family", value: "family")
                choiceButton("purpose.general", value: "general")
                choiceButton("purpose.custom", value: "custom")
            }
            Label("disclaimer.short", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: purpose) { _, value in limitEnabled = value == "student" || value == "family" }
    }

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
            Text("disclaimer.full").font(.footnote).foregroundStyle(.secondary)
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
                    .keyboardType(.numberPad)
                    .focused($wageFieldFocused)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: hourlyText) { _, _ in clearResolvedIssues() }
                Text("job.hourly.unit").foregroundStyle(.secondary)
            }
            if let issue = issues.first(where: { $0.fieldID == "job.field.wage" }) { InlineFieldError(message: issue.message) }
            Text("onboarding.job.note").font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finish() {
        var problems: [FormIssue] = []
        if jobName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append(FormIssue("job.name.required", message: String(localized: "error.job.name.required", locale: selectedLocale), fieldID: "job.field.name"))
        }
        let hourlyAmount: Decimal
        do { hourlyAmount = try WageInputParser.parseJPY(hourlyText) }
        catch {
            let message: String = switch error as? WageInputError {
            case .empty: String(localized: "error.job.wage.required", locale: selectedLocale)
            case .nonPositive: String(localized: "error.job.wage.positive", locale: selectedLocale)
            default: String(localized: "error.job.wage.invalid", locale: selectedLocale)
            }
            problems.append(FormIssue("job.wage.invalid", message: message, fieldID: "job.field.wage"))
            hourlyAmount = 0
        }
        guard problems.isEmpty else { issues = problems; return }
        let settings = existingSettings ?? UserSettings()
        settings.localeCode = localeCode
        settings.workLimitEnabled = limitEnabled
        settings.weeklyLimitMinutes = weeklyLimitMinutes
        settings.cautionMinutes = min(24 * 60, settings.weeklyLimitMinutes)
        settings.warningMinutes = min(26 * 60, settings.weeklyLimitMinutes)
        settings.rollingSevenDayCheckEnabled = rollingCheck
        settings.disclaimerAcceptedAt = Date()
        settings.onboardingCompleted = true
        settings.updatedAt = Date()
        if existingSettings == nil { context.insert(settings) }
        let job = Job(displayName: jobName, hourlyAmount: hourlyAmount, colorHex: AppTheme.palette[0])
        context.insert(job)
        context.insert(WageRate(jobID: job.id, hourlyAmount: hourlyAmount))
        do {
            try context.save()
        } catch {
            // Undo the partial insert and stay on this step with the typed values intact.
            context.rollback()
            issues = [FormIssue(
                "save.failed",
                message: String(format: String(localized: "error.save.failed", locale: selectedLocale), error.localizedDescription)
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
            case "job.wage.invalid": (try? WageInputParser.parseJPY(hourlyText)) != nil
            default: false
            }
        }
    }

    private func formatWageIfValid() {
        guard let amount = try? WageInputParser.parseJPY(hourlyText) else { return }
        hourlyText = WageInputParser.formatJPY(amount, locale: selectedLocale)
    }

    private var selectedLocale: Locale { Locale(identifier: localeCode) }

    private func choiceButton(_ title: LocalizedStringKey, value: String) -> some View {
        Button {
            purpose = value
        } label: {
            HStack {
                Text(title)
                    .font(.body.weight(.medium))
                Spacer()
                if purpose == value {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.tint)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(
                purpose == value
                    ? Color.accentColor.opacity(0.12)
                    : Color.secondary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(purpose == value ? Color.accentColor.opacity(0.45) : .clear)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(purpose == value ? .isSelected : [])
    }

    private static func preferredLocaleCode(_ locale: Locale = .current) -> String {
        AppLanguage.preferred(for: locale).rawValue
    }
}
