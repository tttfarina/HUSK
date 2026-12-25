import SwiftUI
import TaskCore
import PlannerCore

/// The calendar: a day in moments, a week in lines, a month in a grid.
struct CalendarView: View {
    @SwiftUI.AppStorage(AgendaModel.hasCarriedKey) private var hasCarried = false
    @Bindable var model: AgendaModel
    let onOpenSpace: () -> Void

    @State private var glass = HourglassMotion()
    @State private var candle = CandleMotion()
    @State private var showsTime = false
    @State private var origin = CGPoint.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                header
                tabs
                if model.mode == .day && !typeSize.isAccessibilitySize { DayStrip(model: model) }
            }
            .padding(.horizontal, DSSpace.page)
            .padding(.bottom, DSSpace.s)
            ScrollView {
                content
                    .padding(.horizontal, DSSpace.page)
                    .padding(.top, DSSpace.xs)
                    .padding(.bottom, DSSpace.xl)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(model.carried != nil)
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(swipe)
        }
        .background((model.mode == .day ? DSColor.dayPaper : DSColor.background).ignoresSafeArea())
        .overlay(alignment: .topLeading) { floating }
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
        .fullScreenCover(isPresented: $showsTime) { TimePage(model: model, glass: glass, candle: candle) }
        .sensoryFeedback(.impact, trigger: model.carried?.task.id) { _, held in held != nil }
        .sensoryFeedback(.selection, trigger: model.carried?.target)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            title
            Spacer(minLength: DSSpace.s)
            if !model.isToday {
                Button { move { model.show(Date()) } } label: {
                    Text(verbatim: Date().formatted(.dateTime.day()))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .foregroundStyle(DSColor.onFlame)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DSColor.flame))
                        .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("cal.today"))
            }
            if model.mode != .day {
                icon("l", "cal.previous") { move { model.step(-1) } }
                icon("r", "cal.next") { move { model.step(1) } }
            }
            icon("more", "space.open", action: onOpenSpace)
        }
        .foregroundStyle(model.mode == .day ? DSColor.dayInk : DSColor.textPrimary)
        .frame(minHeight: DSMetrics.minTap)
    }

    private var title: some View {
        Group {
            if model.mode == .day {
                Text(verbatim: model.day.formatted(.dateTime.weekday(.wide).day()).withCapital)
            } else {
                Text(verbatim: model.day.formatted(.dateTime.month(.wide)).withCapital)
                    + Text(verbatim: " " + model.day.formatted(.dateTime.year()))
                    .font(DSFont.title3.weight(.regular)).foregroundColor(DSColor.textSecondary)
            }
        }
        .font(DSFont.largeTitle)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityAddTraits(.isHeader)
    }

    private func icon(_ name: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Drawing(name, .line, size: 21)
                .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private var tabs: some View {
        HStack(spacing: 20) {
            ForEach(CalendarMode.allCases) { mode in
                let isOn = model.mode == mode
                Button { change(mode) } label: {
                    Text(mode.titleKey)
                        .font(DSFont.subheadline.weight(isOn ? .semibold : .regular))
                        .foregroundStyle(isOn ? DSColor.textPrimary : DSColor.textSecondary)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.mode {
        case .day:
            VStack(alignment: .leading, spacing: DSSpace.l) {
                if typeSize.isAccessibilitySize { DayStrip(model: model) }
                if model.isToday {
                    GaugeRow(model: model, glass: glass, candle: candle) { showsTime = true }
                    if model.hasRest { DelayRow(model: model).padding(.vertical, -DSSpace.s) }
                }
                if !hasCarried, !model.tasks(on: model.day).isEmpty { firstTip }
                TimelineView(.everyMinute) { timeline in
                    DayMomentsView(model: model, currentID: currentID(at: timeline.date))
                }
                if hasCarried {
                    Text("cal.tip")
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
        case .week:
            WeekLines(model: model) { day in open(day) }
        case .month:
            MonthGrid(model: model) { day in open(day) }
        }
    }

    /// Above the day until a task has been carried once: nothing else on the screen says that it is possible.
    private var firstTip: some View {
        HStack(spacing: DSSpace.m) {
            Image(systemName: "hand.draw")
                .font(DSFont.iconLarge)
                .accessibilityHidden(true)
            Text("cal.tip")
                .font(DSFont.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(DSColor.textPrimary)
        .padding(.horizontal, DSSpace.l)
        .padding(.vertical, DSSpace.m)
        .background(RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous).fill(DSColor.surfaceMuted))
    }

    private func currentID(at date: Date) -> UUID? {
        guard model.isToday, case .task(let id, _, _) = model.now(at: date) else { return nil }
        return id
    }

    /// The task under the finger.
    @ViewBuilder
    private var floating: some View {
        if let carried = model.carried {
            HStack(spacing: DSSpace.m) {
                Drawing(carried.task.drawing, size: 19)
                Text(verbatim: carried.task.title).font(DSFont.callout.weight(.medium)).lineLimit(1)
            }
            .padding(.horizontal, DSSpace.l)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous).fill(DSColor.surface))
            .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
            .fixedSize()
            .position(x: carried.point.x - origin.x, y: carried.point.y - origin.y - 26)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: Moving

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { value in
            let (x, y) = (value.translation.width, value.translation.height)
            guard model.carried == nil, !model.isHeld, model.grown == nil,
                  abs(x) >= 70, abs(x) > abs(y) * 1.6 else { return }
            move { model.step(x < 0 ? 1 : -1) }
        }
    }

    private func change(_ mode: CalendarMode) { move { model.mode = mode; model.grown = nil } }

    private func open(_ day: Date) { move { model.show(day); model.mode = .day } }

    private func move(_ change: () -> Void) {
        if reduceMotion { change() } else { withAnimation(DSMotion.settle, change) }
    }
}

/// Seven days, the chosen one in the middle.
struct DayStrip: View {
    let model: AgendaModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: large ? 4 : 7)
        LazyVGrid(columns: columns, spacing: DSSpace.s) {
            ForEach(model.strip, id: \.self) { day in
                DayCell(
                    day: day, isSelected: Calendar.current.isDate(day, inSameDayAs: model.day),
                    hasTasks: !model.tasks(on: day).isEmpty, showsLetter: true, expanded: large,
                    isTargeted: model.carried?.target == .day(day)) {
                    if reduceMotion { model.show(day) } else { withAnimation(DSMotion.settle) { model.show(day) } }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.map.days[day] = $0 }
                .onDisappear { model.map.days[day] = nil }
            }
        }
        .padding(.horizontal, -DSSpace.s)
    }
}

struct DayCell: View {
    let day: Date
    let isSelected: Bool
    let hasTasks: Bool
    var showsLetter = false
    var expanded = false
    var isOutside = false
    var isTargeted = false
    let action: () -> Void

    private var isToday: Bool { Calendar.current.isDateInToday(day) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    /// The chosen day is full, today keeps the colour of the spirit, chosen or not.
    private var fill: Color {
        if isSelected { return isToday ? DSColor.flame : DSColor.accent }
        return isToday || isTargeted ? DSColor.flame.opacity(0.26) : .clear
    }

    private var ink: Color {
        guard isSelected else { return DSColor.textPrimary }
        return isToday ? DSColor.onFlame : DSColor.onAccent
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if showsLetter {
                    Text(verbatim: isToday
                        ? L10n.string("cal.composer.today") : day.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption.weight(isSelected || isToday ? .semibold : .regular))
                        .foregroundStyle(isSelected || isToday ? ink : DSColor.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Text(verbatim: day.formatted(.dateTime.day()))
                    .font((isSelected ? DSFont.title3 : DSFont.subheadline.weight(isToday ? .semibold : .regular))
                        .monospacedDigit())
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(minHeight: 26)
                Circle().fill(!hasTasks ? .clear : isSelected && isToday ? DSColor.onFlame : DSColor.flame)
                    .frame(width: 4, height: 4)
            }
            .padding(.vertical, showsLetter ? DSSpace.s : 6)
            .frame(maxWidth: expanded ? .infinity : 44, minHeight: 46)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(isTargeted ? DSColor.flame : .clear, lineWidth: 1.4))
            .frame(maxWidth: .infinity)
            .opacity(isOutside ? 0.4 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: day.formatted(.dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(hasTasks ? Text("cal.hasTasks") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .dynamicTypeSize(...(expanded ? DynamicTypeSize.accessibility5 : .xxLarge))
    }
}

/// The week: one line a day, with a thin track from seven to eleven in the evening.
private struct WeekLines: View {
    let model: AgendaModel
    let onOpen: (Date) -> Void

    private var days: [Date] {
        let start = Calendar.current.date(
            byAdding: .day, value: -RepeatRule.weekday(of: model.day, calendar: .current), to: model.day) ?? model.day
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                Button { onOpen(day) } label: { line(day) }.buttonStyle(.plain)
                if day != days.last { Rectangle().fill(DSColor.separator).frame(height: 1) }
            }
        }
    }

    private func line(_ day: Date) -> some View {
        let tasks = model.tasks(on: day)
        let waiting = tasks.filter { !$0.isDone }
        let shown = Array((waiting.isEmpty ? tasks : waiting).prefix(2))
        let isToday = Calendar.current.isDateInToday(day)
        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 1) {
                Text(verbatim: day.formatted(.dateTime.weekday(.abbreviated)).replacingOccurrences(of: ".", with: ""))
                    .font(.caption).foregroundStyle(DSColor.textSecondary)
                Text(verbatim: day.formatted(.dateTime.day()))
                    .font(DSFont.callout.weight(isToday ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(isToday ? DSColor.onFlame : DSColor.textPrimary)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isToday ? DSColor.flame : .clear))
            }
            .frame(width: 46)
            VStack(alignment: .leading, spacing: 5) {
                track(tasks, isToday: isToday)
                ForEach(shown) { task in
                    HStack(spacing: DSSpace.s) {
                        Drawing(task.drawing, size: 15).opacity(task.isDone ? 0.45 : 1)
                        Text(verbatim: task.title)
                            .strikethrough(task.isDone)
                            .foregroundStyle(task.isDone ? DSColor.textSecondary : DSColor.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if task.id == shown.last?.id, tasks.count > shown.count {
                            Text("cal.more \(tasks.count - shown.count)").foregroundStyle(DSColor.textSecondary)
                        }
                    }
                    .font(DSFont.footnote)
                }
            }
        }
        .padding(.vertical, DSSpace.m)
        .frame(minHeight: 70, alignment: .top)
        .contentShape(Rectangle())
    }

    private func track(_ tasks: [AgendaTask], isToday: Bool) -> some View {
        func place(_ minute: Int) -> Double { min(1, max(0, Double(minute - 420) / 960)) }
        return GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(DSColor.surfaceMuted)
                ForEach(tasks.filter { $0.start != nil }) { task in
                    let left = place(task.start ?? 0)
                    let right = place((task.start ?? 0) + task.minutes)
                    Capsule().fill(TaskColour.color(task.color)).opacity(task.isDone ? 0.4 : 1)
                        .frame(width: max(5, (right - left) * width - 1))
                        .offset(x: min(left * width, width - 5))
                }
                if isToday {
                    let minute = PlannerLogic.minuteOfDay(Date(), calendar: .current)
                    Rectangle().fill(DSColor.textPrimary).frame(width: 2).offset(x: place(minute) * width)
                }
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// The month, then the tasks of the chosen day.
private struct MonthGrid: View {
    @Bindable var model: AgendaModel
    let onOpen: (Date) -> Void
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    private var days: [Date] {
        let calendar = Calendar.current
        guard let month = calendar.dateInterval(of: .month, for: model.day) else { return [] }
        let before = RepeatRule.weekday(of: month.start, calendar: calendar)
        let count = calendar.range(of: .day, in: .month, for: model.day)?.count ?? 30
        let cells = (before + count + 6) / 7 * 7
        return (0..<cells).compactMap { calendar.date(byAdding: .day, value: $0 - before, to: month.start) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.m) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(0..<7, id: \.self) { day in
                    Text(verbatim: Weekdays.letter(day)).font(.caption).foregroundStyle(DSColor.textSecondary)
                }
                ForEach(days, id: \.self) { day in
                    DayCell(
                        day: day, isSelected: Calendar.current.isDate(day, inSameDayAs: model.day),
                        hasTasks: !model.tasks(on: day).isEmpty,
                        isOutside: !Calendar.current.isDate(day, equalTo: model.day, toGranularity: .month)) {
                        withAnimation(DSMotion.calm) { model.show(day) }
                    }
                }
            }
            .padding(.horizontal, -DSSpace.s)
            Rectangle().fill(DSColor.separator).frame(height: 1)
            Button { onOpen(model.day) } label: {
                HStack {
                    Text(verbatim: model.day.formatted(.dateTime.weekday(.wide).day()).withCapital).font(DSFont.headline)
                    Drawing("r", .line, size: 16)
                    Spacer()
                }
                .foregroundStyle(DSColor.textPrimary)
                .frame(minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if model.tasks(on: model.day).isEmpty {
                Text("cal.empty").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
            }
            ForEach(model.tasks(on: model.day)) { task in
                AgendaTaskRow(
                    task: task, isCurrent: false,
                    onOpen: { onOpen(model.day) },
                    onToggle: { model.toggleDone(task.id) },
                    onSlide: { model.isHeld = $0 },
                    onMinutes: { model.setMinutes(task.id, $0) })
            }
        }
    }
}
