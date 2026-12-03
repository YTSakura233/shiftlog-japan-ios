import Foundation

/// Links into the app itself (never to the network). Used by the Control Center button, which
/// opens the app to clock in or out because the widget extension can't reach the app's data.
enum AppLinks {
    static let scheme = "io.github.ytsakura233.qinji"
    static let clockHost = "clock"
    static let clock = URL(string: "\(scheme)://\(clockHost)")!

    static func isClock(_ url: URL) -> Bool {
        url.scheme == scheme && url.host == clockHost
    }
}
