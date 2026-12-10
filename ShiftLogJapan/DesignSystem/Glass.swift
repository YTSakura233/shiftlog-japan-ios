import SwiftUI

// The app's Liquid Glass surfaces. Summaries, panels and controls are glass; rows of forms and lists,
// which hold text to read and edit, are a still, frosted version of it. Glass is never placed on
// glass: controls sit on the backdrop, or on a card as a tinted button. Before iOS 26 the system
// materials stand in.

// MARK: - Backdrop

/// The soft colours behind every screen. Glass only shows as glass when there is something behind it
/// to bend, and nothing here moves, so it costs no power and draws no attention.
struct AppBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency || contrast == .increased {
                Color(.systemGroupedBackground)
            } else {
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: [
                        [0, 0], [0.55, 0], [1, 0],
                        [0, 0.42], [0.42, 0.5], [1, 0.56],
                        [0, 1], [0.5, 1], [1, 1]
                    ],
                    colors: colorScheme == .dark ? Self.dark : Self.light
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    // The app icon's blue and teal with a little coral.
    private static let light = ["CBDFF7", "E4EEFB", "C8ECEA", "E9EDFB", "F6F7FC", "DAE4FA", "FBE1D8", "EEE8F8", "D0E1F8"].map(Color.init(hex:))
    private static let dark = ["153A63", "0D1E36", "0E3F45", "101A33", "090D18", "15264D", "43222B", "171630", "12335A"].map(Color.init(hex:))
}

extension View {
    func appBackdrop() -> some View { background { AppBackdrop() } }
}

// MARK: - Cards and panels

enum GlassMetrics {
    static let cardRadius: CGFloat = 26
    /// Blocks inside a card or panel, 12 points from its edge, so the two corners stay concentric.
    static let insetRadius: CGFloat = 14
}

extension View {
    /// Glass behind the view. It is a background rather than an effect on the view itself, so text
    /// keeps its own colours.
    func glassSurface(in shape: some InsettableShape) -> some View {
        background {
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                shape.fill(.regularMaterial)
                    .overlay { shape.strokeBorder(.white.opacity(0.25), lineWidth: 0.5) }
            }
        }
    }

    /// A card of related content.
    func appCard() -> some View {
        padding(16).glassSurface(in: RoundedRectangle(cornerRadius: GlassMetrics.cardRadius, style: .continuous))
    }

    /// A panel whose content may slide past its edges, such as the calendar's pages.
    func glassPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.cardRadius, style: .continuous)
        return padding(12).clipShape(shape).glassSurface(in: shape)
    }

    /// A card that holds glass controls: frosted like the rows of a form, since glass isn't put on glass.
    func frostedCard() -> some View {
        padding(16).modifier(FrostedBackground(shape: RoundedRectangle(cornerRadius: GlassMetrics.cardRadius, style: .continuous)))
    }

    /// A block inside a card, panel or row.
    func insetBlock() -> some View {
        background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: GlassMetrics.insetRadius, style: .continuous))
    }
}

// MARK: - Controls

extension View {
    /// A glass button. `prominent` fills it with the tint: for the one main action of a screen.
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    /// Glass for a control that draws its own label: it reacts to touch, and takes `tint` when given.
    @ViewBuilder func glassControl(tint: Color? = nil, in shape: some InsettableShape) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            background(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.regularMaterial), in: shape)
        }
    }
}

/// The previous / next button beside a period's title.
struct PeriodStepButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 24, height: 24)
        }
        .glassButton()
        .buttonBorderShape(.circle)
    }
}

// MARK: - Input

/// The system switch in a glass housing. The thumb still turns into a lens while it is held or dragged,
/// which a switch drawn from scratch would lose. Set once for the whole app in `RootView`.
struct GlassToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            HStack(spacing: 12) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The switch carries the label for VoiceOver.
                    .accessibilityHidden(true)
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    // Lets the glass behind the track show through.
                    .tint(Color.accentColor.opacity(0.78))
                    .padding(3)
                    .glassSurface(in: Capsule())
            }
        } else {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

/// The glass around a text field. All of it takes the tap, and its rim lights up while typing.
private struct GlassFieldModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let horizontalPadding: CGFloat
    let minHeight: CGFloat
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 6)
            .frame(minHeight: minHeight)
            .glassSurface(in: shape)
            .overlay { shape.strokeBorder(Color.accentColor.opacity(isFocused ? 0.7 : 0), lineWidth: 1.5) }
            .contentShape(shape)
            .onTapGesture { isFocused = true }
            .animation(AppMotion.state, value: isFocused)
    }
}

extension View {
    /// A text field that fills its row. The corners suit one line and several.
    func glassField() -> some View {
        modifier(GlassFieldModifier(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), horizontalPadding: 16, minHeight: 44))
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
    }

    /// A short value typed at the end of a row, with its unit or currency sign.
    func glassValueField() -> some View {
        modifier(GlassFieldModifier(shape: Capsule(), horizontalPadding: 12, minHeight: 34))
    }
}

// MARK: - Forms and lists

/// A `Form` with frosted rows on the app's backdrop.
struct GlassForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { Group { content }.modifier(FrostedRows()) }
            .scrollContentBackground(.hidden)
            .appBackdrop()
    }
}

/// A `List` with frosted rows on the app's backdrop.
struct GlassList<Content: View>: View {
    /// Off when the list is a column of a screen that already has the backdrop.
    var showsBackdrop = true
    @ViewBuilder let content: Content

    var body: some View {
        List { Group { content }.modifier(FrostedRows()) }
            .scrollContentBackground(.hidden)
            .background { if showsBackdrop { AppBackdrop() } }
    }
}

/// Rows let the backdrop's colour through but don't blur or bend it: over a smooth gradient that looks
/// the same as glass, and a long form doesn't need an effect layer for every row.
private struct FrostedRows: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.listRowBackground(Color.frosted(colorScheme, isOpaque: reduceTransparency || contrast == .increased))
    }
}

private struct FrostedBackground<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background(Color.frosted(colorScheme, isOpaque: reduceTransparency || contrast == .increased), in: shape)
    }
}

private extension Color {
    static func frosted(_ scheme: ColorScheme, isOpaque: Bool) -> Color {
        isOpaque ? Color(.secondarySystemGroupedBackground) : .white.opacity(scheme == .dark ? 0.09 : 0.6)
    }
}
