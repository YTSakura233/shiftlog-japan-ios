import ActivityKit
import SwiftUI
import WidgetKit

/// The clocked-in shift on the Lock Screen and in the Dynamic Island: the job and how long the
/// shift has been going, counting up on its own without the app running.
struct ShiftLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftActivityAttributes.self) { context in
            lockScreen(context)
                .padding(16)
                .activityBackgroundTint(Color(activityHex: context.attributes.colorHex).opacity(0.18))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(context.attributes.jobName).lineLimit(1)
                    } icon: {
                        Circle().fill(Color(activityHex: context.attributes.colorHex)).frame(width: 10, height: 10)
                    }
                    .font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    elapsed(context.state).font(.title3.monospacedDigit().bold())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let end = context.state.plannedEnd {
                        Text(String(format: String(localized: "activity.plannedEnd"), end.formatted(date: .omitted, time: .shortened)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Circle().fill(Color(activityHex: context.attributes.colorHex)).frame(width: 10, height: 10)
            } compactTrailing: {
                elapsed(context.state).monospacedDigit().frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "clock.fill").foregroundStyle(Color(activityHex: context.attributes.colorHex))
            }
        }
    }

    private func lockScreen(_ context: ActivityViewContext<ShiftActivityAttributes>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(activityHex: context.attributes.colorHex))
                .frame(width: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text("activity.onShift").font(.caption).foregroundStyle(.secondary)
                Text(context.attributes.jobName).font(.headline).lineLimit(1)
                if let end = context.state.plannedEnd {
                    Text(String(format: String(localized: "activity.plannedEnd"), end.formatted(date: .omitted, time: .shortened)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            elapsed(context.state).font(.title2.monospacedDigit().bold())
        }
        .accessibilityElement(children: .combine)
    }

    private func elapsed(_ state: ShiftActivityAttributes.ContentState) -> Text {
        Text(timerInterval: state.clockedInAt...Date.distantFuture, countsDown: false)
    }
}

private extension Color {
    init(activityHex hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted), radix: 16) ?? 0x315C8C
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255,
            opacity: 1
        )
    }
}
