import SwiftUI
import UIKit

// MARK: - Hour / minute wheel

/// A two-column wheel (hours, minutes) backed by `UIPickerView`.
///
/// A single UIKit picker avoids the overlapping hit areas that two SwiftUI wheel pickers placed
/// side by side produce, and VoiceOver exposes each column as its own adjustable element.
/// Every minute from 0 to 59 can be chosen.
struct HourMinuteWheel: UIViewRepresentable {
    enum Style: Equatable {
        /// Clock time, rendered as `08` and `05`.
        case timeOfDay
        /// Duration, rendered with hour and minute units.
        case duration
    }

    @Binding var hour: Int
    @Binding var minute: Int
    var hourRange: ClosedRange<Int> = 0...23
    var style: Style = .timeOfDay
    var locale: Locale = .current

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.configurationKey = configurationKey
        select(in: picker, animated: false)
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.configurationKey != configurationKey {
            context.coordinator.configurationKey = configurationKey
            picker.reloadAllComponents()
        }
        select(in: picker, animated: true)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPickerView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320, height: 180)
    }

    private var configurationKey: String {
        "\(hourRange.lowerBound)-\(hourRange.upperBound)-\(style)-\(locale.identifier)"
    }

    private func select(in picker: UIPickerView, animated: Bool) {
        let hourRow = min(max(hour, hourRange.lowerBound), hourRange.upperBound) - hourRange.lowerBound
        let minuteRow = min(max(minute, 0), 59)
        if picker.selectedRow(inComponent: 0) != hourRow { picker.selectRow(hourRow, inComponent: 0, animated: animated) }
        if picker.selectedRow(inComponent: 1) != minuteRow { picker.selectRow(minuteRow, inComponent: 1, animated: animated) }
    }

    @MainActor final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var parent: HourMinuteWheel
        var configurationKey = ""

        init(parent: HourMinuteWheel) { self.parent = parent }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { 2 }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            component == 0 ? parent.hourRange.count : 60
        }

        func pickerView(_ pickerView: UIPickerView, widthForComponent component: Int) -> CGFloat {
            120
        }

        func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 36 }

        func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
            let value = component == 0 ? parent.hourRange.lowerBound + row : row
            switch parent.style {
            case .timeOfDay:
                return String(format: "%02d", value)
            case .duration:
                let key = component == 0 ? "duration.hours.format" : "duration.minutes.format"
                let fallback = component == 0 ? "%d h" : "%d min"
                return String(format: AppLocalization.string(key, defaultValue: fallback, locale: parent.locale), value)
            }
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            if component == 0 {
                parent.hour = parent.hourRange.lowerBound + row
            } else {
                parent.minute = row
            }
        }

        func pickerView(_ pickerView: UIPickerView, accessibilityLabelForComponent component: Int) -> String? {
            component == 0
                ? AppLocalization.string("time.picker.hour", defaultValue: "Hour", locale: parent.locale)
                : AppLocalization.string("time.picker.minute", defaultValue: "Minute", locale: parent.locale)
        }
    }
}

// MARK: - Shared chip

/// The tappable glass capsule that shows the value of a date, time or duration.
private struct InputValueChip: View {
    let text: String
    let isActive: Bool

    var body: some View {
        Text(text)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isActive ? Color.accentColor : Color.primary)
            .contentTransition(.numericText())
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 34)
            .glassControl(in: Capsule())
    }
}

// MARK: - Time of day

/// Picks a clock time (hour 0–23, minute 0–59) without a date, e.g. a job's default shift start.
struct TimeOfDayField: View {
    let title: LocalizedStringKey
    @Binding var hour: Int
    @Binding var minute: Int
    @Environment(\.locale) private var locale
    @State private var isExpanded = false

