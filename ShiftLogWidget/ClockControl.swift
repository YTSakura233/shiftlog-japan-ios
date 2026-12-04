import AppIntents
import SwiftUI
import WidgetKit

/// Control Center / Lock Screen / Action button control: opens 勤记 and clocks in, or clocks out
/// when a shift is already running. Opening the app is deliberate: the shifts live in the app's own
/// store, which the extension can't read without an App Group.
struct ClockControl: ControlWidget {
    static let kind = "io.github.ytsakura233.qinji.clock"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenURLIntent(AppLinks.clock)) {
                Label("control.clock.title", systemImage: "figure.walk")
            }
        }
        .displayName("control.clock.title")
        .description("control.clock.description")
    }
}
