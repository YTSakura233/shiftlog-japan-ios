import Foundation

/// A shift read from a schedule screenshot, for the user to check before anything is saved.
struct ScheduleDraft: Identifiable, Equatable, Sendable {
    let id = UUID()
    var start: Date
    var end: Date
    /// The text it came from, shown so the user can spot a misread.
    var sourceLine: String

    static func == (lhs: ScheduleDraft, rhs: ScheduleDraft) -> Bool {
        lhs.start == rhs.start && lhs.end == rhs.end && lhs.sourceLine == rhs.sourceLine
    }
}

/// Reads dates and time ranges out of recognised text from a work schedule (シフト表). Handles the
/// usual ways shops write them:
///
/// - dates: `12/5`, `12月5日`, `12월 5일`, `12.5`, `2026/12/5`, `2026년 12월 5일`, or just
///   `5日` / `5일` / `5(金)` / `5(금)` for the shown month;
/// - times: `18:00-22:00`, `18:00〜22:00`, `18時-22時`, `18시-22시`, `9:30~14`, full-width digits
///   included.
///
/// A row with a date and a time range is one shift. A date on its own row applies to the time
/// ranges on the rows below it (tables where the date is a header). A time that ends before it
/// starts ends the next day. Only dates near `reference` are used to pick the year.
enum ScheduleTextParser {
    static func parse(_ lines: [String], reference: Date, calendar: Calendar = .current) -> [ScheduleDraft] {
        var drafts: [ScheduleDraft] = []
        var currentDay: Date?
        let referenceMonth = calendar.component(.month, from: reference)
        let referenceYear = calendar.component(.year, from: reference)
        for raw in lines {
            let line = normalize(raw)
            let day = date(in: line, referenceYear: referenceYear, referenceMonth: referenceMonth, calendar: calendar)
            if let day { currentDay = day }
            guard let range = timeRange(in: line), let base = day ?? currentDay,
                  let start = calendar.date(bySettingHour: range.startHour, minute: range.startMinute, second: 0, of: base),
                  let endSameDay = calendar.date(bySettingHour: range.endHour % 24, minute: range.endMinute, second: 0, of: base) else { continue }
            var end = ShiftDateLinker.normalizedEnd(start: start, end: endSameDay, calendar: calendar)
            if range.endHour >= 24 { end = calendar.date(byAdding: .day, value: 1, to: endSameDay) ?? end }
            guard end.timeIntervalSince(start) <= 24 * 3_600 else { continue }
            drafts.append(ScheduleDraft(start: start, end: end, sourceLine: raw.trimmingCharacters(in: .whitespaces)))
        }
        // The same shift read twice (for example a header and a cell) is kept once.
        var seen = Set<String>()
        return drafts.filter { seen.insert("\($0.start.timeIntervalSince1970)-\($0.end.timeIntervalSince1970)").inserted }
    }

