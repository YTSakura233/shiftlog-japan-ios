import SwiftUI
import SwiftData

/// Reads the store and works out the year's position against the income thresholds.
private struct IncomeWallInputs {
    let status: IncomeWallStatus
    let walls: [IncomeWall]
}

@MainActor
private func incomeWallInputs(
    year: Int,
    jobs: [Job], shifts: [Shift], breaks: [ShiftBreak], rates: [WageRate], rules: [PremiumRule],
    settings: UserSettings?, locale: Locale, now: Date = Date()
) -> IncomeWallInputs {
    let calendar = Calendar.current
    let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
    let end = calendar.date(byAdding: .year, value: 1, to: start) ?? now
    let currencyCode = settings?.currencyCode ?? AppConfiguration.defaultCurrencyCode
    let data = WageBatch.Data(
        jobs: jobs, shifts: shifts, breaks: breaks, rates: rates, premiumRules: rules,
        weekStartDay: settings?.weekStartDay ?? 2,
        currencyFractionDigits: CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale),
        locale: locale,
        region: settings?.region ?? .japan
    )
    let worked = WageBatch.calculateWorked(data, interval: DateInterval(start: start, end: end))
    return IncomeWallInputs(
        status: IncomeWallStatus.make(year: year, worked: worked, now: now, calendar: calendar),
        walls: IncomeWallCatalog.walls(for: year, region: settings?.region ?? .japan)
    )
}

/// Summary card on the earnings screen: income so far this year and the next threshold.
struct IncomeWallCard: View {
    @Environment(\.locale) private var locale
    @Query private var jobs: [Job]
    @Query private var shifts: [Shift]
    @Query private var breaks: [ShiftBreak]
    @Query private var rates: [WageRate]
    @Query private var rules: [PremiumRule]
    @Query private var settings: [UserSettings]

    var body: some View {
        let year = Calendar.current.component(.year, from: Date())
        let inputs = incomeWallInputs(year: year, jobs: jobs, shifts: shifts, breaks: breaks, rates: rates, rules: rules, settings: settings.first, locale: locale)
        let currency = settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode
        let region = settings.first?.region ?? .japan
        NavigationLink {
            IncomeWallView()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(region.text("wall.card.title"), systemImage: "chart.line.uptrend.xyaxis")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                if currency != region.defaultCurrencyCode {
                    Text(String(
                        format: AppLocalization.string("wall.currencyOnly.format", defaultValue: "Income thresholds are shown only when the currency is %@.", locale: locale),
                        region.defaultCurrencyCode
                    )).font(.caption).foregroundStyle(.secondary)
                } else {
                    let status = inputs.status
                    let toDate = VStack(alignment: .leading, spacing: 2) {
                        Text("wall.toDate").font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(CurrencyFormatter.string(status.taxableToDate, code: currency, locale: locale))
                            .font(.title3.bold().monospacedDigit())
                    }
                    let projectedLabel = Text("wall.projected").font(.caption).foregroundStyle(.secondary)
                    let projectedValue = Text(CurrencyFormatter.string(status.taxableProjected, code: currency, locale: locale))
                        .font(.headline.monospacedDigit())
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            toDate
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) { projectedLabel; projectedValue }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            toDate
                            VStack(alignment: .leading, spacing: 2) { projectedLabel; projectedValue }
                        }
                    }
                    if let crossed = status.firstWallCrossedByProjection(in: inputs.walls) {
                        Label(
                            String(format: AppLocalization.string("wall.card.warning", defaultValue: "At this pace the year passes %@", locale: locale),
                                   CurrencyFormatter.string(crossed.amount, code: currency, locale: locale)),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(Color.statusCaution)
                    } else if let next = status.nextWall(in: inputs.walls) {
                        Text(String(format: AppLocalization.string("wall.card.next", defaultValue: "%@ to the next threshold", locale: locale),
                                    CurrencyFormatter.string(next.amount - status.toDate(next.basis), code: currency, locale: locale)))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .appCard()
        .accessibilityIdentifier("earnings.incomeWall")
    }
}

/// Every threshold for a year: how far income to date and the projection are from each one.
struct IncomeWallView: View {
    @Environment(\.locale) private var locale
    @Query private var jobs: [Job]
    @Query private var shifts: [Shift]
    @Query private var breaks: [ShiftBreak]
    @Query private var rates: [WageRate]
    @Query private var rules: [PremiumRule]
    @Query private var settings: [UserSettings]
    @State private var year = Calendar.current.component(.year, from: Date())

