import Foundation
import SwiftData

enum ShiftStatus: String, Codable, CaseIterable, Identifiable {
    case scheduled, completed, cancelled, absent
    var id: String { rawValue }
    var titleKey: String { "shift.status.\(rawValue)" }
    var localizedTitle: String {
        localizedTitle(locale: .current)
    }
    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .scheduled: AppLocalization.string("shift.status.scheduled", defaultValue: "Scheduled", locale: locale)
        case .completed: AppLocalization.string("shift.status.completed", defaultValue: "Completed", locale: locale)
        case .cancelled: AppLocalization.string("shift.status.cancelled", defaultValue: "Cancelled", locale: locale)
        case .absent: AppLocalization.string("shift.status.absent", defaultValue: "Absent", locale: locale)
        }
    }
}

enum PremiumKind: String, Codable, CaseIterable { case timeRange, weekday, specificDate, holiday }
enum RoundingDirection: String, Codable, CaseIterable { case down, nearest, up }
enum TransportKind: String, Codable, CaseIterable, Identifiable {
    /// `commuterPass`: the employer pays a monthly pass allowance (the job's transport amount)
    /// instead of per-shift fares.
    case none, perShift, manual, commuterPass
    var id: String { rawValue }
}

enum PayPeriodKind: String, Codable, CaseIterable, Identifiable {
    case monthly, weekly, biweekly
    var id: String { rawValue }
}

enum EmploymentDocumentType: String, Codable, CaseIterable, Identifiable {
    case laborConditions, employmentContract, payslip, withholdingSlip, schedule, other
    var id: String { rawValue }

    var localizedTitle: String {
        localizedTitle(locale: .current)
    }

    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .laborConditions: AppLocalization.string("document.type.laborConditions", defaultValue: "Working conditions notice", locale: locale)
        case .employmentContract: AppLocalization.string("document.type.employmentContract", defaultValue: "Employment contract", locale: locale)
        case .payslip: AppLocalization.string("document.type.payslip", defaultValue: "Payslip", locale: locale)
        case .withholdingSlip: AppLocalization.string("document.type.withholdingSlip", defaultValue: "Withholding slip", locale: locale)
        case .schedule: AppLocalization.string("document.type.schedule", defaultValue: "Work schedule", locale: locale)
        case .other: AppLocalization.string("document.type.other", defaultValue: "Other", locale: locale)
        }
    }
}

enum CredentialReminderType: String, Codable, CaseIterable, Identifiable {
    // Japan
    case residencePeriod, residenceCard, passport, workPermissionReview, myNumberCard
    // Mainland China (raw values are stored, so new cases go at the end)
    case residencePermit, workStudyPermit, idCard, healthCertificate
    // South Korea
    case alienRegistrationCard, partTimeWorkPermit
    var id: String { rawValue }

    var localizedTitle: String {
        localizedTitle(locale: .current)
    }

    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .residencePeriod: AppLocalization.string("credential.type.residencePeriod", defaultValue: "Period of stay expiry", locale: locale)
        case .residenceCard: AppLocalization.string("credential.type.residenceCard", defaultValue: "Residence card expiry", locale: locale)
        case .passport: AppLocalization.string("credential.type.passport", defaultValue: "Passport expiry", locale: locale)
        case .workPermissionReview: AppLocalization.string("credential.type.workPermissionReview", defaultValue: "Work permission review", locale: locale)
        case .myNumberCard: AppLocalization.string("credential.type.myNumberCard", defaultValue: "My Number card reminder", locale: locale)
        case .residencePermit: AppLocalization.string("credential.type.residencePermit", defaultValue: "Residence permit expiry", locale: locale)
        case .workStudyPermit: AppLocalization.string("credential.type.workStudyPermit", defaultValue: "Work-study approval expiry", locale: locale)
        case .idCard: AppLocalization.string("credential.type.idCard", defaultValue: "ID card expiry", locale: locale)
        case .healthCertificate: AppLocalization.string("credential.type.healthCertificate", defaultValue: "Health certificate expiry", locale: locale)
        case .alienRegistrationCard: AppLocalization.string("credential.type.alienRegistrationCard", defaultValue: "Residence card (ARC) expiry", locale: locale)
        case .partTimeWorkPermit: AppLocalization.string("credential.type.partTimeWorkPermit", defaultValue: "Part-time work permit expiry", locale: locale)
        }
    }
}

@Model final class UserSettings {
    var id: UUID = UUID()
    var localeCode: String = "zh-Hans"
    var currencyCode: String = "JPY"
    var weekStartDay: Int = 2
    var workLimitEnabled: Bool = true
    var weeklyLimitMinutes: Int = 1_680
    var rollingSevenDayCheckEnabled: Bool = true
    var cautionMinutes: Int = 1_440
    var warningMinutes: Int = 1_560
    var disclaimerAcceptedAt: Date?
    var onboardingCompleted: Bool = false
    var biometricLockEnabled: Bool = false
    /// `AppRegion` raw value. Stores from before regions existed read as "JP".
    var regionCode: String = "JP"
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init() {}
}

