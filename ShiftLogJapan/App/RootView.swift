import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var settings: [UserSettings]
    @State private var splashPhase: LaunchSplashPhase =
        ProcessInfo.processInfo.environment["UITEST_DISABLE_SPLASH"] == "1" ? .finished : .initial

    var body: some View {
        ZStack {
            // No transform on the app content during the splash: UIKit-backed containers
            // (TabView, NavigationStack) stop receiving safe-area insets while scaled, so the
            // tab bar and navigation bar laid out wrongly and jumped into place when the
            // animation ended. The splash zooms and fades on its own instead.
            Group {
                if settings.first?.onboardingCompleted == true {
                    MainTabView()
                } else {
                    OnboardingView(existingSettings: settings.first)
                }
            }

            if splashPhase != .finished {
                LaunchSplashView(phase: splashPhase)
                    .zIndex(10)
            }
        }
        .background(Color(hex: "18385B").ignoresSafeArea())
        .tint(Color("AccentColor"))
        .toggleStyle(GlassToggleStyle())
        .environment(\.locale, appLocale)
        .environment(\.appRegion, settings.first?.region ?? .japan)
        .task {
            guard splashPhase == .initial else { return }
            await LaunchSplashPhase.run(reduceMotion: reduceMotion) { phase, animation in
                if let animation {
                    withAnimation(animation) { splashPhase = phase }
                } else {
                    splashPhase = phase
                }
            }
        }
    }

    /// Computed while the body is built, before any child view's body, so strings that
    /// `AppLocalization.string(_:)` resolves outside the environment already use the new language.
    private var appLocale: Locale {
        let locale = Locale(identifier: settings.first?.localeCode ?? Locale.current.identifier)
        if AppLocalization.currentLocale != locale { AppLocalization.currentLocale = locale }
        return locale
    }
}

struct MainTabView: View {
    @StateObject private var router = AppRouter.shared
    @Query private var settings: [UserSettings]
    @Query private var jobs: [Job]
    @Query private var shifts: [Shift]
    @Query private var breaks: [ShiftBreak]
    @Query private var vacationPeriods: [VacationPeriod]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @State private var selectedTab = 0
    @State private var clockResult: String?
    @Environment(\.locale) private var locale

    private var widgetSnapshotVersion: Int {
        var hasher = Hasher()
        settings.forEach { hasher.combine($0.localeCode); hasher.combine($0.regionCode); hasher.combine($0.currencyCode); hasher.combine($0.weekStartDay); hasher.combine($0.updatedAt) }
        jobs.forEach { hasher.combine($0.id); hasher.combine($0.displayName); hasher.combine($0.colorHex); hasher.combine($0.updatedAt) }
        shifts.forEach { hasher.combine($0.id); hasher.combine($0.updatedAt); hasher.combine($0.isDeleted) }
        breaks.forEach { hasher.combine($0.id); hasher.combine($0.start); hasher.combine($0.end) }
        vacationPeriods.forEach { hasher.combine($0.id); hasher.combine($0.startDate); hasher.combine($0.endDate); hasher.combine($0.allowedMinutesPerSevenDays) }
        settings.forEach { hasher.combine($0.weeklyLimitMinutes); hasher.combine($0.cautionMinutes); hasher.combine($0.warningMinutes) }
        // The vacation window moves with the day.
        hasher.combine(Calendar.current.startOfDay(for: Date()))
        return hasher.finalize()
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("tab.calendar", systemImage: "calendar", value: 0) { CalendarDashboardView() }
            Tab("tab.earnings", systemImage: "banknote", value: 1) { EarningsView() }
            Tab("tab.jobs", systemImage: "briefcase", value: 2) { JobsView() }
            Tab("tab.me", systemImage: "person.crop.circle", value: 3) { SettingsView() }
        }
        .sheet(item: $router.shiftConfirmationRoute) { route in
            if let shift = shifts.first(where: { $0.id == route.shiftID && !$0.isDeleted }) {
                ShiftEditorView(shift: shift, confirmationMode: true)
            } else {
                NavigationStack {
                    ContentUnavailableView(
                        "notification.shiftEnd.unavailable",
                        systemImage: "calendar.badge.exclamationmark"
                    )
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            SheetCloseButton { router.shiftConfirmationRoute = nil }
                        }
                    }
                }
            }
        }
        // The Control Center button opens the app with this link to clock in or out.
        .onOpenURL { url in
            guard AppLinks.isClock(url) else { return }
            selectedTab = 0
            let outcome = ClockService.toggle(context: context)
            ClockService.afterChange(outcome, context: context)
            clockResult = ClockService.message(for: outcome, locale: locale)
        }
        .alert(
            clockResult ?? "",
            isPresented: Binding(get: { clockResult != nil }, set: { if !$0 { clockResult = nil } })
        ) {
            Button("common.ok") { clockResult = nil }
        }
        .onChange(of: router.shiftConfirmationRoute) { _, route in
            if route != nil { selectedTab = 0 }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Shift reminders only cover the next two weeks (see NotificationBudget), so the plan
            // is refreshed whenever the app comes to the foreground.
            if phase == .active { NotificationRescheduler.replaceAll(from: context) }
            // Leaving the app after planning the week is when a reminder about its hours helps.
            if phase == .background { WorkLimitAlerts.evaluate(from: context) }
        }
        .task {
            guard ProcessInfo.processInfo.environment["UITEST_SHIFT_CONFIRMATION_ROUTE"] == "1",
                  let shift = shifts.first(where: { !$0.isDeleted }) else { return }
            router.openShiftConfirmation(shiftID: shift.id)
        }
        .task(id: widgetSnapshotVersion) {
            WidgetSnapshotService.update(
                jobs: jobs,
                shifts: shifts,
                breaks: breaks,
                localeCode: settings.first?.localeCode ?? AppLanguage.preferred().rawValue,
                weekStartDay: settings.first?.weekStartDay ?? 2,
                vacations: ModelAdapters.vacationLimits(vacationPeriods),
                limits: (
                    settings.first?.weeklyLimitMinutes ?? 28 * 60,
                    settings.first?.cautionMinutes ?? 24 * 60,
                    settings.first?.warningMinutes ?? 26 * 60
                )
            )
        }
    }
}
