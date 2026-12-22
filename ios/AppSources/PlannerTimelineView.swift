import SwiftUI
import PlannerCore

/// The vertical day: hours on the left, blocks on the right, a "now" marker.
struct PlannerTimelineView: View {
    let model: PlannerViewModel
    let now: Date
    let onOpen: (PlannerBlock, BlockStatus) -> Void
    let onEdit: (PlannerBlock) -> Void

    /// Points per minute, scaled with Dynamic Type so large text keeps readable blocks.
    @ScaledMetric(relativeTo: .body) private var pointsPerMinute: CGFloat = 1.2
    @ScaledMetric(relativeTo: .body) private var minBlockHeight: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var typeSize

    private let gutterWidth: CGFloat = 56
    private let columnSpacing: CGFloat = 4

    var body: some View {
        let range = model.visibleRange
        let geometry = TimelineGeometry(
            range: range, pointsPerMinute: Double(pointsPerMinute), minBlockHeight: Double(minBlockHeight))
        let placements = ColumnLayout.place(model.blocks)

        ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    hourGrid(range)
                    GeometryReader { area in
                        ForEach(model.blocks) { block in
                            if let placement = placements[block.id] {
                                cell(block, placement, geometry, areaWidth: area.size.width)
                            }
                        }
                    }
                    .padding(.leading, gutterWidth)
                    nowMarker(geometry)
                }
                .frame(height: CGFloat(geometry.totalHeight))
                .padding(.vertical, 8)
            }
            .task(id: model.selectedDay) {
                proxy.scrollTo(scrollTarget(range), anchor: .center)
            }
        }
    }

    private func scrollTarget(_ range: TimelineRange) -> Int {
        guard let minute = model.nowMinute(at: now) else { return range.startMinute }
        let hour = minute / 60 * 60
        return range.hourStarts.contains(hour) ? hour : range.startMinute
    }

    private func hourGrid(_ range: TimelineRange) -> some View {
        VStack(spacing: 0) {
            ForEach(range.hourStarts, id: \.self) { start in
                HStack(alignment: .top, spacing: 8) {
                    Text(model.date(atMinute: start), format: .dateTime.hour())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: gutterWidth - 8, alignment: .trailing)
                    VStack(spacing: 0) {
                        Divider()
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 60 * pointsPerMinute, alignment: .top)
                .id(start)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func nowMarker(_ geometry: TimelineGeometry) -> some View {
        if let minute = model.nowMinute(at: now), let y = geometry.markerY(atMinute: minute) {
            HStack(spacing: 0) {
                Circle().fill(Color.accentColor).frame(width: 10, height: 10)
                Rectangle().fill(Color.accentColor).frame(height: 2)
            }
            .padding(.leading, gutterWidth - 5)
            .offset(y: CGFloat(y) - 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("planner.now"))
            .allowsHitTesting(false)
        }
    }

    private func cell(_ block: PlannerBlock, _ placement: ColumnPlacement, _ geometry: TimelineGeometry, areaWidth: CGFloat) -> some View {
        let count = CGFloat(placement.columnCount)
        let width = max((areaWidth - columnSpacing * (count - 1)) / count, 0)
        let indent: CGFloat = placement.sharesColumn ? 14 : 0
        let x = CGFloat(placement.column) * (width + columnSpacing) + indent
        let y = CGFloat(geometry.y(forMinute: block.startMinute))
        let height = CGFloat(geometry.displayHeight(forMinutes: block.visibleEndMinute - block.startMinute))
        let status = model.status(of: block, at: now)
        return PlannerBlockCell(
            block: block,
            status: status,
            geometry: geometry,
            range: model.visibleRange,
            startText: PlannerFormat.time(model.date(atMinute: block.startMinute)),
            endText: PlannerFormat.time(model.date(atMinute: block.visibleEndMinute)),
            overlaps: model.overlappingIDs.contains(block.id),
            isCompact: height < 64 || typeSize.isAccessibilitySize,
            frame: CGRect(x: x, y: y, width: max(width - indent, 0), height: height),
            onOpen: { onOpen(block, status) },
            onEdit: { onEdit(block) },
            onMove: { minutes in model.move(id: block.id, byMinutes: minutes) },
            onToggleDone: { model.toggleDone(id: block.id) },
            onSkip: { model.skipToday(id: block.id) },
            onRestore: { model.restore(id: block.id) },
            onDelete: { model.requestDelete(id: block.id) }
        )
    }
}

/// A block with its gestures: tap, long press then drag (snapped to 5 minutes), and accessibility actions.
private struct PlannerBlockCell: View {
    let block: PlannerBlock
    let status: BlockStatus
    let geometry: TimelineGeometry
    let range: TimelineRange
    let startText: String
    let endText: String
    let overlaps: Bool
    let isCompact: Bool
    let frame: CGRect
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onMove: (Int) -> Void
    let onToggleDone: () -> Void
    let onSkip: () -> Void
    let onRestore: () -> Void
    let onDelete: () -> Void

    @GestureState private var dragPoints: CGFloat = 0
    @GestureState private var isLifted = false

    /// Where the block would land, shown live while dragging (already snapped).
    private var previewShift: CGFloat {
        let raw = geometry.minutes(forPoints: Double(dragPoints))
        let target = PlannerLogic.movedStart(
            from: block.startMinute, byMinutes: raw, duration: block.durationMinutes, in: range)
        return CGFloat(target - block.startMinute) * CGFloat(geometry.pointsPerMinute)
    }

    private var dragGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture())
            .updating($isLifted) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
            .updating($dragPoints) { value, state, _ in
                if case .second(true, let drag?) = value { state = drag.translation.height }
            }
            .onEnded { value in
                if case .second(true, let drag?) = value {
                    onMove(geometry.minutes(forPoints: Double(drag.translation.height)))
                }
            }
    }

    var body: some View {
        PlannerBlockView(
            block: block, status: status, startText: startText, endText: endText,
            isCompact: isCompact, isLifted: isLifted)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY + previewShift)
            .zIndex(isLifted ? 1 : 0)
            .onTapGesture(perform: onOpen)
            .gesture(dragGesture)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(a11yLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text(status == .done ? LocalizedStringKey("task.undone") : LocalizedStringKey("task.done")), onToggleDone)
            .accessibilityAction(named: Text(status == .toReplan ? LocalizedStringKey("planner.action.restore") : LocalizedStringKey("planner.action.skip"))) {
                status == .toReplan ? onRestore() : onSkip()
            }
            .accessibilityAction(named: Text("planner.action.move"), onEdit)
            .accessibilityAction(named: Text("task.delete"), onDelete)
            .contextMenu {
                Button(action: onEdit) { Label("task.edit", systemImage: "pencil") }
                Button(action: onToggleDone) {
                    Label(status == .done ? LocalizedStringKey("task.undone") : LocalizedStringKey("task.done"), systemImage: "checkmark.circle")
                }
                if status == .toReplan {
                    Button(action: onRestore) { Label("planner.action.restore", systemImage: "arrow.uturn.backward") }
                } else if status != .done {
                    Button(action: onSkip) { Label("planner.action.skip", systemImage: "arrow.uturn.forward") }
                }
                Button(role: .destructive, action: onDelete) { Label("task.delete", systemImage: "trash") }
            }
    }

    private var a11yLabel: Text {
        let state: String
        switch status {
        case .upcoming: state = String(localized: "planner.status.upcoming")
        case .current: state = String(localized: "planner.status.current")
        case .done: state = String(localized: "planner.status.done")
        case .toReplan: state = String(localized: "planner.status.toReplan")
        }
        let base = Text("planner.block.a11y \(block.title) \(startText) \(endText) \(PlannerFormat.minutes(block.durationMinutes)) \(state)")
        return overlaps ? base + Text(" ") + Text("planner.block.a11y.overlap") : base
    }
}
