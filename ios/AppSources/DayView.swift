import SwiftUI
import PlannerCore
import TaskCore

/// "Day": the day in four parts (anytime, morning, afternoon, evening), each thing with a round check. The date at the
/// top unfolds the week. What was not finished earlier waits under "anytime", without any word about it.
struct DayView: View {
    @Bindable var plannerModel: PlannerViewModel
    let todayModel: TodayViewModel
    let baseRange: TimelineRange
    let onOpenSpace: () -> Void
    let onChanged: () -> Void

    /// What the "+" creates: a task without a time, or a block that starts at a given minute.
    private enum Creation: Identifiable {
        case task
        case block(start: Int)

        var id: Int {
            switch self {
            case .task: return -1
            case .block(let start): return start
            }
        }
    }

    @State private var creation: Creation?
    @State private var opened: TaskItem?
    @State private var showsWeek = false
    @State private var folded: Set<String> = []
    @SwiftUI.AppStorage("ui.focusLevel") private var level: FocusLevel = .full
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var calendar: Calendar { .current }
    private var day: Date { plannerModel.selectedDay }
    private var week: [Date] { DaySections.week(containing: day, calendar: calendar) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.l) {
                TopBar(onOpenSpace: onOpenSpace, addLabel: "task.add", onAdd: { create(in: currentPeriod) }) {
                    dateButton
                }
                if showsWeek { weekSection }
                // What is running, and the time left, follow the clock.
                TimelineView(.everyMinute) { context in sections(at: context.date) }
            }
            .padding(.horizontal, DSSpace.l)
            .padding(.top, DSSpace.s)
            // Room for the star, which rises above the bar.
            .padding(.bottom, DSSpace.xxl + DSSpace.l)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(DSColor.background.ignoresSafeArea())
        .onAppear {
            plannerModel.baseRange = baseRange
            reload()
        }
        .onChange(of: baseRange) { _, newValue in plannerModel.baseRange = newValue }
        .sheet(item: $creation, onDismiss: changed) { item in
            switch item {
            case .task: TaskEditSheet(model: todayModel, task: nil, newTaskDate: day)
            case .block(let start): BlockEditSheet(model: plannerModel, block: nil, defaultStart: start)
            }
        }
        .sheet(item: $opened, onDismiss: reload) { task in
            TaskDetailSheet(
                task: task, plannerModel: plannerModel, todayModel: todayModel, level: level, onChanged: changed)
        }
        .alert(Text("error.save.title"), isPresented: failureBinding) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    /// The sheets show their own message while they are open.
    private var failureBinding: Binding<Bool> {
        Binding(
            get: { (plannerModel.saveFailed || todayModel.saveFailed) && opened == nil && creation == nil },
            set: { shown in
                guard !shown else { return }
                plannerModel.saveFailed = false
                todayModel.saveFailed = false
            })
    }

    private func reload() {
        plannerModel.reload()
        todayModel.reload()
    }

    private func changed() {
        reload()
        onChanged()
    }

    // MARK: Head