@Model final class VacationPeriod {
    var id: UUID = UUID()
    var name: String = ""
    var startDate: Date = Date()
    var endDate: Date = Date()
    // Keep the original persisted field name so existing local stores remain readable.
    var allowedMinutesPerDay: Int = 2_400
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var allowedMinutesPerSevenDays: Int {
        get { allowedMinutesPerDay }
        set { allowedMinutesPerDay = newValue }
    }

    init(name: String, startDate: Date, endDate: Date, allowedMinutesPerSevenDays: Int = 2_400) {
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
        self.allowedMinutesPerDay = allowedMinutesPerSevenDays
    }
}

@Model final class EmploymentDocument {
    var id: UUID = UUID()
    var jobID: UUID?
    var paymentID: UUID?
    var typeRaw: String = EmploymentDocumentType.other.rawValue
    var originalFileName: String = ""
    var localFileName: String = ""
    var contentTypeIdentifier: String = "public.data"
    var fileSize: Int64 = 0
    var recognizedText: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(jobID: UUID?, paymentID: UUID? = nil, type: EmploymentDocumentType, originalFileName: String, localFileName: String, contentTypeIdentifier: String, fileSize: Int64) {
        self.jobID = jobID
        self.paymentID = paymentID
        self.typeRaw = type.rawValue
        self.originalFileName = originalFileName
        self.localFileName = localFileName
        self.contentTypeIdentifier = contentTypeIdentifier
        self.fileSize = fileSize
    }

    var type: EmploymentDocumentType {
        get { EmploymentDocumentType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }
}

@Model final class CredentialReminder {
    var id: UUID = UUID()
    var typeRaw: String = CredentialReminderType.residencePeriod.rawValue
    var dueDate: Date = Date()
    var reminderDaysCSV: String = "90,60,30,14,7"
    var notes: String = ""
    var enabled: Bool = true
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(type: CredentialReminderType, dueDate: Date, notes: String = "") {
        self.typeRaw = type.rawValue
        self.dueDate = dueDate
        self.notes = notes
    }

    var type: CredentialReminderType {
        get { CredentialReminderType(rawValue: typeRaw) ?? .residencePeriod }
        set { typeRaw = newValue.rawValue }
    }

    var reminderDays: [Int] {
        get { reminderDaysCSV.split(separator: ",").compactMap { Int($0) }.sorted(by: >) }
        set { reminderDaysCSV = Array(Set(newValue)).sorted(by: >).map(String.init).joined(separator: ",") }
    }
}

@Model final class Job {
    var id: UUID = UUID()
    var displayName: String = ""
    var employerName: String = ""
    var locationName: String = ""
    var address: String = ""
    var prefectureCode: String = ""
    var colorHex: String = "5B7DB1"
    var defaultStartHour: Int = 9
    var defaultStartMinute: Int = 0
    var defaultEndHour: Int = 17
    var defaultEndMinute: Int = 0
    var defaultBreakMinutes: Int = 60
    var transportKindRaw: String = TransportKind.none.rawValue
    var transportAmount: Decimal = 0
    var roundingIntervalMinutes: Int = 1
    var roundingDirectionRaw: String = RoundingDirection.nearest.rawValue
    var wageRoundingUnit: Int = 1
    var payClosingDay: Int = 31
    var payDay: Int = 25
    var payPeriodKindRaw: String = PayPeriodKind.monthly.rawValue
    var payWeekStartDay: Int = 2
    var payWeekday: Int = 6
    var payPeriodAnchor: Date = Date(timeIntervalSince1970: 0)
    var payReminderEnabled: Bool = false
    var payReminderDaysBefore: Int = 1
    var shiftReminderMinutes: Int = 60
    var shiftEndReminderEnabled: Bool = true
    var calendarSyncEnabled: Bool = false
    var notes: String = ""
    var isActive: Bool = true
    /// Adds the Labour Standards Act overtime (25% over 8 h/day or 40 h/week) and statutory rest
    /// day (35%) premiums. Off for jobs saved before this existed, so their totals don't change
    /// until the user turns it on; new jobs start with it on.
    var statutoryOvertimeEnabled: Bool = false
    /// The statutory weekly rest day, 1 (Sunday) to 7; 0 when the contract doesn't name one;
    /// `StatutoryRestDay.nationalCalendar` (8) for the country's working calendar (China: weekends
    /// and the yearly holiday arrangement).
    var statutoryRestWeekday: Int = 0
    /// Most a month's per-shift transport allowances add up to; 0 means no cap.
    var transportMonthlyCap: Decimal = 0
    /// Minimum wage band (档) within the region, 1 for the highest. China sets up to four bands per
    /// province by area; Japan has one rate per prefecture.
    var minimumWageTier: Int = 1
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(displayName: String, employerName: String = "", hourlyAmount: Decimal = 0, colorHex: String = "5B7DB1") {
        self.displayName = displayName
        self.employerName = employerName
        self.colorHex = colorHex
    }

