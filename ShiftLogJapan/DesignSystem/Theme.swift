import SwiftUI

enum AppTheme {
    static let palette = ["5B7DB1", "8A6FB0", "3D8B7D", "C77855", "B05D72", "6B7D52"]
}

extension Color {
    /// Status colours for text and small marks. The system green/orange/red are too light on white
    /// for small text (about 2–4:1); these darker tones reach 4.5:1 on white and on the card
    /// background, and dark mode keeps the system colours, which already contrast with black.
    static let statusGood = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemGreen : UIColor(red: 0.118, green: 0.482, blue: 0.204, alpha: 1) })
    static let statusCaution = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemOrange : UIColor(red: 0.604, green: 0.322, blue: 0, alpha: 1) })
    static let statusDanger = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemRed : UIColor(red: 0.769, green: 0.149, blue: 0.114, alpha: 1) })

    init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted), radix: 16) ?? 0x5B7DB1
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xff) / 255,
                  green: Double((value >> 8) & 0xff) / 255,
                  blue: Double(value & 0xff) / 255,
                  opacity: 1)
    }
}

struct CardModifier: ViewModifier {
    /// On a grouped background (next to a grouped List) the card uses the list rows' colour so the two match.
    var onGroupedBackground = false

    func body(content: Content) -> some View {
        content.padding(16).background(
            onGroupedBackground ? AnyShapeStyle(Color(.secondarySystemGroupedBackground)) : AnyShapeStyle(.background.secondary),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }
}

extension View {
    func appCard(onGroupedBackground: Bool = false) -> some View { modifier(CardModifier(onGroupedBackground: onGroupedBackground)) }
}

/// Width from which screens switch to two columns (iPhone Duo inner screen, landscape on larger
/// phones, wide split-screen windows). Decided by the space a view gets, never the device model.
enum AdaptiveLayout {
    static let wideMinWidth: CGFloat = 700
}
