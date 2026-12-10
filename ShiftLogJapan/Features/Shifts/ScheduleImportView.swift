import SwiftUI
import SwiftData
import PhotosUI

/// Turns a screenshot or photo of a shop's schedule into planned shifts. Text is recognised on the
/// device; nothing is saved until the user has checked the list and tapped Save.
struct ScheduleImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Query(sort: \Job.createdAt) private var jobs: [Job]
    @Query private var shifts: [Shift]
    @Query private var breaks: [ShiftBreak]

    @State private var photo: PhotosPickerItem?
    @State private var drafts: [ScheduleDraft] = []
    @State private var selected = Set<UUID>()
    @State private var jobID: UUID?
    @State private var recognizing = false
    @State private var message: String?
    @State private var recognizedRows: [String] = []

    var body: some View {
        NavigationStack {
            GlassForm {
                Section {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("import.pick", systemImage: "photo.on.rectangle")
                    }
                    .accessibilityIdentifier("import.pick")
                    Text("import.privacy").font(.caption).foregroundStyle(.secondary)
                }
                if recognizing {
                    Section { ProgressView("import.reading") }
                }
                if let message {
                    Section { Text(message).foregroundStyle(.secondary) }
                }
                if !drafts.isEmpty {
                    Section {
                        Picker("shift.job", selection: $jobID) {
                            Text("common.choose").tag(nil as UUID?)
                            ForEach(jobs.filter(\.isActive)) { Text($0.displayName).tag(Optional($0.id)) }
                        }
                        .glassButton()
                    }
                    Section {
                        ForEach(drafts) { draft in
                            Toggle(isOn: binding(for: draft)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(draft.start, format: .dateTime.month().day().weekday().locale(locale))
                                        .font(.headline)
                                    Text("\(draft.start.formatted(.dateTime.hour().minute().locale(locale))) – \(draft.end.formatted(.dateTime.hour().minute().locale(locale)))")
                                        .monospacedDigit()
                                    if let conflict = conflict(for: draft) {
                                        Label(conflict, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Color.statusCaution)
                                    }
                                    Text(draft.sourceLine).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                                }
                            }
                        }
                    } header: {
                        Text(String(format: AppLocalization.string("import.found", defaultValue: "%d shifts found", locale: locale), drafts.count))
                    } footer: {
                        Text("import.check")
                    }
                }
                if !recognizedRows.isEmpty {
                    Section("import.text") {
                        Text(recognizedRows.joined(separator: "\n")).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("import.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.save") { save() }
                        .disabled(jobID == nil || selected.isEmpty)
                        .accessibilityIdentifier("import.save")
                }
            }
            .onAppear { if jobID == nil { jobID = jobs.first(where: \.isActive)?.id } }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task { await recognize(item) }
            }
        }
    }

    private func binding(for draft: ScheduleDraft) -> Binding<Bool> {
        Binding(
            get: { selected.contains(draft.id) },
            set: { if $0 { selected.insert(draft.id) } else { selected.remove(draft.id) } }
        )
    }

    private func recognize(_ item: PhotosPickerItem) async {
        recognizing = true
        message = nil
        defer { recognizing = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
            let rows = try await Task.detached(priority: .userInitiated) {
                try DeviceOCRService.recognizeRows(in: data)
            }.value
            recognizedRows = rows
            drafts = ScheduleTextParser.parse(rows, reference: Date())
            // Shifts that would overlap an existing one start unticked.
            selected = Set(drafts.filter { conflict(for: $0) == nil }.map(\.id))
            if drafts.isEmpty { message = AppLocalization.string("import.none", defaultValue: "No dates with times were found.", locale: locale) }
        } catch {
            message = error.localizedDescription
        }
    }

    private func conflict(for draft: ScheduleDraft) -> String? {
        guard let jobID else { return nil }
        let proposed = ShiftInterval(id: draft.id, jobID: jobID, start: draft.start, end: draft.end, breakMinutes: 0, isCancelled: false)
        let breaksByShift = ModelAdapters.breaksByShift(breaks)
        let existing = shifts.filter { !$0.isDeleted }.map { ModelAdapters.workInterval(for: $0, breaksByShift: breaksByShift) }
        guard ConflictDetector.firstConflict(for: proposed, among: existing) != nil else { return nil }
        return AppLocalization.string("import.conflict", defaultValue: "Overlaps a saved shift", locale: locale)
    }

    private func save() {
        guard let jobID, let job = jobs.first(where: { $0.id == jobID }) else { return }
        var saved: [Shift] = []
        for draft in drafts where selected.contains(draft.id) && conflict(for: draft) == nil {
            let shift = Shift(jobID: jobID, scheduledStart: draft.start, scheduledEnd: draft.end)
            shift.transportAmount = job.transportKind == .perShift ? job.transportAmount : 0
            shift.notes = AppLocalization.string("import.note", defaultValue: "Imported from a schedule image", locale: locale)
            context.insert(shift)
            saved.append(shift)
        }
        do {
            try context.save()
            for shift in saved { NotificationRescheduler.scheduleShift(shift, job: job, locale: locale) }
            dismiss()
        } catch {
            context.rollback()
            message = String(format: AppLocalization.string("error.save.failed", defaultValue: "Could not save: %@", locale: locale), error.localizedDescription)
        }
    }
}