    /// The weekday in big, the date under it. Tapping it shows the week.
    private var dateButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : DSMotion.calm) { showsWeek.toggle() }
        } label: {
            VStack(spacing: 0) {
                Text(verbatim: day.formatted(.dateTime.weekday(.wide)).withCapital)
                    .font(DSFont.title2)
                    .foregroundStyle(DSColor.textPrimary)
                HStack(spacing: DSSpace.xs) {
                    Text(day, format: .dateTime.day().month(.wide))
                    Image(systemName: "chevron.down")
                        .font(.system(.caption2, weight: .semibold))
                        .rotationEffect(.degrees(showsWeek ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isButton, .isHeader])
        .accessibilityHint(Text("day.week.toggle"))
    }

    private var weekSection: some View {
        VStack(spacing: DSSpace.s) {
            HStack(spacing: 0) {
                arrow("chevron.left", "day.week.previous") { shiftWeek(by: -7) }
                ForEach(week, id: \.self) { item in dayButton(item) }
                arrow("chevron.right", "day.week.next") { shiftWeek(by: 7) }
            }
            // Seven columns: past this size the digits would be cut. VoiceOver reads the whole date.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            if !plannerModel.isToday {
                Button { plannerModel.showToday() } label: {
                    Text("day.today")
                        .font(DSFont.headline)
                        .foregroundStyle(DSColor.accentText)
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }

    private func arrow(_ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(DSFont.footnote.weight(.semibold))
                .foregroundStyle(DSColor.textSecondary)
                .frame(width: 32, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private func dayButton(_ item: Date) -> some View {
        let isSelected = calendar.isDate(item, inSameDayAs: day)
        let symbols = calendar.veryShortWeekdaySymbols
        let letter = symbols[(calendar.component(.weekday, from: item) - 1) % symbols.count]
        return Button {
            withAnimation(reduceMotion ? nil : DSMotion.calm) { plannerModel.show(day: item) }
        } label: {
            VStack(spacing: DSSpace.xs) {
                Text(verbatim: letter)
                    .font(.system(.caption2, weight: .medium))
                    .foregroundStyle(DSColor.textSecondary)
                Text(verbatim: "\(calendar.component(.day, from: item))")
                    .font(DSFont.callout.monospacedDigit().weight(.semibold))
                    .foregroundStyle(isSelected ? DSColor.onAccent : DSColor.textPrimary)
                    .frame(width: 34, height: 34)
                    .background { if isSelected { Circle().fill(DSColor.accent) } }
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(item, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func shiftWeek(by days: Int) {
        guard let target = calendar.date(byAdding: .day, value: days, to: day) else { return }
        withAnimation(reduceMotion ? nil : DSMotion.calm) { plannerModel.show(day: target) }
    }

    // MARK: The parts of the day

    /// The lines of the day: those planned on it and, today, what is still open from the days before.
    private struct Lines {
        var periods: [DayPeriod: [TaskItem]] = [:]
        /// "Not today": put aside, one tap from coming back.
        var aside: [TaskItem] = []
        /// Something is not listed because of the energy level.
        var hidesSome = false
    }

    private func lines(at date: Date) -> Lines {
        let planned = plannerModel.dayTasks
        let plannedIDs = Set(planned.map(\.id))
        let earlier = plannerModel.isToday ? todayModel.today.filter { !plannedIDs.contains($0.id) } : []
        let active = (planned + earlier).filter { !$0.needsReplanning || $0.state == .done }
        var result = Lines()
        result.aside = (planned + earlier).filter { $0.needsReplanning && $0.state != .done }

        var shown = active
        if level != .full, let minute = plannerModel.nowMinute(at: date) {
            let blockIDs = Set(plannerModel.blocks.map(\.id))
            let untimed = active.filter { $0.state != .done && !blockIDs.contains($0.id) }.map(\.id)
            let visible = level.visibleIDs(blocks: plannerModel.blocks, untimed: untimed, atMinute: minute)
            shown = active.filter { $0.state == .done || visible.contains($0.id) }
            result.hidesSome = shown.count < active.count
        }
        for period in DayPeriod.allCases { result.periods[period] = [] }
        for task in shown {
            let period = plannedIDs.contains(task.id) ? DayPeriod(startMinute: task.startMinuteOfDay) : .anytime
            result.periods[period, default: []].append(task)
        }
        for period in DayPeriod.allCases {
            result.periods[period]?.sort {
                ($0.startMinuteOfDay ?? .max, $0.createdAt, $0.title) < ($1.startMinuteOfDay ?? .max, $1.createdAt, $1.title)
            }
        }
        return result
    }

    private func sections(at date: Date) -> some View {
        let value = lines(at: date)
        return VStack(alignment: .leading, spacing: DSSpace.l) {
            ForEach(DayPeriod.allCases) { period in
                section(period, tasks: value.periods[period] ?? [], at: date)
            }
            if !value.aside.isEmpty { asideSection(value.aside, at: date) }
            if value.hidesSome {
                Text("todo.rest.hidden")
                    .font(DSFont.footnote)
                    .foregroundStyle(DSColor.textSecondary)
            }
        }
    }

    private func isOpen(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !folded.contains(id) },
            set: { setFolded(id, !$0) })
    }

    private func setFolded(_ id: String, _ isFolded: Bool) {
        if isFolded {
            folded.insert(id)
        } else {
            folded.remove(id)
        }
    }

    private func section(_ period: DayPeriod, tasks: [TaskItem], at date: Date) -> some View {
        let open = isOpen(period.rawValue)
        return VStack(alignment: .leading, spacing: DSSpace.s) {
            HStack(spacing: DSSpace.s) {
                FoldHeader(
                    title: Text(period.titleKey), systemImage: period.systemImage, count: tasks.count,
                    fill: period.tint, isOpen: open)
                Spacer(minLength: 0)
                if !tasks.isEmpty {
                    Button { create(in: period) } label: { PlusDisc() }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("task.add"))
                        .accessibilityValue(Text(period.titleKey))
                }
            }
            if open.wrappedValue {
                if tasks.isEmpty { emptyLine(period) }
                ForEach(tasks) { task in line(task, showsTime: period != .anytime, at: date) }
            }
        }
    }

    private func emptyLine(_ period: DayPeriod) -> some View {
        Button { create(in: period) } label: {
            HStack(spacing: DSSpace.s) {
                Text(period.placeholderKey)
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                PlusDisc()
            }
            .padding(.leading, DSSpace.l)
            .padding(.trailing, DSSpace.s)
            .padding(.vertical, DSSpace.xs)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
            .dsDashed()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("task.add"))
    }

    private func asideSection(_ tasks: [TaskItem], at date: Date) -> some View {
        let open = isOpen("aside")
        return VStack(alignment: .leading, spacing: DSSpace.s) {
            FoldHeader(title: Text("day.aside"), systemImage: "leaf", count: tasks.count, isOpen: open)
            if open.wrappedValue {
                ForEach(tasks) { task in line(task, showsTime: false, at: date) }
            }
        }
    }

    // MARK: A line

    private func line(_ task: TaskItem, showsTime: Bool, at date: Date) -> some View {
        let look = TaskAppearance(task)
        return TaskLine(
            emoji: look.emoji, fill: look.fill, title: task.title,
            detail: detail(of: task, showsTime: showsTime, at: date), isDone: task.state == .done,
            steps: level == .low ? [] : task.orderedSteps, onOpen: { opened = task },
            onToggle: {
                withAnimation(reduceMotion ? nil : DSMotion.calm) {
                    todayModel.toggleDone(task)
                    changed()
                }
            },
            onToggleStep: { step in
                todayModel.toggleStep(step)
                changed()
            })
    }

    /// "09:30 · 25 min", and "25 min left" while it is running.
    private func detail(of task: TaskItem, showsTime: Bool, at date: Date) -> String {
        let minutes = PlannerFormat.minutes(task.estimatedMinutes)
        guard showsTime, let start = task.startMinuteOfDay else { return minutes }
        let time = PlannerFormat.time(plannerModel.date(atMinute: start))
        if let block = plannerModel.blocks.first(where: { $0.id == task.id }),
           plannerModel.status(of: block, at: date) == .current, let minute = plannerModel.nowMinute(at: date) {
            return time + " · " + L10n.string("planner.now.remaining %@", PlannerFormat.minutes(block.endMinute - minute))
        }
        return time + " · " + minutes
    }

    // MARK: Adding

    /// Where the "+" of the top bar puts things: the present part of the day today, anytime on another day.
    private var currentPeriod: DayPeriod {
        guard let minute = plannerModel.nowMinute(at: Date()) else { return .anytime }
        return DayPeriod(startMinute: minute)
    }

    private func create(in period: DayPeriod) {
        if let start = period.suggestedStart(notBefore: plannerModel.nowMinute(at: Date())) {
            creation = .block(start: start)
        } else {
            creation = .task
        }
    }
}

extension DayPeriod {
    var titleKey: LocalizedStringKey {
        switch self {
        case .anytime: return "day.period.anytime"
        case .morning: return "day.period.morning"
        case .afternoon: return "day.period.afternoon"
        case .evening: return "day.period.evening"
        }
    }

    /// What the dashed line says when nothing is planned.
    var placeholderKey: LocalizedStringKey {
        switch self {
        case .anytime: return "day.empty.anytime"
        case .morning: return "day.empty.morning"
        case .afternoon: return "day.empty.afternoon"
        case .evening: return "day.empty.evening"
        }
    }
}

extension String {
    /// The first letter in capital, for a date used as a title ("Mercredi").
    var withCapital: String { prefix(1).localizedUppercase + dropFirst() }
}
