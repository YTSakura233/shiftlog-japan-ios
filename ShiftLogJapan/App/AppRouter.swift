import SwiftUI
import UserNotifications

struct ShiftConfirmationRoute: Identifiable, Equatable {
    let shiftID: UUID
    var id: UUID { shiftID }
}

enum NotificationRouteParser {
    static let routeKey = "route"
    static let shiftIDKey = "shiftID"
    static let shiftEndConfirmation = "shiftEndConfirmation"

    static func shiftConfirmationID(
        from userInfo: [AnyHashable: Any],
        requestIdentifier: String? = nil
    ) -> UUID? {
        if userInfo[routeKey] as? String == shiftEndConfirmation,
           let value = userInfo[shiftIDKey] as? String,
           let shiftID = UUID(uuidString: value) {
            return shiftID
        }
        let legacyPrefix = "shift.end."
        guard let requestIdentifier, requestIdentifier.hasPrefix(legacyPrefix) else { return nil }
        return UUID(uuidString: String(requestIdentifier.dropFirst(legacyPrefix.count)))
    }
}

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var shiftConfirmationRoute: ShiftConfirmationRoute?

    private init() {}

    func openShiftConfirmation(shiftID: UUID) {
        shiftConfirmationRoute = ShiftConfirmationRoute(shiftID: shiftID)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate, @unchecked Sendable {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let shiftID = NotificationRouteParser.shiftConfirmationID(
            from: response.notification.request.content.userInfo,
            requestIdentifier: response.notification.request.identifier
        )
        completionHandler()
        guard let shiftID else { return }
        Task { @MainActor in
            AppRouter.shared.openShiftConfirmation(shiftID: shiftID)
        }
    }
}
