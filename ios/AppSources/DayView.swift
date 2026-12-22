import SwiftUI
import AdaptationCore
import PlannerCore
import TaskCore

/// The "Calendar" tab: a week strip, then the day in four coloured parts (any time, morning, afternoon, evening),
/// or the same day as a timeline.
struct DayView: View {
    @Bindable var plannerModel: PlannerViewModel
    let todayModel: TodayViewModel
    let greetingName: String
    let baseRange: TimelineRange
    /// The assistant, to propose lightening a busy day. Nil when it is not available.
    let assistant: AssistantSession?
    /// Opens the assistant screen (where the proposal appears).
    let onOpenAssistant: () -> Void

    private enum Mode: Hashable { case list, timeline }

    @State private var mode: Mode = .list
    @State private var isCreating = false
    @State private var taskBeingEdited: TaskItem?
    @State private var timerTask: TaskItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.adaptation) private var adaptation

    private var calendar: Calendar { .current }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(selection: $mode) {
                    Text("day.mode.list").tag(Mode.list)
                    Text("day.mode.timeline").tag(Mode.timeline)
                } label: {
                    Text("day.mode.label")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, DSSpace.l)
                .padding(.vertical, DSSpace.s)

                switch mode {
                case .list:
                    weekStrip
                    loadSection
                    sectionsList
                case .timeline:
                    PlannerView(
                        model: plannerModel, greetingName: greetingName, baseRange: baseRange, embedded: true)
                }
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationTitle(Text("tab.calendar"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if mode == .list {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { isCreating = true } label: {
                            Image(systemName: "plus")
                                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                        }
                        .accessibilityLabel(Text("task.add"))
                    }
                }
            }
            .assistantToolbar()
        }
        .onAppear {
            plannerModel.baseRange = baseRange
            plannerModel.reload()
            todayModel.reload()
        }
        .sheet(isPresented: $isCreating, onDismiss: reloadAll) {
            TaskEditSheet(model: todayModel, task: nil)
        }
        .sheet(item: $taskBeingEdited, onDismiss: reloadAll) { task in
            TaskEditSheet(model: todayModel, task: task)
        }
        .fullScreenCover(item: $timerTask, onDismiss: reloadAll) { task in
            TimerView(task: task, store: plannerModel.store)
        }
    }

    private func reloadAll() {
        plannerModel.reload()
        todayModel.reload()
    }

    // MARK: Week strip

    private var weekStrip: some View {
        let days = DaySections.week(containing: plannerModel.selectedDay, calendar: calendar)
        return VStack(spacing: DSSpace.xs) {
            HStack {
                Button { shiftWeek(by: -7) } label: {
                    Image(systemName: "chevron.left")
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                }
                .accessibilityLabel(Text("day.week.previous"))
                Spacer()
                Text(plannerModel.selectedDay, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(DSFont.headline)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { shiftWeek(by: 7) } label: {
                    Image(systemName: "chevron.right")
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                }
                .accessibilityLabel(Text("day.week.next"))
            }
            .foregroundStyle(DSColor.accentText)
            .padding(.horizontal, DSSpace.s)
            HStack(spacing: DSSpace.xs) {
                ForEach(days, id: \.self) { day in
                    dayButton(day)
                }
            }
            .padding(.horizontal, DSSpace.s)
            if !plannerModel.isToday {
                Button("day.today") { plannerModel.showToday() }
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.accentText)
                    .frame(minHeight: DSMetrics.minTap)
            }
        }
        .padding(.bottom, DSSpace.xs)
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: plannerModel.selectedDay)
        let symbols = calendar.veryShortWeekdaySymbols
        let letter = symbols[(calendar.component(.weekday, from: day) - 1) % symbols.count]
        return Button { plannerModel.show(day: day) } label: {
            VStack(spacing: 2) {
                Text(letter).font(DSFont.caption)
                Text("\(calendar.component(.day, from: day))")
                    .font(DSFont.callout.monospacedDigit().weight(isSelected ? .bold : .regular))
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(isSelected ? DSColor.onAccent : DSColor.textPrimary)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                    .fill(isSelected ? DSColor.accent : DSColor.surface))
            .overlay(
                RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                    .stroke(DSColor.separator, lineWidth: isSelected ? 0 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func shiftWeek(by days: Int) {
        if let target = calendar.date(byAdding: .day, value: days, to: plannerModel.selectedDay) {
            plannerModel.show(day: target)
        }
    }

    // MARK: Load of the day

    /// The gauge, for today and the days to come, when something is left to do.
    @ViewBuilder
    private var loadSection: some View {
        if let adaptation, plannerModel.selectedDay >= plannerModel.today {
            let snapshots = plannerModel.dayTasks.map(TaskSnapshot.init)
            let rules = adaptation.bank.demanding
            let load = DayLoadGauge.evaluate(
                tasks: snapshots, day: plannerModel.selectedDay, now: Date(), calendar: calendar,
                range: baseRange, rules: rules)
            if !load.isEmpty {
                DayLoadView(
                    load: load, adaptation: adaptation,
                    canLighten: load.level == .heavy && canLighten(snapshots, rules: rules),
                    suggestsBreak: load.level != .light && !DayLoadGauge.blocksNeedingABreak(snapshots, rules: rules).isEmpty,
                    onLighten: {
                        assistant?.proposeLighten(day: plannerModel.selectedDay)
                        onOpenAssistant()
                    })
            }
        }
    }

    /// True when a flexible task of the day could be moved (and the assistant is there to propose it).
    private func canLighten(_ snapshots: [TaskSnapshot], rules: DemandingRules) -> Bool {
        guard assistant != nil else { return false }
        let context = ReorganizationContext(
            now: Date(), calendar: calendar, day: plannerModel.selectedDay, range: baseRange, rules: rules)
        if case .plan = ReorganizationPlanner.plan(for: .lighten, tasks: snapshots, context: context) { return true }
        return false
    }

    // MARK: Sections

    private var sectionsList: some View {
        let sections = DaySections.sections(for: plannerModel.dayTasks, on: plannerModel.selectedDay, calendar: calendar)
        let isEmpty = DayPeriod.allCases.allSatisfy { (sections[$0] ?? []).isEmpty }
        return Group {
            if isEmpty {
                ScrollView {
                    EmptyState(
                        illustration: .calendar, title: "today.empty.title", message: "today.empty.hint",
                        actionTitle: "task.add", action: { isCreating = true })
                        .padding(.top, DSSpace.xl)
                }
            } else {
                List {
                    ForEach(DayPeriod.allCases) { period in
                        let tasks = sections[period] ?? []
                        if !tasks.isEmpty {
                            SectionHeader(title: period.titleKey, systemImage: period.systemImage, count: tasks.count)
                                .dsListPlain()
                            ForEach(tasks) { task in
                                row(task).dsListCard(tint: period.tint)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .dsScreenBackground()
                .animation(reduceMotion ? nil : .default, value: plannerModel.dayTasks.map(\.id))
            }
        }
    }

    private func row(_ task: TaskItem) -> some View {
        TaskRow(
            task: task,
            onToggleDone: { todayModel.toggleDone(task); plannerModel.reload() },
            onStartTimer: { timerTask = task })
            .contentShape(Rectangle())
            .onTapGesture { taskBeingEdited = task }
            .accessibilityAction(named: Text("task.edit")) { taskBeingEdited = task }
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
}
