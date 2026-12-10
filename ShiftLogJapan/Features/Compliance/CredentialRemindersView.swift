import SwiftData
import SwiftUI

struct CredentialRemindersView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Query(sort: \CredentialReminder.dueDate) private var reminders: [CredentialReminder]
    @State private var editing: CredentialReminder?
    @State private var showingNew = false

    var body: some View {
        GlassList {
            if reminders.isEmpty {
                ContentUnavailableView("credential.empty", systemImage: "calendar.badge.exclamationmark", description: Text("credential.empty.description"))
            }
            ForEach(reminders) { reminder in
                Button { editing = reminder } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminder.type.localizedTitle(locale: locale))
                            Text(reminder.dueDate, format: .dateTime.year().month().day()).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !reminder.enabled { Image(systemName: "bell.slash").foregroundStyle(.secondary) }
                        dueBadge(reminder.dueDate)
                    }
                }.buttonStyle(.plain)
            }
            .onDelete { offsets in
                let removed = offsets.map { reminders[$0] }
                let removedIDs = removed.map(\.id)
                removed.forEach(context.delete)
                // Cancel the reminders only once the delete is stored; on failure the row comes back.
                guard context.saveReportingFailure(locale: locale, rollbackOnFailure: true) else { return }
                Task { for id in removedIDs { await NotificationService.shared.cancelCredentialReminders(reminderID: id) } }
            }
        }
        .navigationTitle("credential.title")
        .toolbar { Button { showingNew = true } label: { Image(systemName: "plus") }.accessibilityLabel("credential.add") }
        .sheet(isPresented: $showingNew) { CredentialReminderEditor() }
        .sheet(item: $editing) { CredentialReminderEditor(reminder: $0) }
    }

    @ViewBuilder private func dueBadge(_ date: Date) -> some View {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: date)).day ?? 0
        if days < 0 { Text("credential.expired").font(.caption.bold()).foregroundStyle(Color.statusDanger) }
        else if days <= 30 { Text(String(format: AppLocalization.string("credential.daysLeft"), days)).font(.caption.bold()).foregroundStyle(Color.statusCaution) }
    }
}

private struct CredentialReminderEditor: View {
    @Environment(\.appRegion) private var region
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    let reminder: CredentialReminder?
    @State private var type: CredentialReminderType
    @State private var dueDate: Date
    @State private var reminderDays: Set<Int>
    @State private var notes: String
    @State private var enabled: Bool
    @State private var appliedRegionDefault = false

    init(reminder: CredentialReminder? = nil) {
        self.reminder = reminder
        _type = State(initialValue: reminder?.type ?? .residencePeriod)
        _dueDate = State(initialValue: reminder?.dueDate ?? Calendar.current.date(byAdding: .month, value: 6, to: Date())!)
        _reminderDays = State(initialValue: Set(reminder?.reminderDays ?? [90, 60, 30, 14, 7]))
        _notes = State(initialValue: reminder?.notes ?? "")
        _enabled = State(initialValue: reminder?.enabled ?? true)
    }

    var body: some View {
        NavigationStack {
            GlassForm {
                Picker("credential.type", selection: $type) {
                    ForEach(typeChoices) { type in Text(type.localizedTitle(locale: locale)).tag(type) }
                }
                .glassButton()
                DateField("credential.date", selection: $dueDate)
                Toggle("credential.enabled", isOn: $enabled)
                Section("credential.remindBefore") {
                    ForEach([90, 60, 30, 14, 7], id: \.self) { days in
                        Toggle(String(format: AppLocalization.string("credential.daysBefore"), days), isOn: Binding(
                            get: { reminderDays.contains(days) },
                            set: { selected in if selected { reminderDays.insert(days) } else { reminderDays.remove(days) } }
                        ))
                    }
                }
                Section("shift.notes") { TextField("shift.notes.placeholder", text: $notes, axis: .vertical).glassField() }
                Text("credential.privacy").font(.caption).foregroundStyle(.secondary)
            }
            .onAppear {
                guard reminder == nil, !appliedRegionDefault else { return }
                appliedRegionDefault = true
                type = region.defaultCredentialType
            }
            .navigationTitle(reminder == nil ? "credential.add" : "credential.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { SheetConfirmButton { save() } }
            }
        }
    }

    /// The region's documents, plus the saved type when it belongs to another region.
    private var typeChoices: [CredentialReminderType] {
        var choices = region.credentialTypes
        if !choices.contains(type) { choices.insert(type, at: 0) }
        return choices
    }

    private func save() {
        let target = reminder ?? CredentialReminder(type: type, dueDate: dueDate)
        if reminder == nil { context.insert(target) }
        target.type = type
        target.dueDate = dueDate
        target.reminderDays = Array(reminderDays)
        target.notes = notes
        target.enabled = enabled
        target.updatedAt = Date()
        // Stay on the form when saving fails so the entered details are kept for another try.
        guard context.saveReportingFailure(locale: locale) else { return }
        NotificationRescheduler.scheduleCredentialReminder(target, locale: locale)
        dismiss()
    }
}
