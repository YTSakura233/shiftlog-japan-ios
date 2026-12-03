import UIKit

/// Opens this app's page in the system Settings app, where a permission that was turned down can be
/// turned back on (iOS only asks once). This is the only URL the app opens itself; it never leaves
/// the device. The privacy test allowlists this file and nothing else.
@MainActor
enum SystemSettingsOpener {
    static func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
