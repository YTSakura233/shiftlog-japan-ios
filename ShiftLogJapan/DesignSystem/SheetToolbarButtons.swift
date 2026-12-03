import SwiftUI

/// Sheet toolbar buttons that follow the current system design.
///
/// On iOS 26 and later they use the system button roles, which the toolbar renders as Liquid Glass
/// icon buttons (✕ / ✓, the confirm button tinted as the prominent action). Earlier systems keep the
/// text buttons. Accessibility labels and identifiers stay in the app's chosen language, so VoiceOver
/// and UI tests read the same text on every system version.
struct SheetCancelButton: View {
    var title: LocalizedStringKey = "common.cancel"
    var identifier = "common.cancel"
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .cancel, action: action)
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier(identifier)
        } else {
            Button(title, action: action)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct SheetCloseButton: View {
    var title: LocalizedStringKey = "common.close"
    var identifier = "common.close"
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .close, action: action)
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier(identifier)
        } else {
            Button(title, action: action)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct SheetConfirmButton: View {
    var title: LocalizedStringKey = "common.save"
    var identifier = "common.save"
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .confirm, action: action)
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier(identifier)
        } else {
            Button(title, action: action)
                .fontWeight(.semibold)
                .accessibilityIdentifier(identifier)
        }
    }
}
