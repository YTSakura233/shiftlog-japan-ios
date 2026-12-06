import Foundation

/// A place with its own minimum wage: a Japanese prefecture, a Chinese province (or a city such as
/// Shenzhen that sets its own rate), or the whole of Korea, which has one national rate.
struct PrefectureInfo: Identifiable, Hashable {
    let code: String
    /// The name in the region's own language (Japanese for Japan, simplified Chinese for China,
    /// Korean for Korea).
    let japaneseName: String
    let englishName: String
    var region: AppRegion = .japan
    var id: String { code }

    var localName: String { japaneseName }

    func localizedName(locale: Locale) -> String {
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        if locale.language.languageCode?.identifier == "en" { return englishName }
        if region == .korea, locale.language.languageCode?.identifier != "ko" {
            // The national rate has a name in every language rather than a Korean place name.
            return AppLocalization.string("minimumWage.kr.nationwide", defaultValue: englishName, locale: locale)
        }
        if region == .chinaMainland, identifier.hasPrefix("zh-hant") || identifier.hasPrefix("zh-tw") || identifier.hasPrefix("zh-hk") {
            return japaneseName.applyingTransform(StringTransform(rawValue: "Hans-Hant"), reverse: false) ?? japaneseName
        }
        return japaneseName
    }
}

struct MinimumWageRecordValue: Equatable {
    let prefectureCode: String
    /// Band (档) within the place, 1 for the highest; Japan has a single band.
    var tier: Int = 1
    let hourlyAmount: Decimal
    /// The monthly standard for full-time work, where the source gives one (China).
    var monthlyAmount: Decimal? = nil
    let effectiveFrom: Date
    let effectiveTo: Date?
    let sourceCheckedAt: Date

    init(prefectureCode: String, tier: Int = 1, hourlyAmount: Decimal, monthlyAmount: Decimal? = nil, effectiveFrom: Date, effectiveTo: Date?, sourceCheckedAt: Date) {
        self.prefectureCode = prefectureCode
        self.tier = tier
        self.hourlyAmount = hourlyAmount
        self.monthlyAmount = monthlyAmount
        self.effectiveFrom = effectiveFrom
        self.effectiveTo = effectiveTo
        self.sourceCheckedAt = sourceCheckedAt
    }
}

enum MinimumWageAssessment: Equatable {
    case missingPrefecture
    case unavailable
    case stale(MinimumWageRecordValue)
    case below(MinimumWageRecordValue)
    case compliant(MinimumWageRecordValue)
}

