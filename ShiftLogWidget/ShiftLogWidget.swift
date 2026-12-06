import SwiftUI
import WidgetKit

private enum ShiftLogWidgetConstants {
    /// Must match `AppConfiguration.appGroupIdentifier`; nil means the widget shows "can't sync".
    static let appGroupIdentifier: String? = "group.io.github.ytsakura233.qinji"
    static let storageKey = "shiftlog.widget.snapshot.v1"
    static let kind = "ShiftLogSummaryWidget"
}

private struct WidgetShift: Codable, Equatable {
    let jobName: String
    let start: Date
    let end: Date
    let colorHex: String
    let effectiveMinutes: Int
}

private struct WidgetWeekTotal: Codable, Equatable {
    let start: Date
    let end: Date
    let minutes: Int
    let shiftCount: Int
}

private struct WidgetDayTotal: Codable, Equatable {
    let start: Date
    let end: Date
    let minutes: Int
}

private struct WidgetSnapshot: Codable, Equatable {
    let generatedAt: Date
    let localeCode: String
    let scheduledShifts: [WidgetShift]
    /// Precomputed by the app with the user's week start day; absent in older snapshots.
    let weeklyTotals: [WidgetWeekTotal]?
    /// Days inside a vacation period, where the app shows rolling seven-day hours instead.
    let vacationDays: [WidgetDayTotal]?
}

private struct ShiftLogEntry: TimelineEntry {
    let date: Date
    let localeCode: String
    let nextShift: WidgetShift?
    let weeklyMinutes: Int
    let weeklyShiftCount: Int
    /// The hours are the rolling seven days of a vacation period, not the calendar week.
    var isVacationWindow = false
    var sync: WidgetSync = .ready

    static let placeholder = ShiftLogEntry(
        date: Date(),
        localeCode: "zh-Hans",
        nextShift: WidgetShift(
            jobName: "便利店",
            start: Date().addingTimeInterval(3_600),
            end: Date().addingTimeInterval(5 * 3_600),
            colorHex: "5B7DB1",
            effectiveMinutes: 240
        ),
        weeklyMinutes: 960,
        weeklyShiftCount: 4
    )
}

/// Whether the widget has the app's data. Without it the widget says so instead of showing
/// "No shift / 0h", which looked like the app's data was missing.
private enum WidgetSync {
    case ready
    /// The app hasn't written a snapshot yet (fresh install): opening the app fixes it.
    case notSynced
    /// No App Group in this build, so the widget can never read the app's data.
    case unavailable
}

