import SwiftUI
import UIKit

/// The date a `PeriodPager` shows and where its pages are. Pages are numbered along an endless strip:
/// turning a page moves on to the next number and the strip slides to it, so a turn can be caught or
/// reversed half way.
///
/// `position` changes on every frame of a drag and is read only by the modifier that offsets the
/// strip, so the pages (which work out hours and limits) aren't rebuilt while the finger moves.
@MainActor @Observable
final class PeriodPagerModel {
    /// The selected date, shown by the current page. It lives here, next to `page`, because the two
    /// must reach the pager in the same update: otherwise the new page shows the old period first.
    var date: Date
    /// The current page.
    fileprivate private(set) var page = 0
    fileprivate private(set) var position = 0.0
    /// The dates of pages that were just left and may still be on screen.
    fileprivate private(set) var leaving: [Int: Date] = [:]
    /// True from the start of a drag until the page has arrived. The pager is then as tall as its
    /// tallest page, not just the current one.
    fileprivate private(set) var isSliding = false
    /// The page whose neighbours exist. They are made while the strip is at rest, so neither the start
    /// of a drag nor the turn itself has to wait for a page to be built.
    fileprivate private(set) var preparedPage = 0
    /// Distance between two pages: the pager's width plus the gap.
    fileprivate var stride: CGFloat = 0

    @ObservationIgnored private var settleCount = 0

    init(date: Date = Date()) { self.date = date }

    /// Selects `newDate`, which is on another page, and slides there: later dates come in from the
    /// trailing side. `isDestination` tells whether a date is on the same page as `newDate`.
    ///
    /// A page still sliding away is never given other contents: the turn goes back to it if it is the
    /// destination, and otherwise to the first free place beyond it.
    func turn(to newDate: Date, isDestination: (Date) -> Bool) {
        settle { [self] in
            var pages = leaving
            pages[page] = date
            let destination = pages.first { isDestination($0.value) }?.key
                ?? (newDate > date ? (pages.keys.max() ?? page) + 1 : (pages.keys.min() ?? page) - 1)
            pages[destination] = nil
            // Enough to cover several quick taps; pages further away have left the screen.
            leaving = pages.filter { abs($0.key - destination) <= 6 }
            page = destination
            date = newDate
        }
    }

    fileprivate func drag(_ translation: CGFloat) {
        guard stride > 0 else { return }
        if !isSliding { isSliding = true }
        if preparedPage != page { preparedPage = page } // Caught before the last turn came to rest.
        settleCount += 1 // A settle that is still running must not remove the pages being dragged.
        let offset = max(-1, min(1, Double(translation / stride)))
        withAnimation(AppMotion.tracking) { position = Double(page) - offset }
    }

    fileprivate func settle(after change: () -> Void = {}) {
        settleCount += 1
        let current = settleCount
        withAnimation(AppMotion.page) {
            change()
            position = Double(page)
        }
        // By now the page has arrived. The animation's own completion comes about half a second later,
        // after movement too small to see, and the next swipe often starts before that.
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            guard current == settleCount else { return }
            // Only real changes: assigning an equal value would still update the pager.
            if isSliding { isSliding = false }
            if !leaving.isEmpty { leaving = [:] }
            if preparedPage != page { preparedPage = page }
        }
    }

    /// The page a lifted finger is heading for, as in a paging scroll view: past half way, or flicked.
    fileprivate func step(translation: CGFloat, velocity: CGFloat) -> Int {
        guard stride > 0 else { return 0 }
        let projected = translation + velocity * 0.2
        guard abs(projected) > stride / 2, (projected < 0) == (translation < 0) else { return 0 }
        return projected < 0 ? 1 : -1
    }
}