struct MinimumWageCatalog {
    static let prefectures: [PrefectureInfo] = [
        .init(code: "JP-01", japaneseName: "北海道", englishName: "Hokkaido"),
        .init(code: "JP-02", japaneseName: "青森県", englishName: "Aomori"),
        .init(code: "JP-03", japaneseName: "岩手県", englishName: "Iwate"),
        .init(code: "JP-04", japaneseName: "宮城県", englishName: "Miyagi"),
        .init(code: "JP-05", japaneseName: "秋田県", englishName: "Akita"),
        .init(code: "JP-06", japaneseName: "山形県", englishName: "Yamagata"),
        .init(code: "JP-07", japaneseName: "福島県", englishName: "Fukushima"),
        .init(code: "JP-08", japaneseName: "茨城県", englishName: "Ibaraki"),
        .init(code: "JP-09", japaneseName: "栃木県", englishName: "Tochigi"),
        .init(code: "JP-10", japaneseName: "群馬県", englishName: "Gunma"),
        .init(code: "JP-11", japaneseName: "埼玉県", englishName: "Saitama"),
        .init(code: "JP-12", japaneseName: "千葉県", englishName: "Chiba"),
        .init(code: "JP-13", japaneseName: "東京都", englishName: "Tokyo"),
        .init(code: "JP-14", japaneseName: "神奈川県", englishName: "Kanagawa"),
        .init(code: "JP-15", japaneseName: "新潟県", englishName: "Niigata"),
        .init(code: "JP-16", japaneseName: "富山県", englishName: "Toyama"),
        .init(code: "JP-17", japaneseName: "石川県", englishName: "Ishikawa"),
        .init(code: "JP-18", japaneseName: "福井県", englishName: "Fukui"),
        .init(code: "JP-19", japaneseName: "山梨県", englishName: "Yamanashi"),
        .init(code: "JP-20", japaneseName: "長野県", englishName: "Nagano"),
        .init(code: "JP-21", japaneseName: "岐阜県", englishName: "Gifu"),
        .init(code: "JP-22", japaneseName: "静岡県", englishName: "Shizuoka"),
        .init(code: "JP-23", japaneseName: "愛知県", englishName: "Aichi"),
        .init(code: "JP-24", japaneseName: "三重県", englishName: "Mie"),
        .init(code: "JP-25", japaneseName: "滋賀県", englishName: "Shiga"),
        .init(code: "JP-26", japaneseName: "京都府", englishName: "Kyoto"),
        .init(code: "JP-27", japaneseName: "大阪府", englishName: "Osaka"),
        .init(code: "JP-28", japaneseName: "兵庫県", englishName: "Hyogo"),
        .init(code: "JP-29", japaneseName: "奈良県", englishName: "Nara"),
        .init(code: "JP-30", japaneseName: "和歌山県", englishName: "Wakayama"),
        .init(code: "JP-31", japaneseName: "鳥取県", englishName: "Tottori"),
        .init(code: "JP-32", japaneseName: "島根県", englishName: "Shimane"),
        .init(code: "JP-33", japaneseName: "岡山県", englishName: "Okayama"),
        .init(code: "JP-34", japaneseName: "広島県", englishName: "Hiroshima"),
        .init(code: "JP-35", japaneseName: "山口県", englishName: "Yamaguchi"),
        .init(code: "JP-36", japaneseName: "徳島県", englishName: "Tokushima"),
        .init(code: "JP-37", japaneseName: "香川県", englishName: "Kagawa"),
        .init(code: "JP-38", japaneseName: "愛媛県", englishName: "Ehime"),
        .init(code: "JP-39", japaneseName: "高知県", englishName: "Kochi"),
        .init(code: "JP-40", japaneseName: "福岡県", englishName: "Fukuoka"),
        .init(code: "JP-41", japaneseName: "佐賀県", englishName: "Saga"),
        .init(code: "JP-42", japaneseName: "長崎県", englishName: "Nagasaki"),
        .init(code: "JP-43", japaneseName: "熊本県", englishName: "Kumamoto"),
        .init(code: "JP-44", japaneseName: "大分県", englishName: "Oita"),
        .init(code: "JP-45", japaneseName: "宮崎県", englishName: "Miyazaki"),
        .init(code: "JP-46", japaneseName: "鹿児島県", englishName: "Kagoshima"),
        .init(code: "JP-47", japaneseName: "沖縄県", englishName: "Okinawa")
    ]

