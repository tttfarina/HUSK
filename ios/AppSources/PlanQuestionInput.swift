import SwiftUI
import OnboardingCore
import PlanCore

/// The control for one bank question, chosen by its type: date, choice, number, time, time range.
/// Every control starts on the default value and writes through the journey model, which keeps answers in bounds.
struct PlanQuestionInput: View {
    let prompt: QuestionPrompt
    let model: PlanJourneyModel
    let language: OnboardingLanguage

    private var question: Question { prompt.question }

    var body: some View {
        let current = model.value(for: prompt)
        switch question.kind {
        case .date(let rule):
            DateAnswer(question: question, rule: rule, current: current, model: model)
        case .number(let spec):
            NumberAnswer(question: question, spec: spec, current: current, model: model, language: language)
        case .choice(let options, _):
            ChoiceAnswer(question: question, options: options, current: current, model: model, language: language)
        case .multiChoice(let options, _):
            MultiChoiceAnswer(question: question, options: options, current: current, model: model, language: language)
        case .time(let spec):
            TimeAnswer(question: question, spec: spec, current: current, model: model)
        case .timeRange(let spec):
            TimeRangeAnswer(question: question, spec: spec, current: current, model: model)
        }
    }
}

// MARK: - Shared row

/// A big, easy target with a check mark. Used for single and multiple choices.
private struct OptionRow: View {
    let text: String
    let isSelected: Bool
    let isMultiple: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(text)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: symbol)
                    .foregroundStyle(isSelected ? DSColor.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous)
                    .fill(isSelected ? DSColor.accent.opacity(0.15) : DSColor.surfaceMuted))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var symbol: String {
        if isMultiple { return isSelected ? "checkmark.square.fill" : "square" }
        return isSelected ? "checkmark.circle.fill" : "circle"
    }
}

// MARK: - Date

private struct DateAnswer: View {
    let question: Question
    let rule: DateDefaultRule
    let current: AnswerValue?
    let model: PlanJourneyModel

    private var calendar: Calendar { .current }

    private var selectedDay: CalendarDay? {
        if case .day(let day)? = current { return day }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let day = selectedDay {
                DatePicker(
                    selection: Binding(
                        get: { day.startOfDay(calendar: calendar) },
                        set: { model.setAnswer(.day(CalendarDay(date: $0, calendar: calendar)), for: question.id) }),
                    in: model.today.startOfDay(calendar: calendar)...,
                    displayedComponents: .date
                ) {
                    Text(verbatim: PlanLabels.text(question.label))
                }
                .labelsHidden()
                .datePickerStyle(.graphical)
                .accessibilityLabel(Text(verbatim: PlanLabels.text(question.label)))
                if rule == .none {
                    Button { model.clearAnswer(for: question.id) } label: {
                        Text("profile.birth.remove").frame(minHeight: 44)
                    }
                }
            } else {
                // An optional date (for example a target): nothing is chosen until the person decides to.
                Button {
                    let start = model.today.adding(days: 30)
                    model.setAnswer(.day(start), for: question.id)
                } label: {
                    Label("plan.date.set", systemImage: "calendar")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                Text("plan.date.none")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Number

private struct NumberAnswer: View {
    let question: Question
    let spec: NumberSpec
    let current: AnswerValue?
    let model: PlanJourneyModel
    let language: OnboardingLanguage

    private var value: Double {
        if case .number(let number)? = current { return number }
        return spec.defaultValue
    }

    var body: some View {
        if spec.unit == .scale, let labels = spec.scaleLabels {
            // A scale with written levels (for example 1 to 5): one row per level, never a bare number.
            VStack(spacing: 8) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    let level = spec.min + Double(index) * spec.step
                    OptionRow(
                        text: "\(Int(level)) · \(label[language])",
                        isSelected: level == value, isMultiple: false
                    ) { model.setAnswer(.number(level), for: question.id) }
                }
            }
        } else {
            Stepper(
                value: Binding(get: { value }, set: { model.setAnswer(.number($0), for: question.id) }),
                in: spec.min...spec.max, step: spec.step
            ) {
                display
                    .font(.largeTitle.bold())
                    .monospacedDigit()
            }
            .accessibilityLabel(Text(verbatim: PlanLabels.text(question.label)))
            .accessibilityValue(display)
        }
    }

    private var display: Text {
        let number = Int(value.rounded())
        switch spec.unit {
        case .minutes: return Text("plan.minutes \(number)")
        case .hours: return Text("plan.hours \(number)")
        case .count, .scale, .none: return Text(verbatim: "\(number)")
        }
    }
}

// MARK: - Choices

private struct ChoiceAnswer: View {
    let question: Question
    let options: [BankOption]
    let current: AnswerValue?
    let model: PlanJourneyModel
    let language: OnboardingLanguage

    private var selected: String? {
        if case .choice(let id)? = current { return id }
        return nil
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(options, id: \.id) { option in
                OptionRow(text: option.label[language], isSelected: option.id == selected, isMultiple: false) {
                    model.setAnswer(.choice(option.id), for: question.id)
                }
            }
        }
    }
}

private struct MultiChoiceAnswer: View {
    let question: Question
    let options: [BankOption]
    let current: AnswerValue?
    let model: PlanJourneyModel
    let language: OnboardingLanguage

