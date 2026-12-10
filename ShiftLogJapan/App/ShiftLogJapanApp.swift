import SwiftUI
import SwiftData

@main
struct ShiftLogJapanApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = AppModelContainer.load()

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                RootView().modelContainer(container)
            case .failure(let error):
                // Never crash on launch: explain, keep the data file untouched, and let the person retry.
                DataStoreErrorView(details: error.localizedDescription) {
                    store = AppModelContainer.load()
                }
            }
        }
    }
}

/// The app's one SwiftData container, shared by the UI and by shortcuts (App Intents), which run in
/// the app's process without a window.
@MainActor
enum AppModelContainer {
    private static var cached: ModelContainer?
    /// UI tests only: make the first N opening attempts fail (UITEST_STORE_FAILURES=N).
    private static var simulatedFailuresRemaining: Int = {
        let environment = ProcessInfo.processInfo.environment
        guard environment["UITEST_MODE"] == "1" else { return 0 }
        return Int(environment["UITEST_STORE_FAILURES"] ?? "") ?? 0
    }()

    /// Opens the store once and reuses it. A failure is returned, not fatal, so it can be retried.
    static func load() -> Result<ModelContainer, any Error> {
        if let cached { return .success(cached) }
        do {
            let container = try makeContainer()
            cached = container
            return .success(container)
        } catch {
            return .failure(error)
        }
    }

    /// For callers without a UI (shortcuts): throws when the store can't be opened.
    static func container() throws -> ModelContainer {
        try load().get()
    }

    private static func makeContainer() throws -> ModelContainer {
        if simulatedFailuresRemaining > 0 {
            simulatedFailuresRemaining -= 1
            throw CocoaError(.fileReadUnknown)
        }
        let schema = Schema([
            UserSettings.self, Job.self, WageRate.self, PremiumRule.self,
            Shift.self, ShiftBreak.self, Payment.self, EmploymentDocument.self,
            CredentialReminder.self, VacationPeriod.self
        ])
        let environment = ProcessInfo.processInfo.environment
        let isUITesting = environment["UITEST_MODE"] == "1"
        let isOnboardingUITest = environment["UITEST_ONBOARDING"] == "1"
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: isUITesting, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        if isUITesting {
            let context = ModelContext(container)
            let settings = UserSettings()
            settings.localeCode = environment["UITEST_LOCALE"] ?? "en"
            // UI tests and screenshots of other regions: UITEST_REGION=CN.
            settings.region = AppRegion(code: environment["UITEST_REGION"])
            settings.currencyCode = settings.region.defaultCurrencyCode
            settings.disclaimerAcceptedAt = Date()
            settings.onboardingCompleted = !isOnboardingUITest
            let hasCalendarWeekBreach = environment["UITEST_LIMIT_BREACH"] == "1"
            let hasRollingBreach = environment["UITEST_ROLLING_LIMIT_BREACH"] == "1"
            if hasCalendarWeekBreach || hasRollingBreach {
                settings.weeklyLimitMinutes = 4 * 60
                settings.cautionMinutes = 2 * 60
                settings.warningMinutes = 3 * 60
            }
            context.insert(settings)
            if !isOnboardingUITest && environment["UITEST_DEMO_DATA"] == "1" {
                // Website and App Store screenshots: the same sample jobs as Settings › Load demo data.
                try DemoDataService.load(into: context)
            } else if !isOnboardingUITest {
                let job = Job(displayName: "UI Test Job", hourlyAmount: 1_200, colorHex: AppTheme.palette[0])
                context.insert(job)
                context.insert(WageRate(jobID: job.id, hourlyAmount: 1_200))
                if hasRollingBreach {
                    var calendar = Calendar.current
                    calendar.firstWeekday = settings.weekStartDay
                    let weekStart = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
                    let previousSunday = calendar.date(byAdding: .day, value: -1, to: weekStart)!
                    for day in [previousSunday, weekStart] {
                        let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
                        let end = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
                        context.insert(Shift(jobID: job.id, scheduledStart: start, scheduledEnd: end))
                    }
                } else {
                    let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
                    let end = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: Date())!
                    context.insert(Shift(jobID: job.id, scheduledStart: start, scheduledEnd: end))
                }
            }
            // Performance checks: a long history, UITEST_HISTORY_DAYS=365 for a shift with a break every other day
            // of the past year and the next month.
            if let days = Int(environment["UITEST_HISTORY_DAYS"] ?? ""), let job = try context.fetch(FetchDescriptor<Job>()).first {
                let today = Calendar.current.startOfDay(for: Date())
                for offset in stride(from: -days, through: 30, by: 2) where offset != 0 {
                    let day = Calendar.current.date(byAdding: .day, value: offset, to: today)!
                    let start = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day)!
                    let shift = Shift(jobID: job.id, scheduledStart: start, scheduledEnd: start.addingTimeInterval(6 * 3600))
                    context.insert(shift)
                    context.insert(ShiftBreak(shiftID: shift.id, isActual: false, start: start.addingTimeInterval(3 * 3600), end: start.addingTimeInterval(3.5 * 3600)))
                }
            }
            try context.save()
        }
        return container
    }
}