    /// Mainland China's provinces, autonomous regions and municipalities, in the order of the
    /// Ministry of Human Resources and Social Security table, with Shenzhen listed after Guangdong
    /// because it sets its own rate. Codes follow ISO 3166-2:CN.
    static let chineseProvinces: [PrefectureInfo] = [
        ("CN-BJ", "北京市", "Beijing"), ("CN-TJ", "天津市", "Tianjin"), ("CN-HE", "河北省", "Hebei"),
        ("CN-SX", "山西省", "Shanxi"), ("CN-NM", "内蒙古自治区", "Inner Mongolia"), ("CN-LN", "辽宁省", "Liaoning"),
        ("CN-JL", "吉林省", "Jilin"), ("CN-HL", "黑龙江省", "Heilongjiang"), ("CN-SH", "上海市", "Shanghai"),
        ("CN-JS", "江苏省", "Jiangsu"), ("CN-ZJ", "浙江省", "Zhejiang"), ("CN-AH", "安徽省", "Anhui"),
        ("CN-FJ", "福建省", "Fujian"), ("CN-JX", "江西省", "Jiangxi"), ("CN-SD", "山东省", "Shandong"),
        ("CN-HA", "河南省", "Henan"), ("CN-HB", "湖北省", "Hubei"), ("CN-HN", "湖南省", "Hunan"),
        ("CN-GD", "广东省", "Guangdong"), ("CN-GD-SZ", "深圳市（广东）", "Shenzhen (Guangdong)"),
        ("CN-GX", "广西壮族自治区", "Guangxi"), ("CN-HI", "海南省", "Hainan"), ("CN-CQ", "重庆市", "Chongqing"),
        ("CN-SC", "四川省", "Sichuan"), ("CN-GZ", "贵州省", "Guizhou"), ("CN-YN", "云南省", "Yunnan"),
        ("CN-XZ", "西藏自治区", "Xizang (Tibet)"), ("CN-SN", "陕西省", "Shaanxi"), ("CN-GS", "甘肃省", "Gansu"),
        ("CN-QH", "青海省", "Qinghai"), ("CN-NX", "宁夏回族自治区", "Ningxia"), ("CN-XJ", "新疆维吾尔自治区", "Xinjiang")
    ].map { PrefectureInfo(code: $0.0, japaneseName: $0.1, englishName: $0.2, region: .chinaMainland) }

    /// Korea sets one minimum wage for the whole country (최저임금법), so it has a single entry.
    static let koreaNationwide = PrefectureInfo(code: "KR", japaneseName: "전국", englishName: "Nationwide", region: .korea)

    /// The places with a minimum wage in a region.
    static func subdivisions(for region: AppRegion) -> [PrefectureInfo] {
        switch region {
        case .japan: prefectures
        case .chinaMainland: chineseProvinces
        case .korea: [koreaNationwide]
        }
    }

    static func subdivision(code: String) -> PrefectureInfo? {
        guard !code.isEmpty else { return nil }
        return (prefectures + chineseProvinces + [koreaNationwide]).first { $0.code == code }
    }

    /// The place a job's minimum wage is checked against: the one saved with it, or the region's
    /// only one where there is nothing to choose (Korea).
    static func effectiveCode(_ code: String, region: AppRegion) -> String {
        guard code.isEmpty else { return code }
        let places = subdivisions(for: region)
        return places.count == 1 ? places[0].code : code
    }

    let records: [MinimumWageRecordValue]

    init(records: [MinimumWageRecordValue] = Self.bundledRecords) {
        self.records = records
    }

    /// The bands a place has, highest first (1 for Japan and single-band provinces).
    func tiers(prefectureCode: String, on date: Date = Date()) -> [MinimumWageRecordValue] {
        let current = records.filter { $0.prefectureCode == prefectureCode && $0.effectiveFrom <= date && ($0.effectiveTo == nil || date < $0.effectiveTo!) }
        let latestPerTier = Dictionary(grouping: current, by: \.tier).compactMap { $0.value.max { $0.effectiveFrom < $1.effectiveFrom } }
        return latestPerTier.sorted { $0.tier < $1.tier }
    }

    func record(prefectureCode: String, tier: Int = 1, on date: Date) -> MinimumWageRecordValue? {
        let bands = tiers(prefectureCode: prefectureCode, on: date)
        // A band the place doesn't have (the user picked band 3, then the province merged bands)
        // falls back to the lowest it does have, which never overstates the minimum.
        return bands.first { $0.tier == tier } ?? bands.last
    }