    /// Half-width digits and punctuation, so one set of patterns covers full-width text.
    static func normalize(_ text: String) -> String {
        // Only full-width ASCII (digits, letters, punctuation) and the ideographic space; katakana
        // stays as it is so labels such as 給与 or シフト still match.
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF01...0xFF5E: scalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            case 0x3000: scalars.append(" ")
            default: scalars.append(scalar)
            }
        }
        var result = String(scalars)
        for (from, to) in [("〜", "~"), ("～", "~"), ("ー", "-"), ("－", "-"), ("—", "-"), ("–", "-"), ("：", ":")] {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result
    }

    struct TimeRange: Equatable {
        let startHour: Int, startMinute: Int, endHour: Int, endMinute: Int
    }

    static func timeRange(in line: String) -> TimeRange? {
        // "翌" / "익일" marks an end time on the next day ("22時-翌5時", "22시-익일 5시").
        let pattern = #"(\d{1,2})(?:[:時시]\s*(\d{2})?)?\s*[分분]?\s*[-~]\s*(?:翌|익일)?\s*(\d{1,2})(?:[:時시]\s*(\d{2})?)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        for match in regex.matches(in: line, range: range) {
            func group(_ index: Int) -> Int? {
                guard let r = Range(match.range(at: index), in: line) else { return nil }
                return Int(line[r])
            }
            // A bare "5-6" is far more likely a date range or a count than a shift, so at least
            // one side must carry minutes or 時.
            let text = Range(match.range, in: line).map { String(line[$0]) } ?? ""
            guard text.contains(":") || text.contains("時") || text.contains("시"),
                  let startHour = group(1), let endHour = group(3),
                  (0...29).contains(startHour), (0...30).contains(endHour) else { continue }
            let startMinute = group(2) ?? 0, endMinute = group(4) ?? 0
            guard startMinute < 60, endMinute < 60 else { continue }
            return TimeRange(startHour: startHour, startMinute: startMinute, endHour: endHour, endMinute: endMinute)
        }
        return nil
    }

    static func date(in line: String, referenceYear: Int, referenceMonth: Int, calendar: Calendar) -> Date? {
        // Remove time ranges first so "18:00-22:00" isn't read as a date.
        let withoutTimes = line.replacingOccurrences(of: #"\d{1,2}[:時시]\s*\d{0,2}"#, with: " ", options: .regularExpression)
        let patterns: [(String, (NSTextCheckingResult, String) -> DateComponents?)] = [
            (#"(\d{4})\s*[/\-.年년]\s*(\d{1,2})\s*[/\-.月월]\s*(\d{1,2})"#, { m, s in comps(m, s, year: 1, month: 2, day: 3) }),
            (#"(\d{1,2})\s*[月월]\s*(\d{1,2})\s*[日일]?"#, { m, s in comps(m, s, year: nil, month: 1, day: 2) }),
            (#"(?<![\d.])(\d{1,2})[/.](\d{1,2})(?![\d])"#, { m, s in comps(m, s, year: nil, month: 1, day: 2) }),
            (#"(?<![\d/月월])(\d{1,2})\s*(?:日|일|\((?:月|火|水|木|金|土|日|一|二|三|四|五|六|월|화|수|목|금|토|일)\))"#, { m, s in comps(m, s, year: nil, month: nil, day: 1) })
        ]
        let range = NSRange(withoutTimes.startIndex..<withoutTimes.endIndex, in: withoutTimes)
        for (pattern, extract) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: withoutTimes, range: range),
                  var parts = extract(match, withoutTimes) else { continue }
            parts.month = parts.month ?? referenceMonth
            guard let month = parts.month, (1...12).contains(month), let day = parts.day, (1...31).contains(day) else { continue }
            if parts.year == nil {
                // The year that puts the date closest to the reference month (a December schedule
                // read in January belongs to the year before).
                let delta = month - referenceMonth
                parts.year = delta > 6 ? referenceYear - 1 : (delta < -6 ? referenceYear + 1 : referenceYear)
            }
            guard let date = calendar.date(from: DateComponents(year: parts.year, month: month, day: day)),
                  calendar.component(.day, from: date) == day else { continue }
            return date
        }
        return nil
    }

    private static func comps(_ match: NSTextCheckingResult, _ text: String, year: Int?, month: Int?, day: Int) -> DateComponents? {
        func value(_ index: Int?) -> Int? {
            guard let index, let r = Range(match.range(at: index), in: text) else { return nil }
            return Int(text[r])
        }
        guard let dayValue = value(day) else { return nil }
        return DateComponents(year: value(year), month: value(month), day: dayValue)
    }
}

/// Fills payment fields from a payslip's recognised text (給与明細), for the user to check.
enum PayslipFieldMapper {
    struct Fields: Equatable {
        var gross: Decimal?
        var incomeTax: Decimal?
        var employmentInsurance: Decimal?
        var healthInsurance: Decimal?
        var pension: Decimal?
        var residentTax: Decimal?
        var housingFund: Decimal?
        var received: Decimal?

        var isEmpty: Bool { self == Fields() }
    }

    /// Labels as payslips print them, Japanese (給与明細), simplified Chinese (工资条) and Korean
    /// (급여명세서), with the common variations. They don't collide: a Chinese 个人所得税 line also
    /// contains 所得税, which maps to the same field. Korean 지방소득세 contains 소득세, so lines
    /// with it are skipped when looking for income tax.
    private static var labels: [(WritableKeyPath<Fields, Decimal?>, [String])] { [
        (\.gross, ["総支給額", "支給合計", "総支給", "支給額合計", "総支給金額", "应发工资", "应发合计", "应发金额", "应发", "税前工资", "지급합계", "지급총액", "총지급액", "급여총액", "세전급여"]),
        (\.incomeTax, ["所得税", "源泉所得税", "个税", "代扣个税", "근로소득세", "소득세"]),
        (\.employmentInsurance, ["雇用保険料", "雇用保険", "失业保险", "고용보험"]),
        (\.healthInsurance, ["健康保険料", "健康保険", "健保", "医疗保险", "医保", "건강보험"]),
        (\.pension, ["厚生年金保険料", "厚生年金", "厚年", "养老保险", "국민연금"]),
        (\.residentTax, ["住民税", "市県民税", "特別徴収", "지방소득세", "주민세"]),
        (\.housingFund, ["住房公积金", "公积金"]),
        (\.received, ["差引支給額", "差引支給", "振込支給額", "振込額", "手取り", "現金支給額", "实发工资", "实发金额", "实发合计", "实发", "税后工资", "실지급액", "차인지급액", "실수령액", "공제후지급액"])
    ] }

    /// Lines that contain a label but belong to another field.
    private static func excluded(_ line: String, for keyPath: WritableKeyPath<Fields, Decimal?>) -> Bool {
        keyPath == \.incomeTax && line.contains("지방소득세") && !line.replacingOccurrences(of: "지방소득세", with: "").contains("소득세")
    }

    static func map(_ text: String) -> Fields {
        let lines = text.components(separatedBy: .newlines).map(ScheduleTextParser.normalize)
        var fields = Fields()
        for (keyPath, names) in labels where fields[keyPath: keyPath] == nil {
            for (index, line) in lines.enumerated() where !excluded(line, for: keyPath) {
                guard let name = names.first(where: { line.contains($0) }) else { continue }
                // The amount is usually after the label on the same row, otherwise on the next row
                // (a label row above an amount row).
                let afterLabel = line.components(separatedBy: name).dropFirst().joined(separator: name)
                if let amount = amount(in: afterLabel) ?? (index + 1 < lines.count ? amount(in: lines[index + 1]) : nil) {
                    fields[keyPath: keyPath] = amount
                    break
                }
            }
        }
        return fields
    }

    /// The first amount in a piece of text: "12,345", "¥12,345", "12,345円", "3,456.78元", "₩12,345", "12,345원".
    static func amount(in text: String) -> Decimal? {
        guard let regex = try? NSRegularExpression(pattern: #"[¥￥₩]?\s*((?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{1,2})?)\s*[円元원]?"#) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return Decimal(string: text[r].replacingOccurrences(of: ",", with: ""))
    }
}
