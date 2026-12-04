import SwiftUI
import UserNotifications
import EventKit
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
    @State private var notificationPermission = PermissionState.unknown
    @State private var calendarPermission = PermissionState.unknown
    @Environment(\.scenePhase) private var scenePhase

    private var settings: UserSettings? { settingsList.first }
    private var displayedAppVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        // Shown as "Ver. 27.0.0 (1)"; the version itself stays numeric as App Store Connect requires.
        guard let build, !build.isEmpty else { return "Ver. \(version)" }
        return "Ver. \(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("settings.rules") {
                    Picker("settings.region", selection: regionBinding) {
                        ForEach(AppRegion.allCases) { region in
                            Text(verbatim: region.localizedName(locale: locale)).tag(region)
                        }
                    }
                    .accessibilityIdentifier("settings.region")
                    Text("settings.region.note").font(.caption).foregroundStyle(.secondary)
                    // Drives the calendar rows, the weekly hours on the home screen and widget,
                    // the earnings "week" range and the weekly limit check.
                    Picker("settings.weekStart", selection: binding(\.weekStartDay, default: 2)) {
                        ForEach(1...7, id: \.self) { day in
                            Text(weekdayName(day)).tag(day)
                        }
                    }
                    .accessibilityIdentifier("settings.weekStart")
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
                    Text((settings?.region ?? .japan).text("disclaimer.full")).font(.caption).foregroundStyle(.secondary)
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
                    PermissionRow(
                        title: "settings.notifications",
                        systemImage: "bell",
                        status: notificationPermission,
                        identifier: "settings.permission.notifications"
                    ) {
                        _ = await NotificationService.shared.requestAuthorization()
                        await refreshPermissions()
                        if notificationPermission == .authorized { NotificationRescheduler.replaceAll(from: context) }
                    }
                    PermissionRow(
                        title: "settings.calendar",
                        systemImage: "calendar.badge.plus",
                        status: calendarPermission,
                        identifier: "settings.permission.calendar"
                    ) {
                        _ = await CalendarService.shared.requestAccess()
                        await refreshPermissions()
                    }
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
                do { let url = try result.get(); guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }; defer { url.stopAccessingSecurityScopedResource() }; try BackupRestoreService.restore(BackupService.decode(Data(contentsOf: url)), into: context); NotificationRescheduler.replaceAll(from: context); message = String(localized: "backup.restored") }
                catch { message = BackupRestoreService.message(for: error, locale: locale) }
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
            .task { await refreshPermissions() }
            .onChange(of: scenePhase) { _, phase in
                // Picks up changes made in the system Settings app.
                if phase == .active { Task { await refreshPermissions() } }
            }
        }
    }

    private func refreshPermissions() async {
        notificationPermission = await PermissionState.notifications()
        calendarPermission = PermissionState.calendar()
    }

    /// The region decides holidays, statutory premiums, minimum wages, thresholds and deduction
    /// names; stored records stay as they are. The currency follows when it was still the previous
    /// region's default (no amounts are converted).
    private var regionBinding: Binding<AppRegion> {
        Binding(
            get: { settings?.region ?? .japan },
            set: { region in
                guard let settings, settings.region != region else { return }
                let previous = settings.region
                settings.region = region
                if CurrencyCatalog.validated(settings.currencyCode) == previous.defaultCurrencyCode {
                    settings.currencyCode = region.defaultCurrencyCode
                }
                settings.updatedAt = Date()
                _ = context.saveReportingFailure(locale: locale, rollbackOnFailure: true)
            }
        )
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

    /// Weekday name (1 = Sunday … 7 = Saturday) in the app language.
    private func weekdayName(_ day: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let symbols = calendar.standaloneWeekdaySymbols
        return symbols.indices.contains(day - 1) ? symbols[day - 1] : "\(day)"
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
        let fileNames = stageDeletionOfAllRecords()
        do { try context.save() } catch { context.rollback(); throw error }
        fileNames.forEach { try? DocumentFileStore.remove($0) }
    }

    /// Marks every record for deletion without saving, and returns the document files that
    /// belong to them (removed only after a successful save).
    private func stageDeletionOfAllRecords() -> [String] {
        let fileNames = documents.map(\.localFileName)
        documents.forEach(context.delete)
        credentialReminders.forEach(context.delete)
        vacationPeriods.forEach(context.delete)
        payments.forEach(context.delete); breaks.forEach(context.delete); shifts.forEach(context.delete); rules.forEach(context.delete); rates.forEach(context.delete); jobs.forEach(context.delete)
        settingsList.forEach(context.delete)
        return fileNames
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

/// What the app knows about a system permission, as shown in Settings.
enum PermissionState: Equatable {
    case unknown, notDetermined, authorized, denied

    static func notifications() async -> PermissionState {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .authorized, .provisional, .ephemeral: .authorized
        case .denied: .denied
        @unknown default: .unknown
        }
    }

    static func calendar() -> PermissionState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .fullAccess, .authorized: .authorized
        // Write-only access can't read back the events the app updates, so it counts as off.
        case .denied, .restricted, .writeOnly: .denied
        @unknown default: .unknown
        }
    }
}

/// A permission with its current state. Tapping asks for it the first time, and opens the app's
/// page in the system Settings app once it has been answered (iOS won't ask twice).
struct PermissionRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let status: PermissionState
    let identifier: String
    let request: () async -> Void

    var body: some View {
        Button {
            switch status {
            case .notDetermined, .unknown:
                Task { await request() }
            case .authorized, .denied:
                SystemSettingsOpener.openAppSettings()
            }
        } label: {
            LabeledContent {
                HStack(spacing: 4) {
                    Text(statusKey).foregroundStyle(statusColor)
                    if status == .denied || status == .authorized {
                        Image(systemName: "arrow.up.forward.app").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } label: {
                Label(title, systemImage: systemImage)
            }
        }
        .accessibilityIdentifier(identifier)
    }

    private var statusKey: LocalizedStringKey {
        switch status {
        case .authorized: "permission.on"
        case .denied: "permission.off.openSettings"
        case .notDetermined, .unknown: "permission.enable"
        }
    }

    private var statusColor: Color {
        switch status {
        case .authorized: .green
        case .denied: .orange
        case .notDetermined, .unknown: .accentColor
        }
    }
}