    func assess(prefectureCode: String, tier: Int = 1, hourlyAmount: Decimal, on date: Date, referenceDate: Date = Date()) -> MinimumWageAssessment {
        guard !prefectureCode.isEmpty else { return .missingPrefecture }
        guard let record = record(prefectureCode: prefectureCode, tier: tier, on: date) else { return .unavailable }
        if referenceDate > Calendar(identifier: .gregorian).date(byAdding: .day, value: 400, to: record.sourceCheckedAt)! {
            return .stale(record)
        }
        return hourlyAmount < record.hourlyAmount ? .below(record) : .compliant(record)
    }

    static let bundledRecords: [MinimumWageRecordValue] = japaneseRecords + chineseRecords + koreanRecords

    /// 최저임금위원회 / 고용노동부 고시 (each year's rate is announced by 5 August and applies from
    /// 1 January). Monthly figures are for 209 hours (40 hours a week plus the weekly holiday).
    /// 2027: 10,700 won, 고용노동부 고시 2026-08-05.
    static let koreanSourceCheckedAt = koreaDay("2026-12-06")

    private static let koreanRecords: [MinimumWageRecordValue] = {
        let values: [(String, Int, Int, String?)] = [
            ("2024-01-01", 9_860, 2_060_740, "2025-01-01"),
            ("2025-01-01", 10_030, 2_096_270, "2026-01-01"),
            ("2026-01-01", 10_320, 2_156_880, "2027-01-01"),
            ("2027-01-01", 10_700, 2_236_300, nil)
        ]
        return values.map { from, hourly, monthly, to in
            MinimumWageRecordValue(
                prefectureCode: koreaNationwide.code, hourlyAmount: Decimal(hourly), monthlyAmount: Decimal(monthly),
                effectiveFrom: koreaDay(from), effectiveTo: to.map(koreaDay), sourceCheckedAt: koreanSourceCheckedAt
            )
        }
    }()

    /// 人力资源社会保障部「全国各省、自治区、直辖市最低工资标准情况（截至2026年10月1日）」
    /// (published 2026-10-08). The table gives the standards in force on that date, not when each
    /// took effect, so the records have no start date. Hourly figures are the 小时最低工资标准
    /// that apply to part-time (非全日制) work; monthly figures are for full-time work.
    static let chineseSourceCheckedAt = chinaDay("2026-10-01")

    private static let chineseRecords: [MinimumWageRecordValue] = {
        // Monthly standards and hourly standards, band 1 first.
        let values: [(String, [Int], [String])] = [
            ("CN-BJ", [2540], ["27.7"]),
            ("CN-TJ", [2510], ["26.6"]),
            ("CN-HE", [2380, 2230, 2080], ["24", "22", "20"]),
            ("CN-SX", [2350, 2250, 2150], ["25.3", "24.2", "23.3"]),
            ("CN-NM", [2380, 2310, 2250], ["23.5", "22.8", "22.2"]),
            ("CN-LN", [2230, 2080, 1930], ["22", "20", "19"]),
            ("CN-JL", [2230, 2020, 1870], ["22", "20.5", "19"]),
            ("CN-HL", [2270, 2010, 1910], ["21", "18.8", "18.2"]),
            ("CN-SH", [2740], ["25"]),
            ("CN-JS", [2660, 2430, 2180], ["25", "23", "21"]),
            ("CN-ZJ", [2660, 2430, 2180], ["25", "23", "21"]),
            ("CN-AH", [2320, 2170, 2100, 2000], ["23", "22", "21", "20"]),
            ("CN-FJ", [2265, 2195, 2045, 1895], ["23.5", "23", "21.5", "20"]),
            ("CN-JX", [2240, 2090, 1950], ["22.4", "20.9", "19.5"]),
            ("CN-SD", [2400, 2210, 2020], ["24", "22", "20"]),
            ("CN-HA", [2350, 2150, 2000], ["23", "21.1", "19.6"]),
            ("CN-HB", [2400, 2130, 1970], ["24", "21.5", "20"]),
            ("CN-HN", [2200, 2000, 1800], ["22", "20", "18"]),
            ("CN-GD", [2680, 2300, 2040], ["25.4", "21.9", "20.2"]),
            ("CN-GD-SZ", [2700], ["25.4"]),
            ("CN-GX", [2200, 2040, 1870], ["22.4", "20.7", "19"]),
            ("CN-HI", [2250, 2070], ["20", "18.4"]),
            ("CN-CQ", [2330, 2200], ["23", "22"]),
            ("CN-SC", [2330, 2200], ["23", "22"]),
            ("CN-GZ", [2130, 1980, 1890], ["22.4", "20.8", "19.8"]),
            ("CN-YN", [2270, 2120, 1970], ["22", "21", "20"]),
            ("CN-XZ", [2360], ["23"]),
            ("CN-SN", [2376, 2250, 2140], ["23", "21.7", "20.7"]),
            ("CN-GS", [2200, 2130, 2080], ["22", "21.5", "21"]),
            ("CN-QH", [2080], ["20"]),
            ("CN-NX", [2235, 2080], ["22", "20"]),
            ("CN-XJ", [2270, 2080, 1930], ["22.7", "20.8", "19.3"])
        ]
        return values.flatMap { code, monthly, hourly in
            zip(monthly, hourly).enumerated().map { index, pair in
                MinimumWageRecordValue(
                    prefectureCode: code, tier: index + 1,
                    hourlyAmount: Decimal(string: pair.1)!, monthlyAmount: Decimal(pair.0),
                    effectiveFrom: .distantPast, effectiveTo: nil, sourceCheckedAt: chineseSourceCheckedAt
                )
            }
        }
    }()

