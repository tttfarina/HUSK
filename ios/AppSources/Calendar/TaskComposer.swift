import SwiftUI
import TaskCore
import PlannerCore
import VoiceCore

/// Writing something new: a panel just above the keyboard, with the name in large letters, the moment, the repetition,
/// everything else behind the three dots, and the voice. Once there is a name, the voice gives way to "Add".
struct TaskComposer: View {
    let onAdd: (TaskDraft) -> Void
    let onClose: () -> Void

    /// What opens between the name and the choices, when a menu is not enough.
    private enum Panel { case day, duration, weekdays, look }

    @State private var draft: TaskDraft
    @State private var panel: Panel?
    @State private var dictation = DictationController.make(maxLength: 200)
    @FocusState private var isWriting: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    init(draft: TaskDraft, onAdd: @escaping (TaskDraft) -> Void, onClose: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        self.onAdd = onAdd
        self.onClose = onClose
    }

    private var isReady: Bool { !draft.title.trimmingCharacters(in: .whitespaces).isEmpty }
    private var isListening: Bool { dictation.state.isListening }
    private var drawing: String { draft.drawing ?? TaskDrawing.guess(draft.title) }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(colorScheme == .dark ? 0.55 : 0.3).ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityLabel(Text("cal.close"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.escape, close)
            VStack(alignment: .leading, spacing: DSSpace.l) {
                TextField(text: $draft.title) { Text("cal.composer") }
                    .font(DSFont.composer)
                    .foregroundStyle(DSColor.textPrimary)
                    .focused($isWriting)
                    .submitLabel(.done)
                    .onSubmit(send)
                    .frame(minHeight: DSMetrics.minTap)
                    .padding(.horizontal, DSSpace.xl)
                DictationStatusView(controller: dictation)
                    .padding(.horizontal, DSSpace.xl)
                openPanel
                choices
            }
            .padding(.top, DSSpace.l)
            .padding(.bottom, DSSpace.xs)
            .background(sheet)
            .frame(maxWidth: 640)
            .padding(.horizontal, DSSpace.s)
        }
        .dictationPresentation(dictation)
        .onAppear {
            isWriting = true
            dictation.onText = { draft.title = $0 }
            dictation.onSend = { send() }
        }
        .onDisappear { dictation.screenLeft() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { dictation.sceneChanged(isBackground: phase == .background) }
        }
        .animation(DSMotion.settle, value: panel)
        .animation(DSMotion.calm, value: isReady)
    }

    /// Glass, that goes down behind the keyboard.
    private var sheet: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 38, topTrailingRadius: 38, style: .continuous)
        return shape.fill(.regularMaterial)
            .overlay(shape.strokeBorder(DSColor.separator, lineWidth: DSMetrics.hairline))
            .ignoresSafeArea(edges: .bottom)
    }

    // MARK: Choices

    private var choices: some View {
        HStack(spacing: DSSpace.xs) {
            Menu {
                ForEach(DayPeriod.allCases) { period in
                    option(Text(period.shortTitleKey), isOn: draft.period == period) {
                        draft.period = period
                        if period == .anytime, panel == .duration { panel = nil }
                    }
                }
            } label: {
                chip(L10n.string("cal.period.\(draft.period.rawValue)"), drawing: draft.period.drawing)
            }
            .accessibilityLabel(Text("cal.composer.moment"))
            .accessibilityValue(Text(draft.period.shortTitleKey))
            Menu {
                option(Text("repeat.once"), isOn: draft.frequency == nil) { choose(nil) }
                ForEach(RepeatFrequency.allCases) { value in
                    option(Text(L10n.key("repeat.choice.\(value.rawValue)")), isOn: draft.frequency == value) {
                        choose(value)
                    }
                }
            } label: {
                chip(draft.rule?.label ?? L10n.string("repeat.no"), drawing: "ref")
            }
            .accessibilityLabel(Text("cal.composer.repeat"))
            .accessibilityValue(Text(verbatim: draft.rule?.label ?? L10n.string("repeat.no")))
            Menu {
                Button { panel = .day } label: { Text("cal.composer.day") }
                if draft.period != .anytime {
                    Button { panel = .duration } label: { Text("cal.duration") }
                }
                Button { panel = .look } label: { Text("cal.look") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(DSFont.footnote.weight(.bold))
                    .foregroundStyle(DSColor.textPrimary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(DSColor.background))
                    .frame(minHeight: DSMetrics.minTap)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("cal.composer.more"))
            Spacer(minLength: DSSpace.s)
            mainButton
                .layoutPriority(1)
        }
        .padding(.leading, DSSpace.l + DSSpace.xs)
        .padding(.trailing, DSSpace.l + DSSpace.xs)
    }

    private func option(_ text: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if isOn {
                Label { text } icon: { Image(systemName: "checkmark") }
            } else {
                text
            }
        }
    }

    private func choose(_ frequency: RepeatFrequency?) {
        draft.frequency = frequency
        guard frequency?.usesWeekdays == true else {
            if panel == .weekdays { panel = nil }
            return
        }
        if draft.weekdays.isEmpty { draft.weekdays = [RepeatRule.weekday(of: draft.day, calendar: .current)] }
        panel = .weekdays
    }

    private func chip(_ text: String, drawing: String) -> some View {
        HStack(spacing: 6) {
            Drawing(drawing, .line, size: 15)
            Text(verbatim: text)
                .textCase(.uppercase)
                .font(DSFont.footnote.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(DSColor.textPrimary)
        .padding(.horizontal, DSSpace.m)
        .frame(height: 32)
        .background(Capsule().fill(DSColor.background))
        .frame(minHeight: DSMetrics.minTap)
        .contentShape(Rectangle())
    }

    /// Speak, stop, or add: always the same place.
    private var mainButton: some View {
        Button {
            if isListening || !isReady { dictation.tapMicrophone(currentText: draft.title) } else { send() }
        } label: {
            HStack(spacing: 6) {
                if isListening {
                    Image(systemName: "stop.fill")
                    Text("cal.composer.stop")
                } else if isReady {
                    Text("cal.add")
                } else {
                    Image(systemName: "waveform")
                    Text("cal.composer.speak")
                }
            }
            .font(DSFont.subheadline.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(DSColor.background)
            .padding(.horizontal, DSSpace.m)
            .frame(height: 32)
            .background(Capsule().fill(DSColor.textPrimary))
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(dictation.state.isBusy && !isListening)
    }

    // MARK: Panels

    @ViewBuilder
    private var openPanel: some View {
        switch panel {
        case .day?: dayPanel
        case .duration?: durationPanel
        case .weekdays?: weekdayPanel
        case .look?: lookPanel
        case nil: EmptyView()
        }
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
        DurationControl(minutes: $draft.minutes, tint: TaskColour.color(draft.color))
            .padding(.horizontal, DSSpace.l)
            .frame(minHeight: DSMetrics.minTap)
    }

    private var weekdayPanel: some View {
        WeekdayPicker(selection: draft.weekdays) { day in
            if draft.weekdays.contains(day) { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
        }
        .padding(.horizontal, DSSpace.s)
    }

    // MARK: Sending

    private func send() {
        guard isReady else { return }
        onAdd(draft)
        close()
    }

    private func close() {
        isWriting = false
        dictation.screenLeft()
        onClose()
    }
}
