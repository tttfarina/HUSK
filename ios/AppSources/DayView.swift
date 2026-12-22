import SwiftUI
import AdaptationCore
import PlannerCore
import TaskCore

/// The "Day" tab: a week strip, then the day in four parts (any time, morning, afternoon, evening),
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
                .padding(.horizontal)
                .padding(.vertical, 8)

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
            .navigationTitle(Text("tab.day"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if mode == .list {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { isCreating = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel(Text("task.add"))
                    }
                }
            }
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
        return VStack(spacing: 6) {
            HStack {
                Button { shiftWeek(by: -7) } label: {
                    Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text("day.week.previous"))
                Spacer()
                Text(plannerModel.selectedDay, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { shiftWeek(by: 7) } label: {
                    Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text("day.week.next"))
            }
            .padding(.horizontal, 8)
            HStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    dayButton(day)
                }
            }
            .padding(.horizontal, 8)
            if !plannerModel.isToday {
                Button("day.today") { plannerModel.showToday() }
                    .frame(minHeight: 44)
            }
        }
        .padding(.bottom, 4)
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: plannerModel.selectedDay)
        let symbols = calendar.veryShortWeekdaySymbols
        let letter = symbols[(calendar.component(.weekday, from: day) - 1) % symbols.count]
        return Button { plannerModel.show(day: day) } label: {
            VStack(spacing: 2) {
                Text(letter).font(.caption2)
                Text("\(calendar.component(.day, from: day))")
                    .font(.callout.monospacedDigit().weight(isSelected ? .bold : .regular))
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.3), lineWidth: isSelected ? 0 : 1))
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
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "sun.max")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("today.empty.title")
                        .font(.title3.weight(.medium))
                        .multilineTextAlignment(.center)
                    Text("today.empty.hint")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding()
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            } else {
                List {
                    ForEach(DayPeriod.allCases) { period in
                        let tasks = sections[period] ?? []
                        if !tasks.isEmpty {
                            Section {
                                ForEach(tasks) { task in row(task) }
                            } header: {
                                Text(period.titleKey).accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                }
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