    var transportKind: TransportKind { TransportKind(rawValue: transportKindRaw) ?? .none }
    var roundingDirection: RoundingDirection { RoundingDirection(rawValue: roundingDirectionRaw) ?? .nearest }
    var payPeriodKind: PayPeriodKind { PayPeriodKind(rawValue: payPeriodKindRaw) ?? .monthly }
}

@Model final class WageRate {
    var id: UUID = UUID()
    var jobID: UUID = UUID()
    var hourlyAmount: Decimal = 0
    var effectiveFrom: Date = Date.distantPast
    var effectiveTo: Date?
    var createdAt: Date = Date()

    init(jobID: UUID, hourlyAmount: Decimal, effectiveFrom: Date = Date.distantPast) {
        self.jobID = jobID
        self.hourlyAmount = hourlyAmount
        self.effectiveFrom = effectiveFrom
    }
}

@Model final class PremiumRule {
    var id: UUID = UUID()
    var jobID: UUID = UUID()
    var name: String = ""
    var kindRaw: String = PremiumKind.timeRange.rawValue
    var startMinutesFromMidnight: Int = 1_320
    var endMinutesFromMidnight: Int = 300
    var weekdaysCSV: String = ""
    var specificDate: Date?
    var percentage: Decimal = 0
    var fixedHourlyAmount: Decimal = 0
    var fixedShiftAmount: Decimal = 0
    var stackable: Bool = true
    var priority: Int = 0
    var effectiveFrom: Date = Date.distantPast
    var effectiveTo: Date?
    var enabled: Bool = true

    init(jobID: UUID, name: String, percentage: Decimal = 0) {
        self.jobID = jobID
        self.name = name
        self.percentage = percentage
    }

    var kind: PremiumKind { PremiumKind(rawValue: kindRaw) ?? .timeRange }
}

@Model final class Shift {
    var id: UUID = UUID()
    var jobID: UUID = UUID()
    var statusRaw: String = ShiftStatus.scheduled.rawValue
    var scheduledStart: Date = Date()
    var scheduledEnd: Date = Date().addingTimeInterval(8 * 3_600)
    var actualStart: Date?
    var actualEnd: Date?
    var actualConfirmed: Bool = false
    var transportAmount: Decimal = 0
    var bonusAmount: Decimal = 0
    var deductionAmount: Decimal = 0
    var notes: String = ""
    var recurrenceSeriesID: UUID?
    var calendarEventID: String?
    var timeZoneIdentifier: String = TimeZone.current.identifier
    var snapshotHourlyRate: Decimal?
    var snapshotBaseWage: Decimal?
    var snapshotPremiumWage: Decimal?
    var snapshotTotal: Decimal?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var isDeleted: Bool = false

    init(jobID: UUID, scheduledStart: Date, scheduledEnd: Date, status: ShiftStatus = .scheduled) {
        self.jobID = jobID
        self.scheduledStart = scheduledStart
        self.scheduledEnd = scheduledEnd
        self.statusRaw = status.rawValue
    }

    var status: ShiftStatus {
        get { ShiftStatus(rawValue: statusRaw) ?? .scheduled }
        set { statusRaw = newValue.rawValue }
    }
}

@Model final class ShiftBreak {
    var id: UUID = UUID()
    var shiftID: UUID = UUID()
    var isActual: Bool = false
    var start: Date = Date()
    var end: Date = Date()

    init(shiftID: UUID, isActual: Bool, start: Date, end: Date) {
        self.shiftID = shiftID
        self.isActual = isActual
        self.start = start
        self.end = end
    }
}

@Model final class Payment {
    var id: UUID = UUID()
    var jobID: UUID = UUID()
    var periodStart: Date = Date()
    var periodEnd: Date = Date()
    var estimatedLabor: Decimal = 0
    var grossAmount: Decimal?
    var deductions: Decimal = 0
    var incomeTax: Decimal = 0
    var employmentInsurance: Decimal = 0
    var healthInsurance: Decimal = 0
    var pension: Decimal = 0
    var residentTax: Decimal = 0
    /// Housing provident fund (住房公积金), on mainland China payslips.
    var housingFund: Decimal = 0
    var otherDeductions: Decimal = 0
    var transportAmount: Decimal = 0
    var receivedAmount: Decimal?
    var receivedDate: Date?
    var notes: String = ""
    var includedShiftIDsCSV: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(jobID: UUID, periodStart: Date, periodEnd: Date) {
        self.jobID = jobID
        self.periodStart = periodStart
        self.periodEnd = periodEnd
    }
    var includedShiftIDs: [UUID] {
        includedShiftIDsCSV.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
    }
}