/// Shows one calendar period and slides to the next or previous one, following the finger.
/// With Reduce Motion on, periods cross-fade in place.
struct PeriodPager<PeriodID: Hashable, Version: Equatable & Sendable, Page: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The neighbours wait until the pager itself is on screen.
    @State private var hasAppeared = false
    let model: PeriodPagerModel
    /// Everything besides the date that pages are made from. A page is only built again when its date
    /// or this changes, so turning the page doesn't rebuild the ones that are already there.
    let version: Version
    /// Space between two pages, so a neighbour starts beyond the edge of the screen.
    var gap: CGFloat = 32
    /// The same value for every date that shows the same page.
    let periodID: (Date) -> PeriodID
    /// The date `step` periods away.
    let neighbour: (_ step: Int) -> Date
    @ViewBuilder let content: (_ date: Date) -> Page

    private struct Item: Identifiable {
        let id: Int
        let date: Date
    }

    /// Identifies a page's contents: a jump to a distant date replaces a neighbour that was prepared.
    private struct PageID: Hashable {
        let page: Int?
        let period: PeriodID
    }

    private var items: [Item] {
        var dates = model.leaving
        if hasAppeared, !reduceMotion, model.preparedPage == model.page {
            for step in [-1, 1] where dates[model.page + step] == nil { dates[model.page + step] = neighbour(step) }
        }
        dates[model.page] = model.date
        return dates.map { Item(id: $0.key, date: $0.value) }.sorted { $0.id < $1.id }
    }

    var body: some View {
        StripLayout {
            ForEach(items) { item in
                let isCurrent = item.id == model.page
                PeriodPage(date: item.date, version: version, content: content)
                    .equatable()
                    // Moves each page as one picture. Otherwise every text and dot on it gets a new
                    // position on every frame, which alone can take up a 120 Hz frame.
                    .geometryGroup()
                    .compositingGroup()
                    // Sliding pages keep their place on the strip for as long as they exist; only
                    // the cross-fade replaces the page in place.
                    .id(PageID(page: reduceMotion ? nil : item.id, period: periodID(item.date)))
                    .transition(reduceMotion ? .opacity : .identity)
                    .offset(x: CGFloat(item.id) * model.stride)
                    .allowsHitTesting(isCurrent)
                    .accessibilityHidden(!isCurrent)
                    .layoutValue(key: SetsStripHeight.self, value: isCurrent || model.isSliding || model.leaving[item.id] != nil)
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(StripOffset(model: model))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { model.stride = $0 + gap }
        .task { hasAppeared = true }
    }
}

private struct PeriodPage<Version: Equatable & Sendable, Content: View>: View, Equatable {
    let date: Date
    let version: Version
    let content: (Date) -> Content

    var body: some View { content(date) }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.date == rhs.date && lhs.version == rhs.version
    }
}

private struct SetsStripHeight: LayoutValueKey {
    static let defaultValue = true
}

/// Puts all pages in the same place, at the pager's width. Prepared neighbours don't count towards the
/// height, so a longer week next door leaves no empty space under this one.
private struct StripLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let sizes = subviews.filter { $0[SetsStripHeight.self] }.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        return CGSize(width: proposal.width ?? sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

private struct StripOffset: ViewModifier {
    let model: PeriodPagerModel

    func body(content: Content) -> some View {
        content.modifier(AnimatedStripOffset(position: model.position, stride: model.stride))
    }
}

/// Sets the strip's offset frame by frame. With a plain animated `offset`, each text and dot animates
/// its own position, so a page added during a turn appears at its destination, on top of the others.
@Animatable
private struct AnimatedStripOffset: ViewModifier {
    var position: Double
    @AnimatableIgnored var stride: CGFloat

    func body(content: Content) -> some View {
        content.offset(x: -CGFloat(position) * stride)
    }
}

/// A horizontal drag that drives a `PeriodPager`, for the view that should react to it. It only begins
/// when the finger moves sideways, so scrolling vertically from the same place never turns the page.
struct PeriodPanGesture: UIGestureRecognizerRepresentable {
    let model: PeriodPagerModel
    /// Off with Reduce Motion: the page then changes when the finger lifts, without following it.
    var followsFinger = true
    let onTurn: (_ step: Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            if followsFinger { model.drag(translation) }
        case .ended:
            let step = model.step(translation: translation, velocity: recognizer.velocity(in: recognizer.view).x)
            if step == 0 { model.settle() } else { onTurn(step) }
        case .cancelled, .failed:
            model.settle()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            // Translation first: a slow drag can begin with no measurable velocity.
            let translation = pan.translation(in: pan.view), velocity = pan.velocity(in: pan.view)
            return translation == .zero
                ? abs(velocity.x) > abs(velocity.y)
                : abs(translation.x) > abs(translation.y)
        }
    }
}
