import Foundation

/// Which earnings a threshold is measured against.
enum IncomeWallBasis: String, Sendable {
    /// Taxable salary: wages, premiums and bonuses, without commuting allowance (非課税の通勤手当).
    case taxableSalary
    /// Expected yearly income as social insurance counts it, commuting allowance included.
    case withTransport
}

/// A yearly income threshold (年収の壁). Amounts and rules change with tax reforms, so each one has
/// the years it applies to and where it comes from, the same way the minimum wage table is kept.
/// The app never downloads updates; `checkedAt` says when the table was last compared with the
/// official sources.
struct IncomeWall: Identifiable, Equatable, Sendable {
    let id: String
    let amount: Decimal
    let firstYear: Int
    let lastYear: Int?
    let basis: IncomeWallBasis
    /// Localization keys.
    let titleKey: String
    let detailKey: String
    /// Official source, named rather than linked (the app makes no network requests).
    let source: String

    func applies(to year: Int) -> Bool {
        year >= firstYear && (lastYear == nil || year <= lastYear!)
    }
}

enum IncomeWallCatalog {
    /// When these thresholds were last compared with the sources below.
    static let checkedAt = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 6, day: 1).date!

    static let all: [IncomeWall] = [
        // Income from 2025 on (令和7年度税制改正, and the 2025 change to dependants aged 19–22).
        IncomeWall(
            id: "residentTax.110", amount: 1_100_000, firstYear: 2025, lastYear: nil, basis: .taxableSalary,
            titleKey: "wall.residentTax.title", detailKey: "wall.residentTax.detail",
            source: "総務省「個人住民税」・各市区町村（非課税限度額は自治体により異なる）"
        ),
        IncomeWall(
            id: "socialInsurance.106", amount: 1_060_000, firstYear: 2016, lastYear: nil, basis: .withTransport,
            titleKey: "wall.106.title", detailKey: "wall.106.detail",
            source: "厚生労働省「短時間労働者に対する被用者保険の適用拡大」"
        ),
        IncomeWall(
            id: "dependent.123", amount: 1_230_000, firstYear: 2025, lastYear: nil, basis: .taxableSalary,
            titleKey: "wall.123.title", detailKey: "wall.123.detail",
            source: "国税庁「令和7年度税制改正による所得税の基礎控除の見直し等について」"
        ),
        IncomeWall(
            id: "socialInsurance.130", amount: 1_300_000, firstYear: 2016, lastYear: nil, basis: .withTransport,
            titleKey: "wall.130.title", detailKey: "wall.130.detail",
            source: "日本年金機構・全国健康保険協会「被扶養者の認定基準」"
        ),
        IncomeWall(
            id: "student.150", amount: 1_500_000, firstYear: 2025, lastYear: nil, basis: .taxableSalary,
            titleKey: "wall.150.title", detailKey: "wall.150.detail",
            source: "国税庁「特定親族特別控除」・厚生労働省（19歳以上23歳未満の被扶養者認定）"
        ),
        IncomeWall(
            id: "incomeTax.160", amount: 1_600_000, firstYear: 2025, lastYear: nil, basis: .taxableSalary,
            titleKey: "wall.160.title", detailKey: "wall.160.detail",
            source: "国税庁「令和7年度税制改正による所得税の基礎控除の見直し等について」"
        ),
        // Income up to 2024.
        IncomeWall(
            id: "residentTax.100", amount: 1_000_000, firstYear: 2000, lastYear: 2024, basis: .taxableSalary,
            titleKey: "wall.residentTax.title", detailKey: "wall.residentTax.detail",
            source: "総務省「個人住民税」・各市区町村"
        ),
        IncomeWall(
            id: "incomeTax.103", amount: 1_030_000, firstYear: 2000, lastYear: 2024, basis: .taxableSalary,
            titleKey: "wall.103.title", detailKey: "wall.103.detail",
            source: "国税庁 タックスアンサー No.1180・No.1199"
        )
    ]

    static func walls(for year: Int) -> [IncomeWall] {
        all.filter { $0.applies(to: year) }.sorted { $0.amount < $1.amount }
    }
}

/// Where the year stands against the thresholds.
struct IncomeWallStatus: Equatable, Sendable {
    let year: Int
    /// Earned from shifts that have started (actual times once confirmed).
    let taxableToDate: Decimal
    let transportToDate: Decimal
    /// Everything already scheduled for the year, worked or not.
    let taxableScheduled: Decimal
    let transportScheduled: Decimal
    /// Projection for the whole year: what has been earned plus the larger of the shifts still
    /// scheduled and the average so far carried over the rest of the year.
    let taxableProjected: Decimal
    let transportProjected: Decimal

    func toDate(_ basis: IncomeWallBasis) -> Decimal {
        basis == .withTransport ? taxableToDate + transportToDate : taxableToDate
    }

    func projected(_ basis: IncomeWallBasis) -> Decimal {
        basis == .withTransport ? taxableProjected + transportProjected : taxableProjected
    }

    /// The lowest threshold the projection reaches or passes, if any.
    func firstWallCrossedByProjection(in walls: [IncomeWall]) -> IncomeWall? {
        walls.first { projected($0.basis) >= $0.amount }
    }

    /// The lowest threshold not yet passed by income to date.
    func nextWall(in walls: [IncomeWall]) -> IncomeWall? {
        walls.first { toDate($0.basis) < $0.amount }
    }

    static func make(
        year: Int,
        worked: [(Shift, WageCalculation)],
        now: Date,
        calendar: Calendar = .current
    ) -> IncomeWallStatus {
        func taxable(_ calculation: WageCalculation) -> Decimal { calculation.total - calculation.transport }
        let started = worked.filter { $0.0.scheduledStart <= now }
        let upcoming = worked.filter { $0.0.scheduledStart > now }
        let taxableToDate = started.reduce(Decimal.zero) { $0 + taxable($1.1) }
        let transportToDate = started.reduce(Decimal.zero) { $0 + $1.1.transport }
        let taxableUpcoming = upcoming.reduce(Decimal.zero) { $0 + taxable($1.1) }
        let transportUpcoming = upcoming.reduce(Decimal.zero) { $0 + $1.1.transport }

        // Fraction of the year left, for carrying the average so far forward.
        let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
        let yearEnd = calendar.date(byAdding: .year, value: 1, to: yearStart) ?? now
        let total = yearEnd.timeIntervalSince(yearStart)
        let elapsed = min(max(now.timeIntervalSince(yearStart), 0), total)
        func runRateRest(_ earned: Decimal) -> Decimal {
            // Too early in the year for an average to mean much: rely on the schedule only.
            guard elapsed >= 28 * 86_400, elapsed < total else { return 0 }
            let perSecond = earned / Decimal(elapsed)
            return perSecond * Decimal(total - elapsed)
        }
        return IncomeWallStatus(
            year: year,
            taxableToDate: taxableToDate,
            transportToDate: transportToDate,
            taxableScheduled: taxableToDate + taxableUpcoming,
            transportScheduled: transportToDate + transportUpcoming,
            taxableProjected: taxableToDate + max(taxableUpcoming, runRateRest(taxableToDate)),
            transportProjected: transportToDate + max(transportUpcoming, runRateRest(transportToDate))
        )
    }
}