    init(_ title: LocalizedStringKey, hour: Binding<Int>, minute: Binding<Int>) {
        self.title = title
        _hour = hour
        _minute = minute
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                LabeledContent {
                    InputValueChip(text: TimeInputFormatting.clock(hour: hour, minute: minute), isActive: isExpanded)
                } label: {
                    Text(title).foregroundStyle(Color.primary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(TimeInputFormatting.clock(hour: hour, minute: minute))
            .accessibilityHint(AppLocalization.string("time.picker.hint", defaultValue: "Choose hours and minutes", locale: locale))
            if isExpanded {
                HourMinuteWheel(hour: $hour, minute: $minute, hourRange: 0...23, style: .timeOfDay, locale: locale)
                    .frame(height: 180)
                    .glassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

// MARK: - Date

/// A date as a glass capsule that opens the system calendar in a popover, as the compact date picker
/// does. That picker draws its own grey capsule, which can't be changed.
private struct DateChip: View {
    let title: LocalizedStringKey
    @Binding var selection: Date
    var range: ClosedRange<Date> = Date.distantPast...Date.distantFuture
    @Environment(\.locale) private var locale
    @State private var isPresented = false

    private var text: String { selection.formatted(.dateTime.year().month().day().locale(locale)) }

    var body: some View {
        Button { isPresented = true } label: { InputValueChip(text: text, isActive: isPresented) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(title))
            .accessibilityValue(text)
            .accessibilityIdentifier("date.chip")
            .popover(isPresented: $isPresented) {
                DatePicker(selection: $selection, in: range, displayedComponents: .date) { Text(title) }
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .frame(width: 320)
                    .padding(12)
                    // Seven columns can't grow with the largest text sizes.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .presentationCompactAdaptation(.popover)
            }
    }
}

/// A row that picks a date without a time.
struct DateField: View {
    let title: LocalizedStringKey
    @Binding var selection: Date
    let range: ClosedRange<Date>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: LocalizedStringKey, selection: Binding<Date>, in range: ClosedRange<Date> = Date.distantPast...Date.distantFuture) {
        self.title = title
        _selection = selection
        self.range = range
    }

    var body: some View {
        let row = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        row {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            DateChip(title: title, selection: $selection, range: range).layoutPriority(1)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Date and time

/// Picks a full date and time: the date with the system compact date picker, the time with an
/// hour/minute wheel where every minute is selectable.
///
/// When `showsDate` is false and a `range` is given (break times inside a shift), the chosen clock
/// time is placed on whichever day inside the range it falls, so overnight shifts work without a
/// separate date control.
struct DateTimeField: View {
    let title: LocalizedStringKey
    @Binding var selection: Date
    var range: ClosedRange<Date>?
    var showsDate: Bool
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isExpanded = false

    init(_ title: LocalizedStringKey, selection: Binding<Date>, in range: ClosedRange<Date>? = nil, showsDate: Bool = true) {
        self.title = title
        _selection = selection
        self.range = range
        self.showsDate = showsDate
    }

    private var calendar: Calendar { Calendar.current }
    private var hour: Int { calendar.component(.hour, from: selection) }
    private var minute: Int { calendar.component(.minute, from: selection) }
    private var clockText: String { TimeInputFormatting.clock(hour: hour, minute: minute) }

    var body: some View {
        // At accessibility text sizes the title, date and time don't fit on one row: stack them.
        let row = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(spacing: 0) {
            row {
                Text(title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsDate {
                    DateChip(title: title, selection: dateBinding, range: dateRange).layoutPriority(1)
                }
                Button {
                    withAnimation(.snappy) { isExpanded.toggle() }
                } label: {
                    InputValueChip(text: clockText, isActive: isExpanded)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(title))
                .accessibilityValue(clockText)
                .accessibilityIdentifier("time.chip")
                .accessibilityHint(AppLocalization.string("time.picker.hint", defaultValue: "Choose hours and minutes", locale: locale))
            }
            if isExpanded {
                HourMinuteWheel(hour: hourBinding, minute: minuteBinding, hourRange: 0...23, style: .timeOfDay, locale: locale)
                    .frame(height: 180)
                    .glassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var dateRange: ClosedRange<Date> {
        guard let range else { return Date.distantPast...Date.distantFuture }
        return calendar.startOfDay(for: range.lowerBound)...range.upperBound
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { selection },
            set: { newDay in commit(ShiftDateLinker.replacingDay(of: selection, with: newDay, calendar: calendar)) }
        )
    }

    private var hourBinding: Binding<Int> {
        Binding(get: { hour }, set: { commitTime(hour: $0, minute: minute) })
    }

    private var minuteBinding: Binding<Int> {
        Binding(get: { minute }, set: { commitTime(hour: hour, minute: $0) })
    }

    private func commitTime(hour: Int, minute: Int) {
        if !showsDate, let range {
            selection = ShiftDateLinker.time(hour: hour, minute: minute, within: range, calendar: calendar)
        } else {
            commit(ShiftDateLinker.settingTime(hour: hour, minute: minute, of: selection, calendar: calendar))
        }
    }

    private func commit(_ value: Date) {
        guard let range else { selection = value; return }
        selection = min(max(value, range.lowerBound), range.upperBound)
    }
}

// MARK: - Duration

/// Picks a duration in hours and minutes, stored as total minutes.
struct DurationField: View {
    let title: LocalizedStringKey
    @Binding var minutes: Int
    let range: ClosedRange<Int>
    @Environment(\.locale) private var locale
    @State private var isExpanded = false

    init(_ title: LocalizedStringKey, minutes: Binding<Int>, in range: ClosedRange<Int>) {
        self.title = title
        _minutes = minutes
        self.range = range
    }

    private var clamped: Int { min(max(minutes, range.lowerBound), range.upperBound) }
    private var valueText: String { TimeInputFormatting.duration(minutes: clamped, locale: locale) }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                LabeledContent {
                    InputValueChip(text: valueText, isActive: isExpanded)
                } label: {
                    Text(title).foregroundStyle(Color.primary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(valueText)
            .accessibilityHint(AppLocalization.string("time.picker.hint", defaultValue: "Choose hours and minutes", locale: locale))
            if isExpanded {
                HourMinuteWheel(
                    hour: Binding(get: { clamped / 60 }, set: { update(hours: $0, minutes: clamped % 60) }),
                    minute: Binding(get: { clamped % 60 }, set: { update(hours: clamped / 60, minutes: $0) }),
                    hourRange: (range.lowerBound / 60)...(range.upperBound / 60),
                    style: .duration,
                    locale: locale
                )
                .frame(height: 180)
                .glassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.top, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func update(hours: Int, minutes newMinutes: Int) {
        minutes = min(max(hours * 60 + newMinutes, range.lowerBound), range.upperBound)
    }
}

// MARK: - Integer entry

/// A typed whole-number field (number pad). Values outside `range` are clamped when editing ends.
struct IntegerField: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit: String?
    @Environment(\.locale) private var locale
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(_ title: LocalizedStringKey, value: Binding<Int>, in range: ClosedRange<Int>, unit: String? = nil) {
        self.title = title
        _value = value
        self.range = range
        self.unit = unit
        _text = State(initialValue: String(value.wrappedValue))
    }

    private var parsed: Int? { NumericInputParser.integer(text) }
    private var isOutOfRange: Bool {
        guard isFocused, let parsed else { return false }
        return !range.contains(parsed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                HStack(spacing: 4) {
                    TextField(text: $text, prompt: Text(verbatim: String(range.lowerBound))) { Text(title) }
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .focused($isFocused)
                        .frame(minWidth: 44, maxWidth: 120)
                    if let unit { Text(unit).foregroundStyle(.secondary) }
                }
                .glassValueField()
            } label: {
                Text(title)
            }
            if isOutOfRange {
                InlineFieldError(message: String(
                    format: AppLocalization.string("input.range.format", defaultValue: "Enter a number from %1$d to %2$d", locale: locale),
                    range.lowerBound, range.upperBound
                ))
            }
        }
        .onChange(of: text) { _, _ in
            if let parsed, range.contains(parsed), parsed != value { value = parsed }
        }
        .onChange(of: isFocused) { _, focused in if !focused { commit() } }
        .onChange(of: value) { _, newValue in if !isFocused { text = String(newValue) } }
    }

    private func commit() {
        let resolved = min(max(parsed ?? value, range.lowerBound), range.upperBound)
        if value != resolved { value = resolved }
        text = String(resolved)
    }
}

// MARK: - Money entry

/// A typed currency amount (zero allowed). Accepts full-width digits and grouping separators and
/// honours the currency's minor units, so amounts such as 12.50 USD are kept exactly.
struct MoneyField: View {
    let title: LocalizedStringKey
    @Binding var amount: Decimal
    let currencyCode: String
    var maximum: Decimal
    var accessibilityID: String?
    @Environment(\.locale) private var locale
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(
        _ title: LocalizedStringKey,
        amount: Binding<Decimal>,
        currencyCode: String,
        maximum: Decimal = 100_000_000,
        accessibilityID: String? = nil
    ) {
        self.title = title
        _amount = amount
        self.currencyCode = currencyCode
        self.maximum = maximum
        self.accessibilityID = accessibilityID
        _text = State(initialValue: Self.editingText(amount.wrappedValue, currencyCode: currencyCode))
    }

    private var parseResult: Decimal? {
        try? WageInputParser.parseAmount(text, currencyCode: currencyCode, decimalSeparator: Locale.current.decimalSeparator ?? ".")
    }

    /// Japanese writes yen after the number ("1,200円").
    private var symbolIsSuffix: Bool {
        CurrencyCatalog.validated(currencyCode) == "JPY" && CurrencyCatalog.prefersYenSuffix(locale)
    }

    private var showsError: Bool {
        isFocused && !text.trimmingCharacters(in: .whitespaces).isEmpty && (parseResult == nil || (parseResult ?? 0) > maximum)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                HStack(spacing: 4) {
                    if !symbolIsSuffix {
                        Text(CurrencyCatalog.symbol(for: currencyCode, locale: locale)).foregroundStyle(.secondary)
                    }
                    TextField(text: $text, prompt: Text(verbatim: "0")) { Text(title) }
                        .keyboardType(CurrencyFormatter.fractionDigits(code: currencyCode, locale: locale) > 0 ? .decimalPad : .numberPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .focused($isFocused)
                        .frame(minWidth: 60, maxWidth: 160)
                        .accessibilityIdentifier(accessibilityID ?? "money.field")
                    if symbolIsSuffix {
                        Text(CurrencyCatalog.symbol(for: currencyCode, locale: locale)).foregroundStyle(.secondary)
                    }
                }
                .glassValueField()
            } label: {
                Text(title)
            }
            if showsError {
                InlineFieldError(message: AppLocalization.string("error.amount.invalid", defaultValue: "Enter a valid amount", locale: locale))
            }
        }
        .onChange(of: text) { _, newText in
            if newText.trimmingCharacters(in: .whitespaces).isEmpty {
                if amount != 0 { amount = 0 }
            } else if let parsed = parseResult, parsed <= maximum, parsed != amount {
                amount = parsed
            }
        }
        .onChange(of: isFocused) { _, focused in
            if focused {
                text = Self.editingText(amount, currencyCode: currencyCode)
            } else {
                text = Self.displayText(amount, currencyCode: currencyCode, locale: locale)
            }
        }
        .onChange(of: amount) { _, newValue in
            if !isFocused { text = Self.displayText(newValue, currencyCode: currencyCode, locale: locale) }
        }
        .onAppear { if !isFocused { text = Self.displayText(amount, currencyCode: currencyCode, locale: locale) } }
    }

    private static func editingText(_ amount: Decimal, currencyCode: String) -> String {
        guard amount != 0 else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = CurrencyFormatter.fractionDigits(code: currencyCode)
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? NSDecimalNumber(decimal: amount).stringValue
    }

    private static func displayText(_ amount: Decimal, currencyCode: String, locale: Locale) -> String {
        guard amount != 0 else { return "" }
        return WageInputParser.format(amount, currencyCode: currencyCode, locale: .current)
    }
}

// MARK: - Keyboard

extension View {
    /// Adds a single "Done" button above the keyboard so number pads, which have no return key, can be dismissed.
    func numericKeyboardDoneButton(onDone: (() -> Void)? = nil) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("common.done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    onDone?()
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: - Formatting and parsing helpers

enum TimeInputFormatting {
    static func clock(hour: Int, minute: Int) -> String {
        String(format: "%02d:%02d", hour, minute)
    }

    static func duration(minutes: Int, locale: Locale) -> String {
        let hours = minutes / 60, remaining = minutes % 60
        let hourText = String(format: AppLocalization.string("duration.hours.format", defaultValue: "%d h", locale: locale), hours)
        let minuteText = String(format: AppLocalization.string("duration.minutes.format", defaultValue: "%d min", locale: locale), remaining)
        if hours == 0 { return minuteText }
        return remaining == 0 ? hourText : "\(hourText) \(minuteText)"
    }
}

enum NumericInputParser {
    /// Parses a whole number, accepting full-width digits and surrounding whitespace.
    static func integer(_ input: String) -> Int? {
        let halfWidth = input.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? input
        let trimmed = halfWidth.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 9, trimmed.allSatisfy(\.isASCII), trimmed.allSatisfy(\.isNumber) else { return nil }
        return Int(trimmed)
    }
}
