import Foundation

enum AppConfiguration {
    static let defaultCurrencyCode = "JPY"
    static let calendarTitle = "勤记"
    static let legacyCalendarTitles: Set<String> = ["ShiftLog"]
    /// Shared container for the widget. Left empty until the Apple Developer account is registered:
    /// then set it to "group.io.github.ytsakura233.qinji", add the same group to both entitlements
    /// files and to `ShiftLogWidgetConstants`. Without it the app works normally and the widget
    /// shows its placeholder.
    static let appGroupIdentifier: String? = nil
    static let githubURL = URL(string: "https://github.com/YTSakura233/shiftlog-japan-ios")!
    static let websiteURL = URL(string: "https://ytsakura233.github.io/shiftlog-japan-ios/")!

    static func recognizesCalendarTitle(_ title: String) -> Bool {
        title == calendarTitle || legacyCalendarTitles.contains(title)
    }
}
