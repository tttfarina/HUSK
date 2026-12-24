import SwiftUI
import PrioritizationCore
import TaskCore

/// The lists. The open one is a sheet lying on the others, whose names stick out below. Changing list lifts the sheet
/// away. One writes directly on the sheet.
struct ListsView: View {
    @Bindable var model: ListsModel
    @Bindable var courses: CoursesModel
    let onStart: (String, Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var naming: Naming?
    @State private var name = ""

    enum Naming: Identifiable {
        case newList, rename
        var id: Self { self }
    }

    /// How much of the other lists is seen below the sheet.
    private static let ledge: CGFloat = 84

    var body: some View {
        ZStack(alignment: .bottom) {
            tabs
            ZStack {
                ListSheet(model: model, courses: courses, onStart: onStart, onNaming: ask)
                    .id(model.tab)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .modifier(active: SheetLift(scale: 0.965), identity: SheetLift()),
                        removal: .modifier(active: SheetLift(lift: 1), identity: SheetLift())))
                    // The sheet that leaves passes over the new one.
                    .zIndex(-Double(model.turn))
            }
            .padding(.bottom, Self.ledge)
        }
        .animation(.timingCurve(0.4, 0.1, 0.3, 1, duration: 0.4), value: model.tab)
        .background(DSColor.background.ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .light), trigger: model.tab)
        .overlay { FlightLayer(flights: courses.flights) }
        .alert(naming == .rename ? Text("lists.rename") : Text("lists.new"), isPresented: isNaming) {
            TextField(text: $name) { Text("lists.namePlaceholder") }
            Button("cal.close", role: .cancel) {}
            Button("lists.save") {
                if naming == .rename { model.rename(name) } else { model.createList(name) }
            }
        }
    }

    private var isNaming: Binding<Bool> {
        Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
    }

    private func ask(_ value: Naming) {
        name = value == .rename ? model.name : ""
        naming = value
    }

    // MARK: The other lists

    private var tabs: some View {
        let others = model.tabs.filter { $0.tab != model.tab }
        let half = (others.count + 1) / 2
        return VStack(spacing: 0) {
            row(Array(others.prefix(half)), tint: 0.13, hasPlus: false).zIndex(1)
            row(Array(others.dropFirst(half)), tint: 0.27, hasPlus: true)
        }
        .padding(.horizontal, DSSpace.m)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func row(_ infos: [ListTabInfo], tint: Double, hasPlus: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(infos) { info in
                    Button { model.select(info.tab) } label: {
                        HStack(spacing: 5) {
                            Text(verbatim: info.name)
                            if info.count > 0 {
                                Text(verbatim: "\(info.count)").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                            }
                        }
                        .modifier(TabShape(tint: tint))
                    }
                    .buttonStyle(.plain)
                }
                if hasPlus {
                    Button { ask(.newList) } label: { Drawing("plus", .line, size: 18).modifier(TabShape(tint: tint)) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("lists.new"))
                }
            }
        }
        .frame(height: 42)
    }

    private struct TabShape: ViewModifier {
        let tint: Double

        func body(content: Content) -> some View {
            content
                .font(DSFont.callout)
                .foregroundStyle(DSColor.textPrimary)
                .padding(.horizontal, 15)
                .frame(maxHeight: .infinity)
                // Goes up under the sheet: only the rounded foot of the tab is seen.
                .background(
                    UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16, style: .continuous)
                        .fill(DSColor.sheet)
                        .overlay(
                            UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16, style: .continuous)
                                .fill(DSColor.flame.opacity(tint)))
                        .padding(.top, -20))
                .contentShape(Rectangle())
        }
    }
}

private struct SheetLift: ViewModifier {
    var scale: CGFloat = 1
    var lift: CGFloat = 0

    func body(content: Content) -> some View {
        content.scaleEffect(scale).rotationEffect(.degrees(-1.5 * lift)).offset(y: -1000 * lift)
    }
}

/// The open list: its name, a line to write on, what it holds.
private struct ListSheet: View {
    let model: ListsModel
    let courses: CoursesModel
    let onStart: (String, Int) -> Void
    let onNaming: (ListsView.Naming) -> Void
    /// The list this sheet was made for: a sheet that leaves keeps showing it.
    @State private var tab: ListTab
    @State private var openedNote: NotePage?
    @State private var isScanning = false

    init(
        model: ListsModel, courses: CoursesModel, onStart: @escaping (String, Int) -> Void,
        onNaming: @escaping (ListsView.Naming) -> Void
    ) {
        self.model = model
        self.courses = courses
        self.onStart = onStart
        self.onNaming = onNaming
        _tab = State(initialValue: model.tab)
    }