    private var selected: [String] {
        if case .multi(let ids)? = current { return ids }
        return []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("plan.multi.hint")
                .font(.callout)
                .foregroundStyle(.secondary)
            // Adaptive columns: one column at large text sizes, two or more when there is room.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(options, id: \.id) { option in
                    OptionRow(text: option.label[language], isSelected: selected.contains(option.id), isMultiple: true) {
                        var ids = selected
                        if let index = ids.firstIndex(of: option.id) { ids.remove(at: index) } else { ids.append(option.id) }
                        model.setAnswer(.multi(ids), for: question.id)
                    }
                }
            }
        }
    }
}

// MARK: - Times

private enum TimeText {
    static func text(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// Every allowed time from `lower` to `upper`, by `step` minutes.
    static func values(_ lower: Int, _ upper: Int, step: Int) -> [Int] {
        guard step > 0, lower <= upper else { return [lower] }
        return Array(stride(from: lower, through: upper, by: step))
    }
}

private struct TimeAnswer: View {
    let question: Question
    let spec: TimeSpec
    let current: AnswerValue?
    let model: PlanJourneyModel

    private var value: Int {
        if case .time(let minutes)? = current { return minutes }
        return spec.defaultValue
    }

    var body: some View {
        Picker(selection: Binding(get: { value }, set: { model.setAnswer(.time($0), for: question.id) })) {
            ForEach(TimeText.values(spec.min, spec.max, step: spec.stepMinutes), id: \.self) { minutes in
                Text(verbatim: TimeText.text(minutes)).tag(minutes)
            }
        } label: {
            Text(verbatim: PlanLabels.text(question.label))
        }
        .pickerStyle(.wheel)
        .frame(maxHeight: 180)
    }
}

private struct TimeRangeAnswer: View {
    let question: Question
    let spec: TimeRangeSpec
    let current: AnswerValue?
    let model: PlanJourneyModel

    private var range: (start: Int, end: Int) {
        if case .range(let start, let end)? = current { return (start, end) }
        return (spec.defaultStart, spec.defaultEnd)
    }

    var body: some View {
        let times = TimeText.values(spec.min, spec.max, step: 15)
        HStack(alignment: .top, spacing: 12) {
            wheel(title: "plan.range.from", times: times, selection: range.start) { start in
                let end = Swift.max(range.end, start + 15)
                model.setAnswer(.range(start: start, end: Swift.min(end, spec.max)), for: question.id)
            }
            wheel(title: "plan.range.to", times: times, selection: range.end) { end in
                model.setAnswer(.range(start: Swift.min(range.start, end - 15), end: end), for: question.id)
            }
        }
    }

    private func wheel(title: LocalizedStringKey, times: [Int], selection: Int, set: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.headline)
            Picker(selection: Binding(get: { selection }, set: set)) {
                ForEach(times, id: \.self) { minutes in
                    Text(verbatim: TimeText.text(minutes)).tag(minutes)
                }
            } label: {
                Text(title)
            }
            .pickerStyle(.wheel)
            .frame(maxHeight: 160)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Text from the bank

enum PlanLabels {
    /// The bank text in the language the app is displayed in.
    static func text(_ text: BankText) -> String {
        text[AppLanguage.current]
    }
}
