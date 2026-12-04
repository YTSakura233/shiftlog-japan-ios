import Foundation
import ActivityKit

/// The Live Activity shown while clocked in: on the Lock Screen, in the Dynamic Island, and on the
/// iPhone Duo's outer screen. Compiled into both the app (which starts and ends it) and the widget
/// extension (which draws it), so the two always agree on its shape.
struct ShiftActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the user clocked in; the elapsed time counts up from here.
        var clockedInAt: Date
        /// When the shift is planned to end, if there's a plan.
        var plannedEnd: Date?
    }

    var shiftID: String
    var jobName: String
    var colorHex: String
}
