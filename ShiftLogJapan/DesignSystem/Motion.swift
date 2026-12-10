import SwiftUI

/// The app's motion, built only from the system springs so it moves like the rest of iOS: short,
/// interruptible, and without visible overshoot. Use these instead of ad-hoc durations.
enum AppMotion {
    /// A control or a row changing state, and values that change with it.
    static let state: Animation = .snappy
    /// A selection moving or fading inside a control.
    static let selection: Animation = .snappy(duration: 0.25)
    /// A page of the calendar settling after a swipe or an arrow tap.
    static let page: Animation = .snappy(duration: 0.38)
    /// A page under the finger. Follows closely, and absorbs the jump when a moving page is caught.
    static let tracking: Animation = .interactiveSpring(duration: 0.12)
    /// A meter filling or draining; slower, so the change in amount can be read.
    static let meter: Animation = .smooth(duration: 0.6)
}

extension View {
    /// Rolls the digits of a `Text` towards a higher or lower `value` when it changes, or cross-fades
    /// them when Reduce Motion is on.
    func rollsDigits(_ value: Double) -> some View { modifier(RollingDigits(value: value)) }

    /// For content that replaces other content in place: the system blur-replace, or a plain fade when
    /// Reduce Motion is on.
    func replacesInPlace() -> some View { modifier(InPlaceReplacement()) }
}

private struct RollingDigits: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Double

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .numericText(value: value))
            .animation(AppMotion.state, value: value)
    }
}

private struct InPlaceReplacement: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
    }
}
