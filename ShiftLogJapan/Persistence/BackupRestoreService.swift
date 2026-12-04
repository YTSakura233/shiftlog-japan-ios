import Foundation
import SwiftData

/// Replaces all local data with a backup. Used by Settings › Restore and by onboarding, so a new
/// install or a new phone can start from an exported backup instead of the setup questions.
@MainActor
enum BackupRestoreService {
    /// Deleting the current records and inserting the backup are saved together. If anything fails
    /// the context is rolled back, so the existing data stays as it was, and document files written
    /// for the backup are removed again. The current data is first written to
    /// `Application Support/AutomaticBackups` (skipped when there is nothing to keep).
    ///
    /// - Parameter completingOnboarding: set from onboarding. The restored settings are marked as
    ///   set up (a backup can only be exported after setup, where the disclaimer was accepted); a
    ///   backup without settings gets default settings in `fallbackLocaleCode`.
    static func restore(
        _ payload: BackupPayload,
        into context: ModelContext,
        completingOnboarding: Bool = false,
        fallbackLocaleCode: String? = nil,
        automaticBackupFolder: URL? = nil
    ) throws {
        let settings = try context.fetch(FetchDescriptor<UserSettings>())
        let jobs = try context.fetch(FetchDescriptor<Job>())
        let rates = try context.fetch(FetchDescriptor<WageRate>())
        let rules = try context.fetch(FetchDescriptor<PremiumRule>())
        let shifts = try context.fetch(FetchDescriptor<Shift>())
        let breaks = try context.fetch(FetchDescriptor<ShiftBreak>())
        let payments = try context.fetch(FetchDescriptor<Payment>())
        let documents = try context.fetch(FetchDescriptor<EmploymentDocument>())
        let reminders = try context.fetch(FetchDescriptor<CredentialReminder>())
        let vacations = try context.fetch(FetchDescriptor<VacationPeriod>())
        let hasUserData = !(jobs.isEmpty && shifts.isEmpty && payments.isEmpty && documents.isEmpty && reminders.isEmpty && vacations.isEmpty)
        if hasUserData {
            let current = try BackupService.encode(settings: settings, jobs: jobs, rates: rates, rules: rules, shifts: shifts, breaks: breaks, payments: payments, documents: documents, credentialReminders: reminders, vacationPeriods: vacations)
            try saveAutomaticBackup(current, folder: automaticBackupFolder)
        }

        var restoredFileNames: [String] = []
        let previousFileNames = documents.map(\.localFileName)
        do {
            documents.forEach(context.delete)
            reminders.forEach(context.delete)
            vacations.forEach(context.delete)
            payments.forEach(context.delete); breaks.forEach(context.delete); shifts.forEach(context.delete)
            rules.forEach(context.delete); rates.forEach(context.delete); jobs.forEach(context.delete)
            settings.forEach(context.delete)
            try insertRecords(from: payload, into: context, storedFileNames: &restoredFileNames)
            if completingOnboarding { completeOnboarding(in: context, fallbackLocaleCode: fallbackLocaleCode) }
            try context.save()
        } catch {
            context.rollback()
            restoredFileNames.forEach { try? DocumentFileStore.remove($0) }
            throw error
        }
        previousFileNames.forEach { try? DocumentFileStore.remove($0) }
    }

    /// A readable message: a file that isn't a backup says so instead of a decoder error.
    static func message(for error: Error, locale: Locale) -> String {
        if error is DecodingError {
            return AppLocalization.string("backup.invalidFile", defaultValue: "This file isn't a backup exported from the app.", locale: locale)
        }
        return error.localizedDescription
    }

    private static func completeOnboarding(in context: ModelContext, fallbackLocaleCode: String?) {
        let inserted = context.insertedModelsArray.compactMap { $0 as? UserSettings }
        if inserted.isEmpty {
            let settings = UserSettings()
            if let fallbackLocaleCode { settings.localeCode = fallbackLocaleCode }
            settings.disclaimerAcceptedAt = Date()
            settings.onboardingCompleted = true
            context.insert(settings)
        }
        for settings in inserted {
            settings.onboardingCompleted = true
            if settings.disclaimerAcceptedAt == nil { settings.disclaimerAcceptedAt = Date() }
        }
    }