    /// 厚生労働省「地域別最低賃金の全国一覧」. Each year's revision takes effect on a different day in
    /// each prefecture, so the previous year's amounts stay in the table: shifts before a
    /// prefecture's effective date are checked against the amount in force at the time.
    static let japaneseSourceCheckedAt = day("2026-12-05")

    private static let japaneseRecords: [MinimumWageRecordValue] = {
        // 令和7年度 (FY2025).
        let fy2025: [(String, Int, String)] = [
            ("JP-01", 1075, "2025-10-04"), ("JP-02", 1029, "2025-11-21"),
            ("JP-03", 1031, "2025-12-01"), ("JP-04", 1038, "2025-10-04"),
            ("JP-05", 1031, "2026-03-31"), ("JP-06", 1032, "2025-12-23"),
            ("JP-07", 1033, "2026-01-01"), ("JP-08", 1074, "2025-10-12"),
            ("JP-09", 1068, "2025-10-01"), ("JP-10", 1063, "2026-03-01"),
            ("JP-11", 1141, "2025-11-01"), ("JP-12", 1140, "2025-10-03"),
            ("JP-13", 1226, "2025-10-03"), ("JP-14", 1225, "2025-10-04"),
            ("JP-15", 1050, "2025-10-02"), ("JP-16", 1062, "2025-10-12"),
            ("JP-17", 1054, "2025-10-08"), ("JP-18", 1053, "2025-10-08"),
            ("JP-19", 1052, "2025-12-01"), ("JP-20", 1061, "2025-10-03"),
            ("JP-21", 1065, "2025-10-18"), ("JP-22", 1097, "2025-11-01"),
            ("JP-23", 1140, "2025-10-18"), ("JP-24", 1087, "2025-11-21"),
            ("JP-25", 1080, "2025-10-05"), ("JP-26", 1122, "2025-11-21"),
            ("JP-27", 1177, "2025-10-16"), ("JP-28", 1116, "2025-10-04"),
            ("JP-29", 1051, "2025-11-16"), ("JP-30", 1045, "2025-11-01"),
            ("JP-31", 1030, "2025-10-04"), ("JP-32", 1033, "2025-11-17"),
            ("JP-33", 1047, "2025-12-01"), ("JP-34", 1085, "2025-11-01"),
            ("JP-35", 1043, "2025-10-16"), ("JP-36", 1046, "2026-01-01"),
            ("JP-37", 1036, "2025-10-18"), ("JP-38", 1033, "2025-12-01"),
            ("JP-39", 1023, "2025-12-01"), ("JP-40", 1057, "2025-11-16"),
            ("JP-41", 1030, "2025-11-21"), ("JP-42", 1031, "2025-12-01"),
            ("JP-43", 1034, "2026-01-01"), ("JP-44", 1035, "2026-01-01"),
            ("JP-45", 1023, "2025-11-16"), ("JP-46", 1026, "2025-11-01"),
            ("JP-47", 1023, "2025-12-01")
        ]
        // 令和8年度 (FY2026), as published on the MHLW minimum wage site; checked 2026-12-05.
        let fy2026: [(String, Int, String)] = [
            ("JP-01", 1131, "2026-10-01"), ("JP-02", 1090, "2026-10-29"),
            ("JP-03", 1090, "2026-12-01"), ("JP-04", 1098, "2026-10-01"),
            ("JP-05", 1090, "2026-10-14"), ("JP-06", 1092, "2026-10-30"),
            ("JP-07", 1094, "2026-10-16"), ("JP-08", 1136, "2026-10-18"),
            ("JP-09", 1125, "2026-10-01"), ("JP-10", 1120, "2026-10-03"),
            ("JP-11", 1196, "2026-10-01"), ("JP-12", 1195, "2026-10-01"),
            ("JP-13", 1280, "2026-10-01"), ("JP-14", 1279, "2026-10-01"),
            ("JP-15", 1108, "2026-10-01"), ("JP-16", 1119, "2026-10-01"),
            ("JP-17", 1113, "2026-10-03"), ("JP-18", 1112, "2026-10-04"),
            ("JP-19", 1113, "2026-11-01"), ("JP-20", 1117, "2026-10-02"),
            ("JP-21", 1121, "2026-10-01"), ("JP-22", 1154, "2026-10-15"),
            ("JP-23", 1195, "2026-10-01"), ("JP-24", 1143, "2026-10-01"),
            ("JP-25", 1136, "2026-10-03"), ("JP-26", 1180, "2026-11-16"),
            ("JP-27", 1231, "2026-10-01"), ("JP-28", 1172, "2026-10-01"),
            ("JP-29", 1107, "2026-10-04"), ("JP-30", 1101, "2026-10-03"),
            ("JP-31", 1090, "2026-10-03"), ("JP-32", 1092, "2026-10-10"),
            ("JP-33", 1104, "2026-10-02"), ("JP-34", 1141, "2026-10-11"),
            ("JP-35", 1101, "2026-10-08"), ("JP-36", 1103, "2026-11-01"),
            ("JP-37", 1092, "2026-10-01"), ("JP-38", 1093, "2026-11-01"),
            ("JP-39", 1086, "2026-10-29"), ("JP-40", 1114, "2026-10-04"),
            ("JP-41", 1095, "2026-11-15"), ("JP-42", 1087, "2026-11-02"),
            ("JP-43", 1092, "2026-12-01"), ("JP-44", 1096, "2026-11-01"),
            ("JP-45", 1085, "2026-10-24"), ("JP-46", 1090, "2026-10-25"),
            ("JP-47", 1086, "2026-12-02")
        ]
        return (fy2025 + fy2026).map { code, amount, effective in
            MinimumWageRecordValue(prefectureCode: code, hourlyAmount: Decimal(amount), effectiveFrom: day(effective), effectiveTo: nil, sourceCheckedAt: japaneseSourceCheckedAt)
        }
    }()

    private static func day(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value + "T00:00:00+09:00")!
    }

    private static func koreaDay(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value + "T00:00:00+09:00")!
    }

    private static func chinaDay(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value + "T00:00:00+08:00")!
    }
}