    private var currency: String { settings.first?.currencyCode ?? AppConfiguration.defaultCurrencyCode }
    private var region: AppRegion { settings.first?.region ?? .japan }
    private func money(_ amount: Decimal) -> String { CurrencyFormatter.string(amount, code: currency, locale: locale) }

    var body: some View {
        let inputs = incomeWallInputs(year: year, jobs: jobs, shifts: shifts, breaks: breaks, rates: rates, rules: rules, settings: settings.first, locale: locale)
        let status = inputs.status
        GlassList {
            Section {
                HStack {
                    PeriodStepButton(systemImage: "chevron.left") { year -= 1 }
                        .accessibilityLabel("common.previous")
                    Spacer()
                    Text(verbatim: String(year)).font(.title3.bold().monospacedDigit())
                    Spacer()
                    PeriodStepButton(systemImage: "chevron.right") { year += 1 }
                        .accessibilityLabel("common.next")
                }
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                LabeledContent("wall.toDate", value: money(status.taxableToDate))
                LabeledContent("wall.scheduled", value: money(status.taxableScheduled))
                LabeledContent("wall.projected", value: money(status.taxableProjected))
                LabeledContent("wall.transport", value: money(status.transportProjected))
                Text(region.text("wall.projection.explain")).font(.caption).foregroundStyle(.secondary)
            }
            if inputs.walls.isEmpty {
                Section { Text("wall.unavailable").foregroundStyle(.secondary) }
            }
            Section("wall.thresholds") {
                ForEach(inputs.walls) { wall in
                    wallRow(wall, status: status)
                }
            }
            Section {
                Text(String(format: AppLocalization.string("wall.checkedAt", defaultValue: "Thresholds last checked %@. The app doesn't update them online.", locale: locale),
                            IncomeWallCatalog.checkedAt(for: region).formatted(.dateTime.year().month().locale(locale))))
                Text(region.text("wall.disclaimer"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .navigationTitle(region.text("wall.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func wallRow(_ wall: IncomeWall, status: IncomeWallStatus) -> some View {
        let toDate = status.toDate(wall.basis)
        let projected = status.projected(wall.basis)
        let fraction = min(1, NSDecimalNumber(decimal: toDate).doubleValue / max(1, NSDecimalNumber(decimal: wall.amount).doubleValue))
        let passed = toDate >= wall.amount
        let willPass = !passed && projected >= wall.amount
        let tint: Color = passed ? .red : (willPass ? .orange : .accentColor)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(money(wall.amount)).font(.headline.monospacedDigit())
                Text(LocalizedStringKey(wall.titleKey)).font(.subheadline)
                Spacer()
                if passed {
                    Text("wall.status.passed").font(.caption.bold()).foregroundStyle(Color.statusDanger)
                } else if willPass {
                    Text("wall.status.willPass").font(.caption.bold()).foregroundStyle(Color.statusCaution)
                }
            }
            ProgressView(value: fraction).tint(tint)
            Text(LocalizedStringKey(wall.detailKey)).font(.caption).foregroundStyle(.secondary)
            if wall.basis == .withTransport {
                Text("wall.basis.transport").font(.caption2).foregroundStyle(.secondary)
            }
            Text(wall.source).font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wall.\(wall.id)")
    }
}
