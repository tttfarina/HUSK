import SwiftUI
import PrioritizationCore
import TaskCore

/// The lines of a list. What matters is written larger; touching the drawing changes its size.
struct TaskLines: View {
    let model: ListsModel
    let tab: ListTab

    @State private var turn = 0
    @State private var showsDone = false
    @State private var renamed: ListLine?
    @State private var name = ""

    var body: some View {
        let open = model.open(in: tab)
        let done = model.done(in: tab)
        VStack(alignment: .leading, spacing: 0) {
            if open.isEmpty {
                Text("lists.empty").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
                    .frame(minHeight: 60)
            }
            ForEach(open) { line in row(line) }
            ideas
            if !done.isEmpty { finished(done) }
        }
        .animation(DSMotion.settle, value: open)
        .animation(DSMotion.settle, value: showsDone)
        .sensoryFeedback(.selection, trigger: open.map(\.level))
        .alert(Text("lists.renameLine"), isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } })) {
            TextField(text: $name) { Text("cal.name") }
            Button("cal.close", role: .cancel) {}
            Button("lists.save") { if let renamed { model.rename(renamed, name) } }
        }
    }

    private func row(_ line: ListLine) -> some View {
        SlidingRow(
            isHeld: { model.isSwiping = $0 },
            onRight: { model.plan(line, inDays: 0) }, onLeft: { model.plan(line, inDays: 1) }) {
            LineView(line: line, onToggle: { model.toggle(line) }, onSize: line.isNote ? nil : {
                model.setLevel(line, ListStore.next(after: line.level))
            })
        }
        .contextMenu { menu(line) }
        .accessibilityAction(named: Text("day.today")) { model.plan(line, inDays: 0) }
        .accessibilityAction(named: Text("day.tomorrow")) { model.plan(line, inDays: 1) }
        .transition(.opacity)
    }

    @ViewBuilder
    private func menu(_ line: ListLine) -> some View {
        Button("day.today", systemImage: "sun.max") { model.plan(line, inDays: 0) }
        Button("day.tomorrow", systemImage: "arrow.right") { model.plan(line, inDays: 1) }
        if let phone = Self.phone(in: line.title) { Link(destination: phone) { Label("lists.call", systemImage: "phone") } }
        if !line.isNote {
            Picker(selection: Binding(get: { line.level }, set: { model.setLevel(line, $0) })) {
                ForEach(PriorityLevel.displayOrder) { level in
                    Text(L10n.key("lists.level.\(level.rawValue)")).tag(level)
                }
            } label: {
                Label("lists.level", systemImage: "textformat.size")
            }
            .pickerStyle(.menu)
        }
        Menu {
            ForEach(targets) { info in Button { model.move(line, to: info) } label: { Text(verbatim: info.name) } }
        } label: {
            Label("lists.move", systemImage: "folder")
        }
        Button("lists.renameLine", systemImage: "pencil") {
            name = line.title
            renamed = line
        }
        Button("cal.delete", systemImage: "trash", role: .destructive) { model.delete(line) }
    }

    private var targets: [ListTabInfo] {
        model.tabs.filter { info in
            guard info.tab != tab else { return false }
            switch info.tab {
            case .custom, .list(.todo), .list(.home), .list(.work): return true
            default: return false
            }
        }
    }

    /// A phone number written in the line.
    private static func phone(in text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
        let match = detector?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        return match?.phoneNumber.flatMap { URL(string: "tel:" + $0.filter { $0.isNumber || $0 == "+" }) }
    }

    // MARK: Ideas

    @ViewBuilder
    private var ideas: some View {
        let all = available
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("lists.ideas").font(DSFont.footnote)
                    Spacer()
                    if all.count > 3 {
                        Button { turn += 1 } label: {
                            Drawing("ref", .line, size: 17).frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("lists.ideas.more"))
                    }
                }
                .frame(minHeight: DSMetrics.minTap)
                ForEach(ListIdea.page(of: all, turn: turn, size: 3)) { idea in
                    let title = L10n.string(idea.titleKey)
                    Button { model.keep(title, minutes: idea.minutes) } label: {
                        HStack(spacing: DSSpace.m) {
                            Drawing(TaskDrawing.guess(title), size: 20).opacity(0.6)
                            Text(verbatim: title).font(DSFont.callout)
                            Spacer(minLength: 0)
                            if let minutes = idea.minutes {
                                Text(verbatim: PlannerFormat.minutes(minutes)).font(DSFont.footnote)
                            }
                        }
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(DSColor.textSecondary)
            .padding(.top, DSSpace.l)
        }
    }

    /// Written in advance, never presented as coming from the assistant.
    private var available: [ListIdea] {
        guard case .list(let list) = tab else { return [] }
        let present = Set((model.open(in: tab) + model.done(in: tab)).map { $0.title.localizedLowercase })
        return ListIdea.all(for: list).filter { !present.contains(L10n.string($0.titleKey).localizedLowercase) }
    }

    // MARK: Done

    @ViewBuilder
    private func finished(_ lines: [ListLine]) -> some View {
        Button { showsDone.toggle() } label: {
            HStack(spacing: DSSpace.xs) {
                Text("lists.done \(lines.count)")
                Drawing("cv", .line, size: 15).rotationEffect(.degrees(showsDone ? 180 : 0))
            }
            .font(DSFont.subheadline)
            .foregroundStyle(DSColor.textSecondary)
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, DSSpace.m)
        if showsDone {
            ForEach(lines) { line in
                LineView(line: line, onToggle: { model.toggle(line) }, onSize: nil)
                    .contextMenu { Button("cal.delete", systemImage: "trash", role: .destructive) { model.delete(line) } }
            }
        }
    }
}

