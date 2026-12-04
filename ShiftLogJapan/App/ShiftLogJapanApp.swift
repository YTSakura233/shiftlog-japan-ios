import SwiftUI
import SwiftData

@main
struct ShiftLogJapanApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(AppModelContainer.shared)
    }
}

/// The app's one SwiftData container, shared by the UI and by shortcuts (App Intents), which run in
/// the app's process without a window.
@MainActor
enum AppModelContainer {
    static let shared: ModelContainer = {
        let schema = Schema([
            UserSettings.self, Job.self, WageRate.self, PremiumRule.self,
            Shift.self, ShiftBreak.self, Payment.self, EmploymentDocument.self,
            CredentialReminder.self, VacationPeriod.self
        ])
        let environment = ProcessInfo.processInfo.environment
        let isUITesting = environment["UITEST_MODE"] == "1"
        let isOnboardingUITest = environment["UITEST_ONBOARDING"] == "1"
        do {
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
                try context.save()
            }
            return container
        } catch {
            fatalError("Unable to create local data store: \(error.localizedDescription)")
        }
    }()
}