    private static func saveAutomaticBackup(_ data: Data, folder: URL?) throws {
        let target: URL
        if let folder {
            target = folder
        } else {
            let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            target = base.appendingPathComponent("AutomaticBackups", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let url = target.appendingPathComponent("before-restore-\(Date().ISO8601Format()).json")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    private static func insertRecords(from payload: BackupPayload, into context: ModelContext, storedFileNames: inout [String]) throws {
        payload.settings.forEach { r in let m = UserSettings(); m.id = r.id; m.localeCode = r.localeCode; m.currencyCode = CurrencyCatalog.validated(r.currencyCode ?? AppConfiguration.defaultCurrencyCode); m.weekStartDay = r.weekStartDay; m.workLimitEnabled = r.workLimitEnabled; m.weeklyLimitMinutes = r.weeklyLimitMinutes; m.rollingSevenDayCheckEnabled = r.rollingSevenDayCheckEnabled; m.cautionMinutes = r.cautionMinutes; m.warningMinutes = r.warningMinutes; m.disclaimerAcceptedAt = r.disclaimerAcceptedAt; m.onboardingCompleted = r.onboardingCompleted; m.biometricLockEnabled = r.biometricLockEnabled ?? false; m.regionCode = AppRegion(code: r.regionCode).rawValue; context.insert(m) }
        payload.jobs.forEach { r in
            let m = Job(displayName: r.displayName, colorHex: r.colorHex)
            m.id = r.id; m.employerName = r.employerName; m.locationName = r.locationName; m.address = r.address; m.prefectureCode = r.prefectureCode
            m.defaultStartHour = r.defaultStartHour; m.defaultStartMinute = r.defaultStartMinute; m.defaultEndHour = r.defaultEndHour; m.defaultEndMinute = r.defaultEndMinute; m.defaultBreakMinutes = r.defaultBreakMinutes
            m.transportKindRaw = r.transportKindRaw; m.transportAmount = r.transportAmount; m.roundingIntervalMinutes = r.roundingIntervalMinutes; m.roundingDirectionRaw = r.roundingDirectionRaw; m.wageRoundingUnit = r.wageRoundingUnit
            m.payClosingDay = r.payClosingDay; m.payDay = r.payDay; m.shiftReminderMinutes = r.shiftReminderMinutes; m.calendarSyncEnabled = r.calendarSyncEnabled
            m.payPeriodKindRaw = r.payPeriodKindRaw ?? PayPeriodKind.monthly.rawValue; m.payWeekStartDay = r.payWeekStartDay ?? 2; m.payWeekday = r.payWeekday ?? 6; m.payPeriodAnchor = r.payPeriodAnchor ?? Date()
            m.payReminderEnabled = r.payReminderEnabled ?? false; m.payReminderDaysBefore = r.payReminderDaysBefore ?? 1; m.shiftEndReminderEnabled = r.shiftEndReminderEnabled ?? true
            m.notes = r.notes; m.isActive = r.isActive; m.createdAt = r.createdAt; m.updatedAt = r.updatedAt
            m.statutoryOvertimeEnabled = r.statutoryOvertimeEnabled ?? false; m.statutoryRestWeekday = r.statutoryRestWeekday ?? 0; m.transportMonthlyCap = r.transportMonthlyCap ?? 0
            m.minimumWageTier = max(1, r.minimumWageTier ?? 1)
            context.insert(m)
        }
        payload.rates.forEach { r in let m = WageRate(jobID: r.jobID, hourlyAmount: r.hourlyAmount, effectiveFrom: r.effectiveFrom); m.id = r.id; m.effectiveTo = r.effectiveTo; context.insert(m) }
        payload.premiumRules.forEach { r in let m = PremiumRule(jobID: r.jobID, name: r.name, percentage: r.percentage); m.id = r.id; m.kindRaw = r.kindRaw; m.startMinutesFromMidnight = r.startMinutesFromMidnight; m.endMinutesFromMidnight = r.endMinutesFromMidnight; m.weekdaysCSV = r.weekdaysCSV; m.specificDate = r.specificDate; m.fixedHourlyAmount = r.fixedHourlyAmount; m.fixedShiftAmount = r.fixedShiftAmount; m.stackable = r.stackable; m.priority = r.priority; m.effectiveFrom = r.effectiveFrom; m.effectiveTo = r.effectiveTo; m.enabled = r.enabled; context.insert(m) }
        payload.shifts.forEach { r in let m = Shift(jobID: r.jobID, scheduledStart: r.scheduledStart, scheduledEnd: r.scheduledEnd); m.id = r.id; m.statusRaw = r.statusRaw; m.actualStart = r.actualStart; m.actualEnd = r.actualEnd; m.actualConfirmed = r.actualConfirmed; m.transportAmount = r.transportAmount; m.bonusAmount = r.bonusAmount; m.deductionAmount = r.deductionAmount; m.notes = r.notes; m.recurrenceSeriesID = r.recurrenceSeriesID; m.timeZoneIdentifier = r.timeZoneIdentifier; m.snapshotHourlyRate = r.snapshotHourlyRate; m.snapshotBaseWage = r.snapshotBaseWage; m.snapshotPremiumWage = r.snapshotPremiumWage; m.snapshotTotal = r.snapshotTotal; m.createdAt = r.createdAt; m.updatedAt = r.updatedAt; m.isDeleted = r.isDeleted; context.insert(m) }
        payload.breaks.forEach { r in let m = ShiftBreak(shiftID: r.shiftID, isActual: r.isActual, start: r.start, end: r.end); m.id = r.id; context.insert(m) }
        payload.payments.forEach { r in
            let m = Payment(jobID: r.jobID, periodStart: r.periodStart, periodEnd: r.periodEnd)
            m.id = r.id; m.estimatedLabor = r.estimatedLabor; m.grossAmount = r.grossAmount; m.deductions = r.deductions; m.transportAmount = r.transportAmount
            m.incomeTax = r.incomeTax ?? 0; m.employmentInsurance = r.employmentInsurance ?? 0; m.healthInsurance = r.healthInsurance ?? 0; m.pension = r.pension ?? 0; m.residentTax = r.residentTax ?? 0; m.housingFund = r.housingFund ?? 0; m.otherDeductions = r.otherDeductions ?? r.deductions
            m.receivedAmount = r.receivedAmount; m.receivedDate = r.receivedDate; m.notes = r.notes; m.includedShiftIDsCSV = r.includedShiftIDsCSV ?? ""
            context.insert(m)
        }
        for record in payload.documents ?? [] {
            guard let data = record.fileData else { continue }
            let stored = try DocumentFileStore.store(data, preferredExtension: URL(fileURLWithPath: record.originalFileName).pathExtension)
            storedFileNames.append(stored.fileName)
            let document = EmploymentDocument(jobID: record.jobID, paymentID: record.paymentID, type: EmploymentDocumentType(rawValue: record.typeRaw) ?? .other, originalFileName: record.originalFileName, localFileName: stored.fileName, contentTypeIdentifier: record.contentTypeIdentifier, fileSize: stored.size)
            document.id = record.id; document.recognizedText = record.recognizedText; document.createdAt = record.createdAt; document.updatedAt = record.updatedAt
            context.insert(document)
        }
        for record in payload.credentialReminders ?? [] {
            let reminder = CredentialReminder(type: CredentialReminderType(rawValue: record.typeRaw) ?? .residencePeriod, dueDate: record.dueDate, notes: record.notes)
            reminder.id = record.id; reminder.reminderDaysCSV = record.reminderDaysCSV; reminder.enabled = record.enabled; reminder.createdAt = record.createdAt; reminder.updatedAt = record.updatedAt
            context.insert(reminder)
        }
        for record in payload.vacationPeriods ?? [] {
            let period = VacationPeriod(name: record.name, startDate: record.startDate, endDate: record.endDate, allowedMinutesPerSevenDays: record.allowedMinutesPerSevenDays)
            period.id = record.id; period.createdAt = record.createdAt; period.updatedAt = record.updatedAt
            context.insert(period)
        }
    }
}
