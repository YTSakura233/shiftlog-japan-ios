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
    static let supportEmail = "jionglian5566@gmail.com"
    /// Opens the Mail app only; nothing is sent until the person sends it.
    static let supportMailURL = URL(string: "mailto:\(supportEmail)?subject=%E5%8B%A4%E8%AE%B0%20support")!

    static func recognizesCalendarTitle(_ title: String) -> Bool {
        title == calendarTitle || legacyCalendarTitles.contains(title)
    }
}