private struct LineView: View {
    let line: ListLine
    let onToggle: () -> Void
    let onSize: (() -> Void)?

    private var level: PriorityLevel { line.isDone ? .low : line.level }
    private var font: Font {
        switch level {
        case .high: return .system(.title2, weight: .regular)
        case .medium: return .system(.body)
        case .low: return .system(.subheadline)
        }
    }

    var body: some View {
        HStack(spacing: DSSpace.m) {
            Button { onSize?() } label: {
                Drawing(line.drawing, size: level == .high ? 25 : level == .medium ? 20 : 17)
                    .frame(width: 28, alignment: .leading)
                    .frame(minHeight: DSMetrics.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(onSize == nil)
            .accessibilityLabel(Text("lists.level"))
            .accessibilityValue(Text(L10n.key("lists.level.\(line.level.rawValue)")))
            Button(action: onToggle) {
                HStack(spacing: DSSpace.m) {
                    Text(verbatim: line.title)
                        .font(font)
                        .strikethrough(line.isDone)
                        .foregroundStyle(level == .low ? DSColor.textSecondary : DSColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    CheckRing(isDone: line.isDone)
                }
                .frame(minHeight: level == .high ? 58 : 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(line.isDone ? .isSelected : [])
        }
        .sensoryFeedback(.success, trigger: line.isDone) { _, isDone in isDone }
    }
}

/// A row that slides: right = today, left = tomorrow. Short slides come back.
private struct SlidingRow<Content: View>: View {
    let isHeld: (Bool) -> Void
    let onRight: () -> Void
    let onLeft: () -> Void
    @ViewBuilder let content: Content

    @State private var offset: CGFloat = 0
    /// Where the finger of the present gesture landed. The direction is decided once for each gesture.
    @State private var start: CGPoint?
    @State private var isSideways = false
    /// Goes back to false even when the scroll takes the gesture away.
    @GestureState private var isSliding = false
    private static var reach: CGFloat { 100 }

    var body: some View {
        content
            .background(DSColor.sheet)
            .offset(x: offset)
            .background { if offset != 0 { hint } }
            .clipped()
            .simultaneousGesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { value in
                        let move = value.translation
                        if start != value.startLocation {
                            start = value.startLocation
                            isSideways = abs(move.width) > abs(move.height) * 1.4
                            isHeld(isSideways)
                        }
                        if isSideways { offset = move.width }
                    }
                    .onEnded { value in
                        let went = isSideways && abs(value.translation.width) >= Self.reach
                        let isRight = value.translation.width > 0
                        letGo()
                        if went { isRight ? onRight() : onLeft() }
                    }
                    .updating($isSliding) { _, state, _ in state = true })
            .onChange(of: isSliding) { _, sliding in if !sliding { letGo() } }
            .sensoryFeedback(.impact(weight: .light), trigger: abs(offset) >= Self.reach) { _, reached in reached }
    }

    private func letGo() {
        start = nil
        if offset != 0 { withAnimation(DSMotion.settle) { offset = 0 } }
        // After the gesture of the sheet, which ends at the same time.
        DispatchQueue.main.async { isHeld(false) }
    }

    private var hint: some View {
        let isReached = abs(offset) >= Self.reach
        return Text(offset > 0 ? "day.today" : "day.tomorrow")
            .font(DSFont.subheadline.weight(isReached ? .semibold : .regular))
            .foregroundStyle(isReached ? DSColor.textPrimary : DSColor.textSecondary)
            .padding(.horizontal, DSSpace.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: offset > 0 ? .leading : .trailing)
            .background(isReached ? DSColor.flame.opacity(0.34) : DSColor.surfaceMuted)
    }
}
