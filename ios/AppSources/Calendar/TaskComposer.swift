import SwiftUI
import TaskCore
import PlannerCore

/// Writing something new: the name, and just above the keyboard the few choices that can go with it.
struct TaskComposer: View {
    let onAdd: (TaskDraft) -> Void
    let onClose: () -> Void

    private enum Choice: CaseIterable { case moment, day, duration, repetition }

    @State private var draft: TaskDraft
    @State private var choice: Choice?
    @State private var showsLook = false
    @FocusState private var isWriting: Bool

    init(draft: TaskDraft, onAdd: @escaping (TaskDraft) -> Void, onClose: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        self.onAdd = onAdd
        self.onClose = onClose
    }

    private var isReady: Bool { !draft.title.trimmingCharacters(in: .whitespaces).isEmpty }
    private var drawing: String { draft.drawing ?? TaskDrawing.guess(draft.title) }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.18).ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityLabel(Text("cal.close"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.escape, close)
            VStack(spacing: DSSpace.s) {
                line
                panel
                chips
            }
            .padding(.top, DSSpace.m)
            .padding(.bottom, DSSpace.s)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
                    .fill(DSColor.surface)
                    .ignoresSafeArea(edges: .bottom)
                    .shadow(color: .black.opacity(0.12), radius: 20, y: -8))
        }
        .onAppear { isWriting = true }
        .animation(DSMotion.settle, value: choice)
        .animation(DSMotion.settle, value: showsLook)
    }

    private var line: some View {
        HStack(spacing: DSSpace.m) {
            Button {
                choice = nil
                showsLook.toggle()
            } label: {
                Drawing(drawing, size: 24)
                    .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                    .background(Circle().fill(showsLook ? DSColor.surfaceMuted : .clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("cal.look"))
            TextField(text: $draft.title) { Text("cal.composer") }
                .font(DSFont.title3.weight(.regular))
                .focused($isWriting)
                .submitLabel(.done)
                .onSubmit(send)
            Button(action: send) {
                Drawing("up", .line, size: 20)
                    .foregroundStyle(DSColor.onAccent)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(DSColor.accent))
                    .opacity(isReady ? 1 : 0.3)
                    .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
            }
            .buttonStyle(.plain)
            .disabled(!isReady)
            .accessibilityLabel(Text("cal.add"))
        }
        .padding(.horizontal, DSSpace.l)
    }

    // MARK: Choices

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DSSpace.s) {
                chip(.moment, text: L10n.string("cal.period.\(draft.period.rawValue)"), drawing: draft.period.drawing)
                chip(.day, text: dayText, drawing: "day")
                if draft.period != .anytime {
                    chip(.duration, text: PlannerFormat.minutes(draft.minutes), drawing: "hrs")
                }
                chip(.repetition, text: draft.rule?.label ?? L10n.string("repeat.once"), drawing: "ref")
            }
            .padding(.horizontal, DSSpace.l)
        }
    }

    private func chip(_ value: Choice, text: String, drawing: String) -> some View {
        let isOn = choice == value
        return Button {
            showsLook = false
            choice = isOn ? nil : value
        } label: {
            HStack(spacing: 6) {
                Drawing(drawing, .line, size: 15)
                Text(verbatim: text).font(DSFont.footnote.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(isOn ? DSColor.onAccent : DSColor.textPrimary)
            .padding(.horizontal, DSSpace.m)
            .frame(height: 34)
            .background(Capsule().fill(isOn ? DSColor.accent : DSColor.surfaceMuted))
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var dayText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(draft.day) { return L10n.string("day.today") }
        if calendar.isDateInTomorrow(draft.day) { return L10n.string("day.tomorrow") }
        return draft.day.formatted(.dateTime.weekday(.abbreviated).day()).withCapital
    }

    @ViewBuilder
    private var panel: some View {
        if showsLook { lookPanel } else if let choice {
            switch choice {
            case .moment:
                HStack(spacing: 0) {
                    ForEach(DayPeriod.allCases) { period in
                        word(Text(period.shortTitleKey), isOn: draft.period == period) { draft.period = period }
                    }
                }
                .padding(.horizontal, DSSpace.s)
            case .day: dayPanel
            case .duration: durationPanel
            case .repetition: repeatPanel
            }
        }
    }

    private func word(_ text: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            text.font(DSFont.subheadline.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? DSColor.textPrimary : DSColor.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var lookPanel: some View {
        VStack(spacing: DSSpace.s) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: [GridItem(.fixed(44)), GridItem(.fixed(44))], spacing: 4) {
                    ForEach(TaskDrawing.choices, id: \.self) { name in
                        Button { draft.drawing = name } label: {
                            Drawing(name, size: 22)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(drawing == name ? DSColor.surfaceMuted : .clear))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: L10n.string("drawing.\(name)")))
                        .accessibilityAddTraits(drawing == name ? .isSelected : [])
                    }
                }
                .padding(.horizontal, DSSpace.l)
            }
            .frame(height: 96)
            HStack(spacing: 0) {
                ForEach([nil] + TaskColour.keys.map(Optional.some), id: \.self) { key in
                    Button { draft.color = key } label: {
                        Circle().fill(TaskColour.color(key))
                            .frame(width: 24, height: 24)
                            .padding(4)
                            .overlay(
                                Circle().strokeBorder(draft.color == key ? DSColor.textPrimary : .clear, lineWidth: 1.5))
                            .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(TaskColour.name(key)))
                    .accessibilityAddTraits(draft.color == key ? .isSelected : [])
                }
            }
            .padding(.horizontal, DSSpace.m)
        }
    }

    private var dayPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(0..<28, id: \.self) { offset in
                    let today = Calendar.current.startOfDay(for: Date())
                    let day = Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today
                    DayCell(
                        day: day, isSelected: Calendar.current.isDate(day, inSameDayAs: draft.day), hasTasks: false,
                        showsLetter: true) { draft.day = day }
                        .frame(width: 46)
                }
            }
            .padding(.horizontal, DSSpace.m)
        }
    }

    private var durationPanel: some View {
        HStack(spacing: DSSpace.m) {
            Slider(value: Binding(get: { Double(draft.minutes) }, set: { draft.minutes = Int($0) }), in: 5...180, step: 5) {
                Text("cal.duration")
            }
            .tint(TaskColour.color(draft.color))
            Text(verbatim: PlannerFormat.minutes(draft.minutes))
                .font(DSFont.subheadline.monospacedDigit())
                .frame(minWidth: 62, alignment: .trailing)
        }
        .padding(.horizontal, DSSpace.l)
        .frame(minHeight: DSMetrics.minTap)
    }

    private var repeatPanel: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DSSpace.l) {
                    word(Text("repeat.once"), isOn: draft.frequency == nil) { draft.frequency = nil }
                    ForEach(RepeatFrequency.allCases) { value in
                        word(Text(L10n.key("repeat.choice.\(value.rawValue)")), isOn: draft.frequency == value) {
                            draft.frequency = value
                            if value.usesWeekdays, draft.weekdays.isEmpty {
                                draft.weekdays = [RepeatRule.weekday(of: draft.day, calendar: .current)]
                            }
                        }
                    }
                }
                .padding(.horizontal, DSSpace.l)
            }
            if draft.frequency?.usesWeekdays == true {
                WeekdayPicker(selection: draft.weekdays) { day in
                    if draft.weekdays.contains(day) { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
                }
                .padding(.horizontal, DSSpace.s)
            }
        }
    }

    // MARK: Sending

    private func send() {
        guard isReady else { return }
        onAdd(draft)
        close()
    }

    private func close() {
        isWriting = false
        onClose()
    }
}
