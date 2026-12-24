import SwiftUI
import ShoppingCore

/// What is on the "Courses" sheet: the days, always, then the list being prepared, a planned trip, or the past ones.
struct CoursesView: View {
    @Bindable var model: CoursesModel

    @State private var showsLists = false
    @State private var typed = ""
    @State private var opened: OpenedList?
    @State private var isCreating = false

    /// A dish or a list opened in full, maybe directly on "which day".
    struct OpenedList: Identifiable {
        let id: UUID
        var plans = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CourseStrip(model: model)
            if model.isMoving {
                Text("courses.touchDay").font(DSFont.subheadline.weight(.medium)).frame(minHeight: 34)
            }
            if model.page != .past {
                WritingLine(placeholder: "courses.write", onChange: { typed = $0 }) { model.add($0) }
                suggestions
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch model.page {
                    case .prepare: preparation
                    case .trip: if let trip = model.openTrip { TripContent(model: model, trip: trip) }
                    case .past: PastTrips(model: model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, DSSpace.xl)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(DSColor.textPrimary)
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .animation(DSMotion.settle, value: model.page)
        .animation(DSMotion.settle, value: model.prepared)
        .animation(DSMotion.settle, value: model.edited)
        .sheet(item: $opened) { list in ReadyListSheet(model: model, id: list.id, plans: list.plans) }
        .sheet(isPresented: $isCreating) {
            NewReadyList(model: model, isDish: !showsLists) { id in
                isCreating = false
                // After the first sheet has gone: two cannot be open together.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { opened = OpenedList(id: id) }
            }
        }
    }

    // MARK: Suggestions while typing

    @ViewBuilder
    private var suggestions: some View {
        let key = ProductCatalog.key(typed)
        if key.count >= 2 {
            let cards = Array(model.ready.filter { !$0.isIn && ProductCatalog.key($0.name).contains(key) }.prefix(2))
            let products = ProductCatalog.suggestions(for: typed, french: L10n.isFrench)
            if !cards.isEmpty || !products.isEmpty {
                VStack(spacing: 0) {
                    ForEach(cards) { card in
                        suggestion(Text(verbatim: card.name), detail: Text("courses.count \(card.neededCount)"), icon: {
                            ReadyPicture(card: card, size: 34)
                        }) { model.toggle(card) }
                    }
                    ForEach(products, id: \.self) { product in
                        suggestion(Text(verbatim: product), detail: nil, icon: {
                            Drawing(ProductCatalog.drawing(for: product), size: 24)
                        }) { model.add(product) }
                    }
                }
                .padding(.horizontal, DSSpace.m)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DSColor.surfaceMuted))
            }
        }
    }

