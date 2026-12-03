import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct DataDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Query private var settingsList: [UserSettings]
    @Query private var jobs: [Job]
    @Query private var rates: [WageRate]
    @Query private var rules: [PremiumRule]
    @Query private var shifts: [Shift]
    @Query private var breaks: [ShiftBreak]
    @Query private var payments: [Payment]
    @Query private var documents: [EmploymentDocument]
    @Query private var credentialReminders: [CredentialReminder]
    @Query private var vacationPeriods: [VacationPeriod]
    @State private var exportDocument: DataDocument?
    @State private var exportType = UTType.json
    @State private var exportName = "ShiftLog-Backup"
    @State private var exporting = false
    @State private var importing = false
    @State private var message: String?
    @State private var showingDeleteAll = false
    @State private var showingDonation = false

    private var settings: UserSettings? { settingsList.first }
    private var displayedAppVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        guard let build, !build.isEmpty else { return version }
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("settings.rules") {
                    Toggle("settings.limit.enabled", isOn: binding(\.workLimitEnabled, default: true))
                    if settings?.workLimitEnabled == true {
                        DurationField("settings.weekly.limit", minutes: weeklyLimitBinding, in: 60...4_800)
                            .accessibilityIdentifier("settings.weekly.limit")
                        DurationField("settings.caution", minutes: binding(\.cautionMinutes, default: 1_440), in: thresholdRanges.caution)
                            .accessibilityIdentifier("settings.caution")
                        DurationField("settings.warning", minutes: binding(\.warningMinutes, default: 1_560), in: thresholdRanges.warning)
                            .accessibilityIdentifier("settings.warning")
                        Toggle("settings.rolling", isOn: binding(\.rollingSevenDayCheckEnabled, default: true))
                    }
                    Text("disclaimer.full").font(.caption).foregroundStyle(.secondary)
                }
                Section("settings.display") {
                    Picker("settings.language", selection: languageBinding) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.nativeName).tag(language.rawValue)
                        }
                    }
                    NavigationLink {
                        CurrencySelectionView(selection: binding(\.currencyCode, default: AppConfiguration.defaultCurrencyCode))
                    } label: {
                        LabeledContent(
                            "settings.currency",
                            value: currencyDescription(settings?.currencyCode ?? AppConfiguration.defaultCurrencyCode)
                        )
                    }
                    .accessibilityIdentifier("settings.currency")
                    Text("settings.currency.note").font(.caption).foregroundStyle(.secondary)
                }
                Section("settings.permissions") {
                    Button { Task { message = await NotificationService.shared.requestAuthorization() ? String(localized: "notification.enabled") : String(localized: "notification.denied") } } label: { Label("settings.notifications", systemImage: "bell") }
                    Button { Task { message = await CalendarService.shared.requestAccess() ? String(localized: "calendar.enabled") : String(localized: "calendar.permission.denied") } } label: { Label("settings.calendar", systemImage: "calendar.badge.plus") }
                    Button { syncCalendar() } label: { Label("settings.calendar.syncNow", systemImage: "arrow.triangle.2.circlepath") }
                }
                Section("settings.records") {
                    NavigationLink { VacationPeriodsView() } label: { Label("vacation.title", systemImage: "sun.max") }
                        .accessibilityIdentifier("settings.vacations")
                    NavigationLink { DocumentLibraryView() } label: { Label("document.library", systemImage: "folder.badge.person.crop") }
                    NavigationLink { CredentialRemindersView() } label: { Label("credential.title", systemImage: "calendar.badge.exclamationmark") }
                    NavigationLink { OfficialHelpView() } label: { Label("help.title", systemImage: "questionmark.circle") }
                    Toggle("privacy.biometricLock", isOn: binding(\.biometricLockEnabled, default: false))
                    Text("privacy.biometricLock.description").font(.caption).foregroundStyle(.secondary)
                }
                Section("settings.data") {
                    Button { exportBackup() } label: { Label("settings.backup.export", systemImage: "square.and.arrow.up") }
                    Button { importing = true } label: { Label("settings.backup.restore", systemImage: "square.and.arrow.down") }
                    Button { exportCSV() } label: { Label("settings.csv", systemImage: "tablecells") }
                    Button {
                        do { try DemoDataService.load(into: context); message = String(localized: "demo.loaded") }
                        catch { context.rollback(); message = String(format: String(localized: "error.save.failed"), error.localizedDescription) }
                    } label: { Label("settings.demo.load", systemImage: "sparkles") }
                    Button("settings.deleteAll", role: .destructive) { showingDeleteAll = true }
                }
                Section("settings.privacy") {
                    Label("privacy.local", systemImage: "iphone.gen3")
                    Label("privacy.noTracking", systemImage: "hand.raised")
                    Text("privacy.detail").font(.caption).foregroundStyle(.secondary)
                }
                Section("settings.about") {
                    LabeledContent("settings.version", value: displayedAppVersion)
                    Label("settings.offlineReady", systemImage: "wifi.slash")
                }
                Section("support.links.title") {
                    Link(destination: AppConfiguration.githubURL) {
                        Label("support.github", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .accessibilityIdentifier("settings.github")
                    Link(destination: AppConfiguration.websiteURL) {
                        Label("support.website", systemImage: "globe")
                    }
                    .accessibilityIdentifier("settings.website")
                    Button { showingDonation = true } label: {
                        Label("support.donate", systemImage: "heart.circle.fill")
                    }
                    .accessibilityIdentifier("settings.donate")
                }
            }
            .navigationTitle("tab.me")
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: exportType, defaultFilename: exportName) { result in if case .failure(let error) = result { message = error.localizedDescription } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do { let url = try result.get(); guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }; defer { url.stopAccessingSecurityScopedResource() }; try restore(BackupService.decode(Data(contentsOf: url))); NotificationRescheduler.replaceAll(from: context); message = String(localized: "backup.restored") }
                catch { message = error.localizedDescription }
            }
            .alert("common.notice", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("common.ok") { message = nil } } message: { Text(message ?? "") }
            .confirmationDialog("settings.delete.confirm", isPresented: $showingDeleteAll, titleVisibility: .visible) {
                Button("settings.deleteAll", role: .destructive) {
                    do {
                        try deleteAll()
                        NotificationRescheduler.replaceAll(from: context)
                    } catch {
                        context.rollback()
                        let template = AppLocalization.string("error.save.failed", defaultValue: "Could not save: %@", locale: locale)
                        message = String(format: template, locale: locale, error.localizedDescription)
                    }
                }
            }
            .sheet(isPresented: $showingDonation) { DonationView() }
        }
    }

    /// Changing the language also re-schedules pending notifications, whose text is fixed when
    /// scheduled, so upcoming reminders arrive in the newly chosen language.
    private var languageBinding: Binding<String> {
        Binding(
            get: { settings?.localeCode ?? AppLanguage.preferred().rawValue },
            set: { code in
                guard let settings, settings.localeCode != code else { return }
                settings.localeCode = code
                settings.updatedAt = Date()
                guard context.saveReportingFailure(locale: Locale(identifier: code), rollbackOnFailure: true) else { return }
                NotificationRescheduler.rescheduleAll(
                    jobs: jobs,
                    shifts: shifts,
                    credentialReminders: credentialReminders,
                    locale: Locale(identifier: code)
                )
            }
        )
    }

    /// Ranges that keep caution ≤ warning ≤ weekly limit. Built defensively so restored or legacy
    /// values that are out of order can never produce an invalid range.
    private var thresholdRanges: (caution: ClosedRange<Int>, warning: ClosedRange<Int>) {
        let limit = max(1, settings?.weeklyLimitMinutes ?? 1_680)
        let warning = min(max(1, settings?.warningMinutes ?? 1_560), limit)
        let caution = min(max(1, settings?.cautionMinutes ?? 1_440), warning)
        return (1...warning, caution...limit)
    }

    /// Lowering the weekly limit pulls the caution and warning thresholds down with it, so they stay
    /// ordered (caution ≤ warning ≤ limit) and the risk levels keep making sense.
    private var weeklyLimitBinding: Binding<Int> {
        Binding(
            get: { settings?.weeklyLimitMinutes ?? 1_680 },
            set: { value in
                guard let settings else { return }
                settings.weeklyLimitMinutes = value
                settings.warningMinutes = min(settings.warningMinutes, value)
                settings.cautionMinutes = min(settings.cautionMinutes, settings.warningMinutes)
                settings.updatedAt = Date()
                context.saveReportingFailure(locale: locale, rollbackOnFailure: true)
            }
        )
    }

    private func binding<T>(_ keyPath: ReferenceWritableKeyPath<UserSettings, T>, default defaultValue: T) -> Binding<T> {
        Binding(
            get: { settings?[keyPath: keyPath] ?? defaultValue },
            set: { value in
                guard let settings else { return }
                settings[keyPath: keyPath] = value
                settings.updatedAt = Date()
                // Roll back on failure so the control shows what is actually stored.
                context.saveReportingFailure(locale: locale, rollbackOnFailure: true)
            }
        )
    }

    private func exportBackup() {
        do { exportDocument = DataDocument(data: try BackupService.encode(settings: settingsList, jobs: jobs, rates: rates, rules: rules, shifts: shifts, breaks: breaks, payments: payments, documents: documents, credentialReminders: credentialReminders, vacationPeriods: vacationPeriods)); exportType = .json; exportName = "ShiftLog-Backup-\(Date().formatted(.iso8601.year().month().day()))"; exporting = true }
        catch { message = error.localizedDescription }
    }

    private func exportCSV() { exportDocument = DataDocument(data: BackupService.csv(jobs: jobs, shifts: shifts, breaks: breaks)); exportType = .commaSeparatedText; exportName = "ShiftLog-Shifts"; exporting = true }

    private func syncCalendar() {
        Task { @MainActor in
            var synced = 0
            for shift in shifts where !shift.isDeleted && shift.status != .cancelled {
                guard let job = jobs.first(where: { $0.id == shift.jobID }), job.calendarSyncEnabled else { continue }
                do { shift.calendarEventID = try await CalendarService.shared.upsert(shift: shift, job: job); synced += 1 } catch { message = error.localizedDescription; return }
            }
            guard context.saveReportingFailure(locale: locale) else { return }
            message = String(format: String(localized: "calendar.synced.count"), synced)
        }
    }

    /// Deletes every record, then the stored document files. Files are removed only after the
    /// database delete is saved, so a failed save can't leave records pointing at missing files.
    private func deleteAll() throws {
        let fileNames = documents.map(\.localFileName)
        documents.forEach(context.delete)
        credentialReminders.forEach(context.delete)
        vacationPeriods.forEach(context.delete)
        payments.forEach(context.delete); breaks.forEach(context.delete); shifts.forEach(context.delete); rules.forEach(context.delete); rates.forEach(context.delete); jobs.forEach(context.delete)
        settingsList.forEach(context.delete)
        try context.save()
        fileNames.forEach { try? DocumentFileStore.remove($0) }
    }

    private func restore(_ payload: BackupPayload) throws {
        let currentData = try BackupService.encode(settings: settingsList, jobs: jobs, rates: rates, rules: rules, shifts: shifts, breaks: breaks, payments: payments, documents: documents, credentialReminders: credentialReminders, vacationPeriods: vacationPeriods)
        try saveAutomaticBackup(currentData)
        try deleteAll()
        payload.settings.forEach { r in let m = UserSettings(); m.id = r.id; m.localeCode = r.localeCode; m.currencyCode = CurrencyCatalog.validated(r.currencyCode ?? AppConfiguration.defaultCurrencyCode); m.weekStartDay = r.weekStartDay; m.workLimitEnabled = r.workLimitEnabled; m.weeklyLimitMinutes = r.weeklyLimitMinutes; m.rollingSevenDayCheckEnabled = r.rollingSevenDayCheckEnabled; m.cautionMinutes = r.cautionMinutes; m.warningMinutes = r.warningMinutes; m.disclaimerAcceptedAt = r.disclaimerAcceptedAt; m.onboardingCompleted = r.onboardingCompleted; m.biometricLockEnabled = r.biometricLockEnabled ?? false; context.insert(m) }
        payload.jobs.forEach { r in
            let m = Job(displayName: r.displayName, colorHex: r.colorHex)
            m.id = r.id; m.employerName = r.employerName; m.locationName = r.locationName; m.address = r.address; m.prefectureCode = r.prefectureCode
            m.defaultStartHour = r.defaultStartHour; m.defaultStartMinute = r.defaultStartMinute; m.defaultEndHour = r.defaultEndHour; m.defaultEndMinute = r.defaultEndMinute; m.defaultBreakMinutes = r.defaultBreakMinutes
            m.transportKindRaw = r.transportKindRaw; m.transportAmount = r.transportAmount; m.roundingIntervalMinutes = r.roundingIntervalMinutes; m.roundingDirectionRaw = r.roundingDirectionRaw; m.wageRoundingUnit = r.wageRoundingUnit
            m.payClosingDay = r.payClosingDay; m.payDay = r.payDay; m.shiftReminderMinutes = r.shiftReminderMinutes; m.calendarSyncEnabled = r.calendarSyncEnabled
            m.payPeriodKindRaw = r.payPeriodKindRaw ?? PayPeriodKind.monthly.rawValue; m.payWeekStartDay = r.payWeekStartDay ?? 2; m.payWeekday = r.payWeekday ?? 6; m.payPeriodAnchor = r.payPeriodAnchor ?? Date()
            m.payReminderEnabled = r.payReminderEnabled ?? false; m.payReminderDaysBefore = r.payReminderDaysBefore ?? 1; m.shiftEndReminderEnabled = r.shiftEndReminderEnabled ?? true
            m.notes = r.notes; m.isActive = r.isActive; m.createdAt = r.createdAt; m.updatedAt = r.updatedAt
            context.insert(m)
        }
        payload.rates.forEach { r in let m = WageRate(jobID: r.jobID, hourlyAmount: r.hourlyAmount, effectiveFrom: r.effectiveFrom); m.id = r.id; m.effectiveTo = r.effectiveTo; context.insert(m) }
        payload.premiumRules.forEach { r in let m = PremiumRule(jobID: r.jobID, name: r.name, percentage: r.percentage); m.id = r.id; m.kindRaw = r.kindRaw; m.startMinutesFromMidnight = r.startMinutesFromMidnight; m.endMinutesFromMidnight = r.endMinutesFromMidnight; m.weekdaysCSV = r.weekdaysCSV; m.specificDate = r.specificDate; m.fixedHourlyAmount = r.fixedHourlyAmount; m.fixedShiftAmount = r.fixedShiftAmount; m.stackable = r.stackable; m.priority = r.priority; m.effectiveFrom = r.effectiveFrom; m.effectiveTo = r.effectiveTo; m.enabled = r.enabled; context.insert(m) }
        payload.shifts.forEach { r in let m = Shift(jobID: r.jobID, scheduledStart: r.scheduledStart, scheduledEnd: r.scheduledEnd); m.id = r.id; m.statusRaw = r.statusRaw; m.actualStart = r.actualStart; m.actualEnd = r.actualEnd; m.actualConfirmed = r.actualConfirmed; m.transportAmount = r.transportAmount; m.bonusAmount = r.bonusAmount; m.deductionAmount = r.deductionAmount; m.notes = r.notes; m.recurrenceSeriesID = r.recurrenceSeriesID; m.timeZoneIdentifier = r.timeZoneIdentifier; m.snapshotHourlyRate = r.snapshotHourlyRate; m.snapshotBaseWage = r.snapshotBaseWage; m.snapshotPremiumWage = r.snapshotPremiumWage; m.snapshotTotal = r.snapshotTotal; m.createdAt = r.createdAt; m.updatedAt = r.updatedAt; m.isDeleted = r.isDeleted; context.insert(m) }
        payload.breaks.forEach { r in let m = ShiftBreak(shiftID: r.shiftID, isActual: r.isActual, start: r.start, end: r.end); m.id = r.id; context.insert(m) }
        payload.payments.forEach { r in
            let m = Payment(jobID: r.jobID, periodStart: r.periodStart, periodEnd: r.periodEnd)
            m.id = r.id; m.estimatedLabor = r.estimatedLabor; m.grossAmount = r.grossAmount; m.deductions = r.deductions; m.transportAmount = r.transportAmount
            m.incomeTax = r.incomeTax ?? 0; m.employmentInsurance = r.employmentInsurance ?? 0; m.healthInsurance = r.healthInsurance ?? 0; m.pension = r.pension ?? 0; m.residentTax = r.residentTax ?? 0; m.otherDeductions = r.otherDeductions ?? r.deductions
            m.receivedAmount = r.receivedAmount; m.receivedDate = r.receivedDate; m.notes = r.notes; m.includedShiftIDsCSV = r.includedShiftIDsCSV ?? ""
            context.insert(m)
        }
        for record in payload.documents ?? [] {
            guard let data = record.fileData else { continue }
            let stored = try DocumentFileStore.store(data, preferredExtension: URL(fileURLWithPath: record.originalFileName).pathExtension)
            let document = EmploymentDocument(jobID: record.jobID, paymentID: record.paymentID, type: EmploymentDocumentType(rawValue: record.typeRaw) ?? .other, originalFileName: record.originalFileName, localFileName: stored.fileName, contentTypeIdentifier: record.contentTypeIdentifier, fileSize: stored.size)
            document.id = record.id; document.recognizedText = record.recognizedText; document.createdAt = record.createdAt; document.updatedAt = record.updatedAt
            context.insert(document)
        }
        for record in payload.credentialReminders ?? [] {
            let reminder = CredentialReminder(type: CredentialReminderType(rawValue: record.typeRaw) ?? .residencePeriod, dueDate: record.dueDate, notes: record.notes)
            reminder.id = record.id; reminder.reminderDaysCSV = record.reminderDaysCSV; reminder.enabled = record.enabled; reminder.createdAt = record.createdAt; reminder.updatedAt = record.updatedAt
            context.insert(reminder)
        }
        for record in payload.vacationPeriods ?? [] {
            let period = VacationPeriod(name: record.name, startDate: record.startDate, endDate: record.endDate, allowedMinutesPerSevenDays: record.allowedMinutesPerSevenDays)
            period.id = record.id; period.createdAt = record.createdAt; period.updatedAt = record.updatedAt
            context.insert(period)
        }
        try context.save()
    }

    private func saveAutomaticBackup(_ data: Data) throws {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("AutomaticBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("before-restore-\(Date().ISO8601Format()).json")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    private func currencyDescription(_ code: String) -> String {
        let validated = CurrencyCatalog.validated(code)
        return "\(CurrencyCatalog.localizedName(for: validated, locale: locale)) (\(validated))"
    }
}

private struct CurrencySelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Binding var selection: String
    @State private var searchText = ""

    private var visibleCodes: [String] {
        guard !searchText.isEmpty else { return CurrencyCatalog.allCodes }
        return CurrencyCatalog.allCodes.filter { code in
            code.localizedCaseInsensitiveContains(searchText)
                || CurrencyCatalog.localizedName(for: code, locale: locale).localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List(visibleCodes, id: \.self) { code in
            Button {
                selection = code
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Text(CurrencyCatalog.symbol(for: code, locale: locale))
                        .font(.headline.monospacedDigit())
                        .frame(width: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CurrencyCatalog.localizedName(for: code, locale: locale))
                            .foregroundStyle(.primary)
                        Text(code).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if code == CurrencyCatalog.validated(selection) {
                        Image(systemName: "checkmark").foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.currency.\(code)")
        }
        .navigationTitle("settings.currency")
        .searchable(text: $searchText, prompt: "settings.currency.search")
    }
}
