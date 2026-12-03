import SwiftData
import UIKit

/// Makes failed saves visible instead of silently dropping them.
///
/// The alert is presented from the top-most view controller, so it also appears above sheets and
/// navigation pushes. Callers that own a form keep the form open on failure so nothing typed is lost.
@MainActor
enum SaveFailureReporter {
    static func report(_ error: Error, locale: Locale) {
        let title = AppLocalization.string("error.save.title", defaultValue: "Couldn't save", locale: locale)
        let template = AppLocalization.string("error.save.failed", defaultValue: "Could not save: %@", locale: locale)
        let message = String(format: template, locale: locale, error.localizedDescription)
        let ok = AppLocalization.string("common.ok", defaultValue: "OK", locale: locale)

        guard let presenter = topViewController() else { return }
        // Several quick failures (e.g. toggling repeatedly) should not stack alerts.
        guard !(presenter is UIAlertController) else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: ok, style: .default))
        alert.view.accessibilityIdentifier = "save.failure.alert"
        presenter.present(alert, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController else { return nil }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

extension ModelContext {
    /// Saves and, on failure, tells the user. Returns whether the save succeeded.
    ///
    /// - Parameter rollbackOnFailure: Pass `true` for immediate-apply controls (toggles, list deletes)
    ///   so the UI goes back to what is actually stored. Leave it `false` in forms, where the unsaved
    ///   edits should stay so the user can retry.
    @MainActor
    @discardableResult
    func saveReportingFailure(locale: Locale, rollbackOnFailure: Bool = false) -> Bool {
        do {
            try save()
            return true
        } catch {
            if rollbackOnFailure { rollback() }
            SaveFailureReporter.report(error, locale: locale)
            return false
        }
    }
}
