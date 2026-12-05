import AppIntents
import SwiftData

/// Clock in from Shortcuts, Siri, the Action button or Control Center without opening the app.
struct ClockInIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.clockIn.title"
    static let description = IntentDescription("intent.clockIn.description")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try await MainActor.run {
            let context = try AppModelContainer.container().mainContext
            let outcome = ClockService.clockIn(context: context)
            ClockService.afterChange(outcome, context: context)
            return ClockService.message(for: outcome, locale: ClockIntentLocale.current(context))
        }
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

struct ClockOutIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.clockOut.title"
    static let description = IntentDescription("intent.clockOut.description")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try await MainActor.run {
            let context = try AppModelContainer.container().mainContext
            let outcome = ClockService.clockOut(context: context)
            ClockService.afterChange(outcome, context: context)
            return ClockService.message(for: outcome, locale: ClockIntentLocale.current(context))
        }
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

/// Replies in the language chosen in the app, like notifications do.
@MainActor
private enum ClockIntentLocale {
    static func current(_ context: ModelContext) -> Locale {
        let code = (try? context.fetch(FetchDescriptor<UserSettings>()))?.first?.localeCode
        return Locale(identifier: code ?? AppLanguage.preferred().rawValue)
    }
}

struct ShiftLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ClockInIntent(),
            phrases: ["Clock in with \(.applicationName)", "Start my shift in \(.applicationName)"],
            shortTitle: "intent.clockIn.short",
            systemImageName: "figure.walk.arrival"
        )
        AppShortcut(
            intent: ClockOutIntent(),
            phrases: ["Clock out with \(.applicationName)", "End my shift in \(.applicationName)"],
            shortTitle: "intent.clockOut.short",
            systemImageName: "figure.walk.departure"
        )
    }
}
