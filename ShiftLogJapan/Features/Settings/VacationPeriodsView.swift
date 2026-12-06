import SwiftData
import SwiftUI

struct VacationPeriodsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Query(sort: \VacationPeriod.startDate) private var periods: [VacationPeriod]
    @State private var editingPeriod: VacationPeriod?
    @State private var showingNewPeriod = false

    var body: some View {
        List {
            if periods.isEmpty {
                ContentUnavailableView(
                    "vacation.empty",
                    systemImage: "calendar.badge.plus",
                    description: Text("vacation.empty.description")
                )
            }
            ForEach(periods) { period in
                Button { editingPeriod = period } label: {
                    VacationPeriodRow(period: period)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("vacation.period.row")
            }
            .onDelete(perform: delete)
        }
        .navigationTitle("vacation.title")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingNewPeriod = true } label: {
                    Label("vacation.add", systemImage: "plus")
                }
                .accessibilityIdentifier("vacation.add")
            }
        }
        .sheet(isPresented: $showingNewPeriod) {
            VacationPeriodEditorView()
        }
        .sheet(item: $editingPeriod) {
            VacationPeriodEditorView(period: $0)
        }
    }

    private func delete(at offsets: IndexSet) {
        offsets.map { periods[$0] }.forEach(context.delete)
        context.saveReportingFailure(locale: locale, rollbackOnFailure: true)
    }
}

private struct VacationPeriodRow: View {
    @Environment(\.locale) private var locale
    let period: VacationPeriod

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sun.max")
                .foregroundStyle(Color.statusCaution)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(period.name.isEmpty ? AppLocalization.string("vacation.defaultName") : period.name)
                    .font(.headline)
                Text(dateRange)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(DurationFormatter.string(minutes: period.allowedMinutesPerSevenDays))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    private var dateRange: String {
        let start = period.startDate.formatted(.dateTime.year().month().day().locale(locale))
        let end = period.endDate.formatted(.dateTime.year().month().day().locale(locale))
        let format = AppLocalization.string("vacation.range", defaultValue: "%1$@ – %2$@", locale: locale)
        return String(format: format, locale: locale, arguments: [start, end])
    }
}

private struct VacationPeriodEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \VacationPeriod.startDate) private var periods: [VacationPeriod]

    let period: VacationPeriod?
    @State private var name: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var allowedMinutesPerSevenDays: Int
    @State private var errorMessage: String?
    @State private var appliedRegionDefault = false
    @Environment(\.appRegion) private var region

    init(period: VacationPeriod? = nil) {
        self.period = period
        _name = State(initialValue: period?.name ?? "")
        _startDate = State(initialValue: period?.startDate ?? Date())
        _endDate = State(initialValue: period?.endDate ?? Date())
        _allowedMinutesPerSevenDays = State(initialValue: period?.allowedMinutesPerSevenDays ?? AppRegion.japan.defaultVacationMinutesPerSevenDays)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("vacation.details") {
                    TextField("vacation.name", text: $name)
                        .accessibilityIdentifier("vacation.name")
                    DatePicker("vacation.start", selection: $startDate, displayedComponents: .date)
                        .accessibilityIdentifier("vacation.start")
                    DatePicker("vacation.end", selection: $endDate, in: startDate..., displayedComponents: .date)
                        .accessibilityIdentifier("vacation.end")
                    DurationField("vacation.sevenDayLimit", minutes: $allowedMinutesPerSevenDays, in: 0...4_800)
                        .accessibilityIdentifier("vacation.sevenDayLimit")
                }
                Section {
                    Text("vacation.rule.description")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: startDate) { _, newStart in if endDate < newStart { endDate = newStart } }
            .onAppear {
                // A new period starts from the region's usual break allowance (Japan 40 h, China 16 h).
                guard period == nil, !appliedRegionDefault else { return }
                appliedRegionDefault = true
                allowedMinutesPerSevenDays = region.defaultVacationMinutesPerSevenDays
            }
            .navigationTitle(period == nil ? "vacation.add" : "vacation.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetConfirmButton { save() }
                        .accessibilityIdentifier("vacation.save")
                }
            }
            .alert(
                "common.notice",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("common.ok") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func save() {
        let calendar = Calendar.current
        let normalizedStart = calendar.startOfDay(for: startDate)
        let normalizedEnd = calendar.startOfDay(for: endDate)
        guard normalizedEnd >= normalizedStart else {
            errorMessage = AppLocalization.string("vacation.error.range")
            return
        }
        let proposedEnd = calendar.date(byAdding: .day, value: 1, to: normalizedEnd) ?? normalizedEnd
        let hasOverlap = periods.contains { other in
            guard other.id != period?.id else { return false }
            let otherStart = calendar.startOfDay(for: other.startDate)
            let otherEndDay = calendar.startOfDay(for: other.endDate)
            let otherEnd = calendar.date(byAdding: .day, value: 1, to: otherEndDay) ?? otherEndDay
            return normalizedStart < otherEnd && proposedEnd > otherStart
        }
        guard !hasOverlap else {
            errorMessage = AppLocalization.string("vacation.error.overlap")
            return
        }

        let target = period ?? VacationPeriod(
            name: name,
            startDate: normalizedStart,
            endDate: normalizedEnd,
            allowedMinutesPerSevenDays: allowedMinutesPerSevenDays
        )
        if period == nil { context.insert(target) }
        target.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.startDate = normalizedStart
        target.endDate = normalizedEnd
        target.allowedMinutesPerSevenDays = allowedMinutesPerSevenDays
        target.updatedAt = Date()
        do {
            try context.save()
            dismiss()
        } catch {
            errorMessage = String(format: AppLocalization.string("error.save.failed"), error.localizedDescription)
        }
    }
}
