import Foundation

enum ShiftDateLinker {
    static func defaultRange(
        for day: Date,
        startHour: Int = 9,
        startMinute: Int = 0,
        endHour: Int = 17,
        endMinute: Int = 0,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date) {
        let start = calendar.date(bySettingHour: startHour, minute: startMinute, second: 0, of: day) ?? day
        let sameDayEnd = calendar.date(bySettingHour: endHour, minute: endMinute, second: 0, of: day)
            ?? start.addingTimeInterval(8 * 3_600)
        let end = sameDayEnd <= start
            ? calendar.date(byAdding: .day, value: 1, to: sameDayEnd) ?? sameDayEnd
            : sameDayEnd
        return (start, end)
    }

    static func replacingDay(of value: Date, with day: Date, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: value)
        var components = calendar.dateComponents([.era, .year, .month, .day], from: day)
        components.hour = time.hour
        components.minute = time.minute
        components.second = time.second
        components.nanosecond = time.nanosecond
        return calendar.date(from: components) ?? value
    }

    static func afterStartChange(start: Date, end: Date, crossDayEnabled: Bool, calendar: Calendar = .current) -> (start: Date, end: Date) {
        guard !crossDayEnabled else { return (start, end) }
        return (start, replacingDay(of: end, with: start, calendar: calendar))
    }

    static func afterEndChange(start: Date, end: Date, crossDayEnabled: Bool, calendar: Calendar = .current) -> (start: Date, end: Date) {
        guard !crossDayEnabled else { return (start, end) }
        return (replacingDay(of: start, with: end, calendar: calendar), end)
    }

    static func disablingCrossDay(start: Date, end: Date, calendar: Calendar = .current) -> (start: Date, end: Date) {
        (start, replacingDay(of: end, with: start, calendar: calendar))
    }

    /// Replaces the clock time of `date`, keeping its day and zeroing seconds.
    static func settingTime(hour: Int, minute: Int, of date: Date, calendar: Calendar = .current) -> Date {
        var components = calendar.dateComponents([.era, .year, .month, .day], from: date)
        components.hour = min(max(hour, 0), 23)
        components.minute = min(max(minute, 0), 59)
        components.second = 0
        components.nanosecond = 0
        return calendar.date(from: components) ?? date
    }

    /// Places a clock time on the first day inside `range` where it occurs, clamping to the range
    /// when the time is not inside it at all. Used for break times inside an overnight shift.
    static func time(hour: Int, minute: Int, within range: ClosedRange<Date>, calendar: Calendar = .current) -> Date {
        var candidate = settingTime(hour: hour, minute: minute, of: range.lowerBound, calendar: calendar)
        if candidate < range.lowerBound {
            candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return min(max(candidate, range.lowerBound), range.upperBound)
    }

    static func promoteEndToNextDay(start: Date, end: Date, calendar: Calendar = .current) -> Date {
        let sameDayEnd = replacingDay(of: end, with: start, calendar: calendar)
        return calendar.date(byAdding: .day, value: 1, to: sameDayEnd) ?? sameDayEnd
    }
}
