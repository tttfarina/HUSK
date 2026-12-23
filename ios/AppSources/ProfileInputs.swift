import SwiftUI
import ProfileCore

/// The input control of one profile question. Shared by the questionnaire and "My profile".
struct ProfileQuestionInput: View {
    @Bindable var profile: Profile
    let question: ProfileQuestion
    @FocusState private var nameFocused: Bool

    var body: some View {
        switch question {
        case .displayName:
            VStack(alignment: .leading, spacing: 8) {
                TextField("profile.name.placeholder", text: $profile.displayName)
                    .textContentType(.nickname)
                    .focused($nameFocused)
                    .font(.title3)
                    .textFieldStyle(.roundedBorder)
                    .task { nameFocused = true }
                if ProfileValidator.nameIssue(profile.displayName) == .nameTooLong {
                    Label("profile.name.tooLong", systemImage: "text.badge.minus")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        case .birthDate:
            OptionalDateField(date: $profile.birthDate)
        case .situation:
            MultiChoiceList(selection: $profile.situation)
        case .childrenCount:
            SingleChoiceList(selection: $profile.childrenCount)
        case .childAgeBands:
            MultiChoiceList(selection: $profile.childAgeBands)
        case .living:
            SingleChoiceList(selection: $profile.living)
        case .sleepSchedule:
            VStack(alignment: .leading, spacing: 12) {
                OptionalTimeField(titleKey: "profile.wake.title", time: $profile.wake, defaultTime: TimeOfDay(hour: 7, minute: 0))
                OptionalTimeField(titleKey: "profile.sleep.title", time: $profile.sleep, defaultTime: TimeOfDay(hour: 23, minute: 0))
            }
        case .energyPeak:
            SingleChoiceList(selection: $profile.energyPeak)
        case .fixedHours:
            FixedHoursEditor(blocks: $profile.fixedHours)
        case .commute:
            CommuteField(minutes: $profile.commuteMinutes)
        case .difficulties:
            MultiChoiceList(selection: $profile.difficulties)
        case .reminders:
            SingleChoiceList(selection: $profile.reminders)
        case .tone:
            SingleChoiceList(selection: $profile.tone)
        }
    }
}

// MARK: Choices

struct SingleChoiceList<Option: ProfileChoice>: View {
    @Binding var selection: Option?

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(Option.allCases), id: \.self) { option in
                ChoiceRow(labelKey: option.labelKey, isSelected: selection == option) {
                    selection = (selection == option) ? nil : option
                }
            }
        }
    }
}

struct MultiChoiceList<Option: ProfileChoice>: View {
    @Binding var selection: [Option]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(Option.allCases), id: \.self) { option in
                ChoiceRow(labelKey: option.labelKey, isSelected: selection.contains(option)) {
                    if let index = selection.firstIndex(of: option) {
                        selection.remove(at: index)
                    } else {
                        selection.append(option)
                    }
                }
            }
        }
    }
}

private struct ChoiceRow: View {
    let labelKey: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(LocalizedStringKey(labelKey))
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? DSColor.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous)
                    .fill(isSelected ? DSColor.accent.opacity(0.15) : DSColor.surfaceMuted)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: Date and time

private struct OptionalDateField: View {
    @Binding var date: Date?

    var body: some View {
        if let current = date {
            VStack(alignment: .leading, spacing: 8) {
                DatePicker(
                    "profile.birth.title",
                    selection: Binding(get: { current }, set: { date = $0 }),
                    in: ...Date.now,
                    displayedComponents: .date
                )
                Button("profile.birth.remove", role: .destructive) { date = nil }
            }
        } else {
            Button("profile.birth.set") {
                date = Calendar.current.date(byAdding: .year, value: -30, to: .now)
            }
            .buttonStyle(.bordered)
        }
    }
}

private struct OptionalTimeField: View {
    let titleKey: LocalizedStringKey
    @Binding var time: TimeOfDay?
    let defaultTime: TimeOfDay?

    var body: some View {
        if let current = time {
            HStack {
                DatePicker(titleKey, selection: Binding(get: { Self.date(for: current) }, set: { time = Self.time(from: $0) }),
                           displayedComponents: .hourAndMinute)
                Button { time = nil } label: { Image(systemName: "xmark.circle") }
                    .accessibilityLabel(Text("profile.time.remove"))
            }
        } else {
            Button { time = defaultTime } label: { Text(titleKey) }
                .buttonStyle(.bordered)
        }
    }

    static func date(for time: TimeOfDay) -> Date {
        Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: .now) ?? .now
    }

    static func time(from date: Date) -> TimeOfDay? {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }
}

private struct CommuteField: View {
    @Binding var minutes: Int?

    var body: some View {
        if let current = minutes {
            HStack {
                Stepper(
                    value: Binding(get: { current }, set: { minutes = $0 }),
                    in: ProfileValidator.commuteRange,
                    step: 5
                ) {
                    Text("profile.commute.value \(current)")
                }
                Button { minutes = nil } label: { Image(systemName: "xmark.circle") }
                    .accessibilityLabel(Text("profile.time.remove"))
            }
        } else {
            Button("profile.commute.set") { minutes = 30 }
                .buttonStyle(.bordered)
        }
    }
}

// MARK: Fixed hours

private struct FixedHoursEditor: View {
    @Binding var blocks: [FixedHours]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(blocks.indices, id: \.self) { index in
                if blocks.indices.contains(index) {
                    row(index)
                }
            }
            if blocks.count < ProfileValidator.maxFixedHours {
                Button { blocks.append(FixedHours(weekday: 1, start: "09:00", end: "17:00")) } label: {
                    Label("profile.hours.add", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func row(_ index: Int) -> some View {
        let start = Binding<Date>(
            get: { OptionalTimeField.date(for: TimeOfDay(string: blocks[index].start) ?? TimeOfDay(hour: 9, minute: 0)!) },
            set: { if let time = OptionalTimeField.time(from: $0) { blocks[index].start = time.string } }
        )
        let end = Binding<Date>(
            get: { OptionalTimeField.date(for: TimeOfDay(string: blocks[index].end) ?? TimeOfDay(hour: 17, minute: 0)!) },
            set: { if let time = OptionalTimeField.time(from: $0) { blocks[index].end = time.string } }
        )
        let weekday = Binding<Int>(get: { blocks[index].weekday }, set: { blocks[index].weekday = $0 })
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("profile.hours.day", selection: weekday) {
                    ForEach(1...7, id: \.self) { day in
                        // ISO weekday 1 = Monday; `weekdaySymbols` starts on Sunday.
                        Text(Calendar.current.weekdaySymbols[day % 7]).tag(day)
                    }
                }
                Spacer()
                Button(role: .destructive) { blocks.remove(at: index) } label: { Image(systemName: "trash") }
                    .accessibilityLabel(Text("profile.hours.remove"))
            }
            DatePicker("profile.hours.start", selection: start, displayedComponents: .hourAndMinute)
            DatePicker("profile.hours.end", selection: end, displayedComponents: .hourAndMinute)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
    }
}
