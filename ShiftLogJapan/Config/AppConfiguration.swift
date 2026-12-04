import Foundation

enum AppConfiguration {
    static let defaultCurrencyCode = "JPY"
    static let calendarTitle = "勤记"
    static let legacyCalendarTitles: Set<String> = ["ShiftLog"]
    /// Shared container for the widget snapshot. Must match both entitlements files and
    /// `ShiftLogWidgetConstants`. Free (personal team) signing supports it too. Set it to nil only
    /// if signing can't provide the group: the app still works and the widget says it can't sync.
    static let appGroupIdentifier: String? = "group.io.github.ytsakura233.qinji"
    static let githubURL = URL(string: "https://github.com/YTSakura233/shiftlog-japan-ios")!
    static let websiteURL = URL(string: "https://ytsakura233.github.io/shiftlog-japan-ios/")!

    static func recognizesCalendarTitle(_ title: String) -> Bool {
        title == calendarTitle || legacyCalendarTitles.contains(title)
    }
}