    private var isCourses: Bool { tab == .list(.shopping) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.simultaneousGesture(swipe)
            if isCourses {
                CoursesView(model: courses)
            } else {
                WritingLine(placeholder: placeholder) { model.add($0) }
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, DSSpace.xl)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(swipe)
            }
        }
        .padding(.horizontal, DSSpace.page)
        .padding(.top, DSSpace.s)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            shape.fill(DSColor.sheet).shadow(color: .black.opacity(0.1), radius: 16, y: 6).ignoresSafeArea(edges: .top))
        .sheet(item: $openedNote) { page in
            NoteEditor(page: page, onSave: { model.write($0, in: page.id) }, onDelete: { model.deleteNote(page.id) })
        }
        .fullScreenCover(isPresented: $isScanning) {
            PaperScanner { lines in
                isScanning = false
                if !lines.isEmpty { model.addAll(lines) }
            }
            .ignoresSafeArea()
        }
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: 30, bottomTrailingRadius: 30, style: .continuous)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            if isCourses, courses.page != .prepare {
                Button { courses.goBack() } label: {
                    Drawing("l", .line, size: 21).frame(width: 40, height: DSMetrics.minTap, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("cal.previous"))
            }
            Text(verbatim: title)
                .font(DSFont.screenTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: DSSpace.s)
            if isCourses, case .trip = courses.page { BasketButton(model: courses) }
            Menu { menu } label: {
                Drawing("dots", .line, size: 21)
                    .frame(width: DSMetrics.minTap, height: DSMetrics.minTap, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("lists.more"))
        }
        .foregroundStyle(DSColor.textPrimary)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private var title: String {
        if isCourses, let title = courses.title { return title }
        return model.tabs.first { $0.tab == tab }?.name ?? ""
    }

    private var placeholder: LocalizedStringKey {
        switch tab {
        case .routines: return "lists.write.routine"
        case .notes: return "lists.write.note"
        default: return "lists.write.here"
        }
    }

    private var isTasks: Bool {
        switch tab {
        case .list(.shopping), .routines, .notes: return false
        default: return true
        }
    }

    @ViewBuilder
    private var menu: some View {
        if isCourses { CoursesMenu(model: courses) }
        if isTasks {
            if PaperScanner.isAvailable {
                Button("lists.scan", systemImage: "text.viewfinder") { isScanning = true }
            }
            if tab != .list(.mind) { Button("lists.toMyDay", systemImage: "calendar") { model.addListToToday() } }
            if !model.done(in: tab).isEmpty { Button("lists.clearDone", systemImage: "checkmark") { model.clearDone() } }
        }
        if isTasks || isCourses {
            let text = isCourses
                ? courses.sharedText
                : ([title] + model.open(in: tab).map { "- \($0.title)" }).joined(separator: "\n")
            ShareLink(item: text) { Label("lists.share", systemImage: "square.and.arrow.up") }
            Divider()
            Button("lists.rename", systemImage: "pencil") { onNaming(.rename) }
            if ListStore.canRemove(tab) {
                Button("lists.remove", systemImage: "trash", role: .destructive) { model.removeList() }
            }
        }
        Button("lists.new", systemImage: "plus") { onNaming(.newList) }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .routines: RoutinesView(model: model, onStart: onStart)
        case .notes: NotePages(model: model) { openedNote = $0 }
        default: TaskLines(model: model, tab: tab)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { value in
            let move = value.translation
            guard !model.isSwiping, abs(move.width) > 60, abs(move.width) > abs(move.height) * 1.6 else { return }
            model.turnPage(move.width < 0 ? 1 : -1)
        }
    }
}

/// The line one writes on: an accent cursor, then the keyboard. It stays open to write several things in a row.
struct WritingLine: View {
    let placeholder: LocalizedStringKey
    var onChange: (String) -> Void = { _ in }
    let onAdd: (String) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: DSSpace.s) {
            Capsule().fill(DSColor.flame).frame(width: 2, height: 22).opacity(isFocused ? 0 : 1)
            TextField(text: $text) { Text(placeholder) }
                .font(DSFont.body)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit(send)
                .onChange(of: text) { _, new in onChange(new) }
            if !text.isEmpty {
                Button(action: send) {
                    Drawing("plus", .line, size: 20).frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("cal.add"))
            }
        }
        .foregroundStyle(DSColor.textPrimary)
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }

    private func send() {
        let written = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !written.isEmpty else { return }
        text = ""
        onAdd(written)
        isFocused = true
    }
}
