import SwiftUI

/// Phases of the in-app launch sequence that follows the static launch storyboard.
enum LaunchSplashPhase: Equatable {
    /// Pixel-identical to `LaunchScreenV2.storyboard` (132 pt mark, centred, flat navy), so the
    /// hand-off from the system launch screen is invisible.
    case initial
    /// Mark settles upward, glow and wordmark come in.
    case revealed
    /// Splash zooms through and fades away while the app content settles into place.
    case exiting
    /// Splash removed from the hierarchy.
    case finished
}

struct LaunchSplashView: View {
    let phase: LaunchSplashPhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let launchNavy = Color(hex: "18385B")
    private static let markSize: CGFloat = 132

    private var isRevealed: Bool { phase == .revealed || phase == .exiting }
    private var isExiting: Bool { phase == .exiting || phase == .finished }

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                mark
                wordmark
            }
            // Keep the mark exactly where the storyboard draws it until the reveal starts.
            .offset(y: isRevealed ? -24 : 0)
        }
        // The storyboard centres the mark on the whole screen, not the safe area. Centring in the
        // safe area put the mark lower on notched iPhones and to one side on displays whose
        // status bar runs down an edge (iPhone Duo outer screen), so the hand-off showed two marks.
        .ignoresSafeArea()
        .opacity(isExiting ? 0 : 1)
        .allowsHitTesting(!isExiting)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("launch.splash")
    }

    private var background: some View {
        ZStack {
            Self.launchNavy
            // Depth comes in with the reveal; at `.initial` the background stays flat like the storyboard.
            LinearGradient(
                colors: [Color(hex: "21507F"), Self.launchNavy, Color(hex: "10263F")],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(isRevealed ? 1 : 0)
            RadialGradient(
                colors: [Color.white.opacity(0.16), Color.white.opacity(0)],
                center: .center,
                startRadius: 0,
                endRadius: 220
            )
            .scaleEffect(isRevealed ? 1 : 0.6)
            .opacity(isRevealed ? 1 : 0)
            .offset(y: -40)
        }
        .ignoresSafeArea()
    }

    private var mark: some View {
        Image("LaunchMarkV2")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            // A fixed frame plus transforms only: no relayout per animation frame.
            .frame(width: Self.markSize, height: Self.markSize)
            .shadow(color: .black.opacity(isRevealed ? 0.28 : 0), radius: 18, y: 10)
            .scaleEffect(markScale)
            // The wordmark below occupies layout space from the start; pull the mark down by half of
            // it so that at `.initial` the mark sits at the exact screen centre.
            .offset(y: isRevealed ? 0 : Self.wordmarkHeight / 2)
            .accessibilityHidden(true)
    }

    private var markScale: CGFloat {
        if isExiting { return reduceMotion ? 0.8 : 1.12 }
        return isRevealed ? 0.8 : 1
    }

    private static let wordmarkHeight: CGFloat = 64

    private var wordmark: some View {
        VStack(spacing: 6) {
            Text("app.name")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .opacity(isRevealed && !isExiting ? 1 : 0)
                .offset(y: isRevealed || reduceMotion ? 0 : 10)
            Text("launch.subtitle")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .opacity(isRevealed && !isExiting ? 1 : 0)
                .offset(y: isRevealed || reduceMotion ? 0 : 14)
        }
        .frame(height: Self.wordmarkHeight, alignment: .bottom)
        .padding(.horizontal, 32)
    }
}

extension LaunchSplashPhase {
    /// Runs the full launch sequence, updating `phase` through `set`.
    @MainActor
    static func run(reduceMotion: Bool, set: (LaunchSplashPhase, Animation?) -> Void) async {
        // Hold the static frame (identical to the launch storyboard) long enough to outlast the
        // system's launch-to-app cross-fade, and let the main interface finish its first build
        // underneath, so the reveal starts on an idle main thread and doesn't drop frames.
        try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 280))
        guard !Task.isCancelled else { return set(.finished, nil) }
        set(.revealed, reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.62, bounce: 0.16))

        try? await Task.sleep(for: .milliseconds(reduceMotion ? 380 : 700))
        guard !Task.isCancelled else { return set(.finished, nil) }
        set(.exiting, reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.42))

        try? await Task.sleep(for: .milliseconds(reduceMotion ? 220 : 440))
        set(.finished, nil)
    }
}
