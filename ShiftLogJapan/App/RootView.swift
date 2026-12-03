import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var settings: [UserSettings]
    @State private var splashPhase: LaunchSplashPhase =
        ProcessInfo.processInfo.environment["UITEST_DISABLE_SPLASH"] == "1" ? .finished : .initial

    /// The app content sits slightly scaled down behind the splash and settles to full size as the
    /// splash zooms away, so the exit reads as one continuous motion instead of a plain cross-fade.
    private var contentScale: CGFloat {
        guard !reduceMotion else { return 1 }
        switch splashPhase {
        case .initial, .revealed: return 0.94
        case .exiting, .finished: return 1
        }
    }

    var body: some View {
        ZStack {
            Group {
                if settings.first?.onboardingCompleted == true {
                    MainTabView()
                } else {
                    OnboardingView(existingSettings: settings.first)
                }
            }
            .scaleEffect(contentScale)

            if splashPhase != .finished {
                LaunchSplashView(phase: splashPhase)
                    .zIndex(10)
            }
        }
        .background(Color(hex: "18385B").ignoresSafeArea())
        .tint(Color("AccentColor"))
        .environment(\.locale, Locale(identifier: settings.first?.localeCode ?? Locale.current.identifier))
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
}

struct MainTabView: View {
    @StateObject private var router = AppRouter.shared
    @Query private var settings: [UserSettings]
    @Query private var jobs: [Job]
    @Query private var shifts: [Shift]
    @Query private var breaks: [ShiftBreak]
    @State private var selectedTab = 0

    private var widgetSnapshotVersion: Int {
        var hasher = Hasher()
        settings.forEach { hasher.combine($0.localeCode); hasher.combine($0.currencyCode); hasher.combine($0.updatedAt) }
        jobs.forEach { hasher.combine($0.id); hasher.combine($0.displayName); hasher.combine($0.colorHex); hasher.combine($0.updatedAt) }
        shifts.forEach { hasher.combine($0.id); hasher.combine($0.updatedAt); hasher.combine($0.isDeleted) }
        breaks.forEach { hasher.combine($0.id); hasher.combine($0.start); hasher.combine($0.end) }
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
        .onChange(of: router.shiftConfirmationRoute) { _, route in
            if route != nil { selectedTab = 0 }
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
                localeCode: settings.first?.localeCode ?? AppLanguage.preferred().rawValue
            )
        }
    }
}
