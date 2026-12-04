import Foundation
import SwiftData

@MainActor enum DemoDataService {
    static func load(into context: ModelContext) throws {
        let calendar = Calendar.current
        // Job names follow the in-app language, which can differ from the system language.
        let settings = (try? context.fetch(FetchDescriptor<UserSettings>()))?.first
        let locale = Locale(identifier: settings?.localeCode ?? AppLanguage.preferred().rawValue)
        // Amounts follow the region, so a Chinese user doesn't see yen-sized wages.
        let region = settings?.region ?? .japan
        let isChina = region == .chinaMainland
        let convenienceWage: Decimal = isChina ? 24 : 1_200
        let restaurantWage: Decimal = isChina ? 26 : 1_300
        let restaurantTransport: Decimal = isChina ? 10 : 500
        let convenienceName = AppLocalization.string("demo.convenience", defaultValue: "Convenience store", locale: locale)
        let restaurantName = AppLocalization.string("demo.restaurant", defaultValue: "Restaurant", locale: locale)
        let convenience = Job(displayName: convenienceName, employerName: "Demo Mart", colorHex: AppTheme.palette[0])
        convenience.defaultStartHour = 21; convenience.defaultEndHour = 2; convenience.defaultBreakMinutes = 15
        let restaurant = Job(displayName: restaurantName, employerName: "Demo Kitchen", colorHex: AppTheme.palette[3])
        restaurant.defaultStartHour = 11; restaurant.defaultEndHour = 17; restaurant.defaultBreakMinutes = 30
        restaurant.transportKindRaw = TransportKind.perShift.rawValue; restaurant.transportAmount = restaurantTransport
        context.insert(convenience); context.insert(restaurant)
        context.insert(WageRate(jobID: convenience.id, hourlyAmount: convenienceWage))
        context.insert(WageRate(jobID: restaurant.id, hourlyAmount: restaurantWage))
        if region.deepNightPremiumOnForNewJobs {
            let night = PremiumRule(jobID: convenience.id, name: PremiumRuleNames.deepNight, percentage: Decimal(string: "0.25")!)
            night.startMinutesFromMidnight = 1_320; night.endMinutesFromMidnight = 300; night.priority = 100
            context.insert(night)
        }

        let weekStart = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        for day in [0, 2, 4] {
            let date = calendar.date(byAdding: .day, value: day, to: weekStart)!
            let start = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: date)!
            let end = calendar.date(byAdding: .hour, value: 4, to: start)!
            let shift = Shift(jobID: convenience.id, scheduledStart: start, scheduledEnd: end)
            shift.transportAmount = 0; context.insert(shift)
            context.insert(ShiftBreak(shiftID: shift.id, isActual: false, start: start.addingTimeInterval(2.5 * 3_600), end: start.addingTimeInterval(2.75 * 3_600)))
        }
        for day in [1, 3, 5] {
            let date = calendar.date(byAdding: .day, value: day, to: weekStart)!
            let start = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: date)!
            let end = calendar.date(byAdding: .hour, value: 6, to: start)!
            let shift = Shift(jobID: restaurant.id, scheduledStart: start, scheduledEnd: end)
            shift.transportAmount = restaurantTransport; context.insert(shift)
            context.insert(ShiftBreak(shiftID: shift.id, isActual: false, start: start.addingTimeInterval(3 * 3_600), end: start.addingTimeInterval(3.5 * 3_600)))
        }
        let payment = Payment(jobID: restaurant.id, periodStart: Date().startOfMonth, periodEnd: Date())
        if isChina {
            payment.estimatedLabor = 1_040; payment.grossAmount = 1_030; payment.deductions = 0; payment.receivedAmount = 1_030
        } else {
            payment.estimatedLabor = 52_000; payment.grossAmount = 51_700; payment.deductions = 2_000; payment.receivedAmount = 49_700
        }
        payment.otherDeductions = payment.deductions
        payment.receivedDate = Date()
        context.insert(payment)
        try context.save()
    }
}