    private func suggestion<Icon: View>(
        _ title: Text, detail: Text?, @ViewBuilder icon: () -> Icon, action: @escaping () -> Void
    ) -> some View {
        let picture = icon()
        return Button(action: action) {
            HStack(spacing: DSSpace.m) {
                picture.frame(width: 36)
                title.font(DSFont.callout.weight(.medium))
                Spacer(minLength: 0)
                detail?.font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                Drawing("plus", .line, size: 18)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: The list being prepared

    @ViewBuilder
    private var preparation: some View {
        HStack(spacing: DSSpace.xl) {
            choice("courses.dishes", isOn: !showsLists) { showsLists = false }
            choice("courses.lists", isOn: showsLists) { showsLists = true }
        }
        plates
        ForEach(model.ready.filter(\.isIn)) { card in chosen(card) }
        ProductLines(model: model, lines: model.prepared)
        if model.prepared.isEmpty { PlannedTrips(model: model) }
        staples
        if !model.prepared.isEmpty { PlannedTrips(model: model) }
    }

    private func choice(_ title: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(DSFont.subheadline.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? DSColor.textPrimary : DSColor.textSecondary)
                .frame(minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var plates: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 2) {
                ForEach(model.ready.filter { $0.isDish != showsLists }) { card in plate(card) }
                Button { isCreating = true } label: {
                    VStack(spacing: DSSpace.xs) {
                        Drawing("plus", .line, size: 20)
                            .frame(width: 50, height: 50)
                            .overlay(
                                Circle().strokeBorder(DSColor.control, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])))
                            .padding(5)
                        Text("courses.new").font(DSFont.footnote)
                    }
                    .foregroundStyle(DSColor.textSecondary)
                    .frame(width: 78)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, -DSSpace.s)
        .padding(.bottom, DSSpace.s)
    }

    private func plate(_ card: ReadyCard) -> some View {
        Button { model.toggle(card) } label: {
            VStack(spacing: DSSpace.xs) {
                ReadyPicture(card: card, size: 60, isTaken: card.isIn)
                Text(verbatim: card.name).font(DSFont.footnote).lineLimit(2).multilineTextAlignment(.center)
            }
            .frame(width: 78)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(card.isIn ? .isSelected : [])
        .contextMenu {
            Button("courses.see", systemImage: "eye") { opened = OpenedList(id: card.id) }
            if card.isDish {
                Button("courses.plan", systemImage: "calendar") { opened = OpenedList(id: card.id, plans: true) }
            }
            Button("cal.delete", systemImage: "trash", role: .destructive) { model.delete(card) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: card.isIn)
    }

    private func chosen(_ card: ReadyCard) -> some View {
        HStack(spacing: DSSpace.s) {
            Button { opened = OpenedList(id: card.id) } label: {
                HStack(spacing: DSSpace.s) {
                    Text(verbatim: card.name).font(DSFont.callout)
                    Text("courses.seeShort").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if card.isDish {
                ServingsStepper(card: card) { model.setServings(card, $0) }
            } else {
                Text("courses.count \(card.neededCount)").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var staples: some View {
        let staples = model.staples
        if !staples.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("courses.staples").font(DSFont.footnote).frame(minHeight: 26)
                FlowLayout(spacing: DSSpace.l) {
                    ForEach(staples, id: \.self) { name in
                        Button { model.add(name) } label: {
                            HStack(spacing: 7) {
                                Drawing(ProductCatalog.drawing(for: name), size: 20)
                                Text(verbatim: name).font(DSFont.subheadline)
                            }
                            .frame(minHeight: DSMetrics.minTap)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .foregroundStyle(DSColor.textSecondary)
            .padding(.top, DSSpace.l)
        }
    }

    // MARK: Foot

    @ViewBuilder
    private var foot: some View {
        if model.page == .prepare, !model.prepared.isEmpty {
            BigButton(title: Text(verbatim: model.validateTitle)) { model.validate() }
        } else if let trip = model.openTrip, trip.products.contains(where: \.isChecked) {
            BigButton(title: Text("courses.finish")) { model.finish(trip) }
        }
    }
}

struct BigButton: View {
    let title: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title
                .font(DSFont.callout.weight(.medium))
                .foregroundStyle(DSColor.onAccent)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(DSColor.accent))
        }
        .buttonStyle(.plain)
        .padding(.vertical, DSSpace.m)
    }
}

/// A plate, or up to three objects for a list. A dish already taken leaves an empty plate.
struct ReadyPicture: View {
    let card: ReadyCard
    let size: CGFloat
    var isTaken = false

    var body: some View {
        if card.isDish {
            Drawing(isTaken ? "vid" : card.drawing, .dish, size: size)
        } else {
            let drawings = card.drawings
            ZStack {
                ForEach(Array(drawings.enumerated()), id: \.offset) { index, drawing in
                    Drawing(drawing, size: size * (drawings.count == 1 ? 0.55 : 0.44))
                        .offset(place(index, of: drawings.count))
                }
            }
            .opacity(isTaken ? 0.28 : 1)
            .frame(width: size, height: size)
        }
    }

    private func place(_ index: Int, of count: Int) -> CGSize {
        guard count > 1 else { return .zero }
        let side = size * 0.23
        if count == 2 { return CGSize(width: index == 0 ? -side : side, height: 0) }
        return [
            CGSize(width: -side, height: side * 0.8), CGSize(width: side, height: side * 0.8),
            CGSize(width: 0, height: -side)
        ][index]
    }
}

struct ServingsStepper: View {
    let card: ReadyCard
    let onChange: (Int) -> Void

    var body: some View {
        StepLine(
            text: String(localized: "courses.servings \(card.servings)"),
            canLess: card.servings > ReadyList.servingsRange.lowerBound,
            canMore: card.servings < ReadyList.servingsRange.upperBound) { onChange(card.servings + $0) }
    }
}

/// - text +
struct StepLine: View {
    let text: String
    var canLess = true
    var canMore = true
    let onStep: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button("less", -1).disabled(!canLess).opacity(canLess ? 1 : 0.3)
            Text(verbatim: text).font(DSFont.subheadline.weight(.medium).monospacedDigit()).frame(minWidth: 58)
            button("plus", 1).disabled(!canMore).opacity(canMore ? 1 : 0.3)
        }
        .background(Capsule().fill(DSColor.surfaceMuted).frame(height: 36))
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: text))
        .accessibilityAdjustableAction { onStep($0 == .increment ? 1 : -1) }
        .sensoryFeedback(.selection, trigger: text)
    }

    private func button(_ drawing: String, _ step: Int) -> some View {
        Button { onStep(step) } label: {
            Drawing(drawing, .line, size: 16)
                .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