private struct ShiftLogProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftLogEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (ShiftLogEntry) -> Void) {
        completion(context.isPreview ? .placeholder : entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftLogEntry>) -> Void) {
        let now = Date()
        let snapshot = loadSnapshot()
        var dates = [now]
        dates.append(contentsOf: snapshot?.scheduledShifts
            .flatMap { [$0.start, $0.end] }
            .filter { $0 > now }
            .prefix(12) ?? [])
        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) {
            dates.append(tomorrow)
        }
        let entries = Array(Set(dates)).sorted().map { entry(at: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(6 * 3_600))))
    }

    private func entry(at date: Date, snapshot: WidgetSnapshot? = nil) -> ShiftLogEntry {
        let snapshot = snapshot ?? loadSnapshot()
        let shifts = snapshot?.scheduledShifts ?? []
        let next = shifts.first { $0.end > date }
        let weeklyMinutes: Int
        let weeklyShiftCount: Int
        if let total = snapshot?.weeklyTotals?.first(where: { $0.start <= date && date < $0.end }) {
            weeklyMinutes = total.minutes
            weeklyShiftCount = total.shiftCount
        } else {
            // Fallback for snapshots written before weekly totals existed.
            let week = Calendar.current.dateInterval(of: .weekOfYear, for: date)
            let weekly = shifts.filter { shift in
                guard let week else { return false }
                return shift.start < week.end && shift.end > week.start
            }
            weeklyMinutes = weekly.reduce(0) { $0 + $1.effectiveMinutes }
            weeklyShiftCount = weekly.count
        }
        let vacationDay = snapshot?.vacationDays?.first { $0.start <= date && date < $0.end }
        return ShiftLogEntry(
            date: date,
            // Without a snapshot the app language is unknown: follow the phone's language.
            localeCode: snapshot?.localeCode ?? Locale.preferredLanguages.first ?? "en",
            nextShift: next,
            weeklyMinutes: vacationDay?.minutes ?? weeklyMinutes,
            weeklyShiftCount: weeklyShiftCount,
            isVacationWindow: vacationDay != nil,
            sync: snapshot != nil ? .ready : (ShiftLogWidgetConstants.appGroupIdentifier == nil ? .unavailable : .notSynced)
        )
    }

    private func loadSnapshot() -> WidgetSnapshot? {
        guard let group = ShiftLogWidgetConstants.appGroupIdentifier,
              let defaults = UserDefaults(suiteName: group),
              let data = defaults.data(forKey: ShiftLogWidgetConstants.storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}

private struct WidgetCopy {
    let localeCode: String

    private var language: String {
        let code = localeCode.lowercased()
        if code.hasPrefix("zh-hant") || code.hasPrefix("zh-tw") || code.hasPrefix("zh-hk") { return "zh-Hant" }
        if code.hasPrefix("zh") { return "zh-Hans" }
        if code.hasPrefix("ja") { return "ja" }
        if code.hasPrefix("ko") { return "ko" }
        return "en"
    }

    var nextShift: String { value(zhHans: "下一班", zhHant: "下一班", ja: "次のシフト", ko: "다음 근무", en: "Next shift") }
    var noShift: String { value(zhHans: "暂无安排", zhHant: "暫無安排", ja: "予定なし", ko: "예정 없음", en: "No shift") }
    var thisWeek: String { value(zhHans: "本周", zhHant: "本週", ja: "今週", ko: "이번 주", en: "This week") }
    var vacationWindow: String { value(zhHans: "休假·近7天", zhHant: "休假·近7天", ja: "長期休暇・7日間", ko: "방학·최근 7일", en: "Vacation · 7 days") }
    var shifts: String { value(zhHans: "个班次", zhHant: "個班次", ja: "件", ko: "건", en: "shifts") }
    var openApp: String { value(zhHans: "打开 App 添加班次", zhHant: "打開 App 新增班次", ja: "Appでシフトを追加", ko: "앱에서 근무 추가", en: "Add a shift in the app") }
    var notSynced: String { value(zhHans: "尚未同步", zhHant: "尚未同步", ja: "未同期", ko: "동기화 전", en: "Not synced") }
    var openToSync: String { value(zhHans: "打开勤记即可同步", zhHant: "打開勤記即可同步", ja: "勤記を開くと同期します", ko: "앱을 열면 동기화됩니다", en: "Open the app to sync") }
    var unavailable: String { value(zhHans: "暂时无法同步", zhHant: "暫時無法同步", ja: "同期できません", ko: "동기화할 수 없음", en: "Can't sync yet") }
    var unavailableDetail: String { value(zhHans: "此测试版未开启小组件数据共享", zhHant: "此測試版未開啟小工具資料共享", ja: "このテスト版はウィジェットとのデータ共有がオフです", ko: "이 테스트 빌드는 위젯과 데이터를 공유하지 않습니다", en: "Data sharing with widgets is off in this test build") }

    private func value(zhHans: String, zhHant: String, ja: String, ko: String, en: String) -> String {
        switch language {
        case "zh-Hans": zhHans
        case "zh-Hant": zhHant
        case "ja": ja
        case "ko": ko
        default: en
        }
    }
}

private struct ShiftLogWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShiftLogEntry

    private var copy: WidgetCopy { WidgetCopy(localeCode: entry.localeCode) }

    /// Title and hint when there's no next shift to show.
    private var emptyTitle: String {
        switch entry.sync {
        case .ready: copy.noShift
        case .notSynced: copy.notSynced
        case .unavailable: copy.unavailable
        }
    }

    private var emptyDetail: String {
        switch entry.sync {
        case .ready: copy.openApp
        case .notSynced: copy.openToSync
        case .unavailable: copy.unavailableDetail
        }
    }

    /// Hours aren't known without the app's data: show a dash rather than "0h".
    private var weeklyHoursText: String { entry.sync == .ready ? duration(entry.weeklyMinutes) : "—" }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                accessoryInline
            case .accessoryCircular:
                accessoryCircular
            case .accessoryRectangular:
                accessoryRectangular
            case .systemMedium:
                homeMedium
            default:
                homeSmall
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(hex: entry.nextShift?.colorHex ?? "315C8C").opacity(0.22), Color(.systemBackground)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var accessoryInline: some View {
        Label {
            if let shift = entry.nextShift {
                Text("\(shift.jobName) \(shift.start, style: .time)")
            } else {
                Text(emptyTitle)
            }
        } icon: {
            Image(systemName: "calendar.badge.clock")
        }
        .privacySensitive()
    }

    private var accessoryCircular: some View {
        VStack(spacing: 1) {
            Image(systemName: "calendar.badge.clock")
            if let shift = entry.nextShift {
                Text(shift.start, style: .time).font(.caption2.bold()).minimumScaleFactor(0.65)
            } else {
                Text("--").font(.caption.bold())
            }
        }
    }

    private var accessoryRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(copy.nextShift).font(.caption2).foregroundStyle(.secondary)
            if let shift = entry.nextShift {
                Text(shift.jobName).font(.headline).lineLimit(1).privacySensitive()
                Text(shift.start...shift.end).font(.caption2).privacySensitive()
            } else {
                Text(emptyTitle).font(.headline)
            }
        }
    }

    private var homeSmall: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(copy.nextShift, systemImage: "calendar.badge.clock")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if let shift = entry.nextShift {
                Text(shift.jobName).font(.headline).lineLimit(2).privacySensitive()
                Text(shift.start, format: .dateTime.weekday(.abbreviated).hour().minute())
                    .font(.title3.bold())
                    .privacySensitive()
                Text(shift.start...shift.end).font(.caption2).foregroundStyle(.secondary).privacySensitive()
            } else {
                Text(emptyTitle).font(.title3.bold()).minimumScaleFactor(0.8)
                Text(emptyDetail).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            Spacer(minLength: 0)
            Text("\(entry.isVacationWindow ? copy.vacationWindow : copy.thisWeek) · \(weeklyHoursText)")
                .font(.caption.weight(.medium))
                .privacySensitive()
        }
    }

    private var homeMedium: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                Label(copy.nextShift, systemImage: "calendar.badge.clock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let shift = entry.nextShift {
                    Text(shift.jobName).font(.title3.bold()).lineLimit(2).privacySensitive()
                    Text(shift.start, format: .dateTime.weekday(.wide).month().day())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(shift.start...shift.end).font(.headline).privacySensitive()
                } else {
                    Text(emptyTitle).font(.title3.bold()).minimumScaleFactor(0.8)
                    Text(emptyDetail).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                Text(entry.isVacationWindow ? copy.vacationWindow : copy.thisWeek).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(weeklyHoursText).font(.title2.bold().monospacedDigit()).privacySensitive()
                if entry.sync == .ready {
                    Text("\(entry.weeklyShiftCount) \(copy.shifts)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .privacySensitive()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func duration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
    }
}

struct ShiftLogSummaryWidget: Widget {
    let kind = ShiftLogWidgetConstants.kind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ShiftLogProvider()) { entry in
            ShiftLogWidgetView(entry: entry)
        }
        .configurationDisplayName(LocalizedStringKey("widget.displayName"))
        .description(LocalizedStringKey("widget.description"))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct ShiftLogWidgets: WidgetBundle {
    var body: some Widget {
        ShiftLogSummaryWidget()
        ShiftLiveActivity()
        ClockControl()
    }
}

private extension Color {
    init(hex: String) {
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
