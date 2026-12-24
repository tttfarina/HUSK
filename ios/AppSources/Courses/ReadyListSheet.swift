import SwiftUI
import ShoppingCore

/// A dish or a list, in full: everything can be changed in place.
struct ReadyListSheet: View {
    let model: CoursesModel
    let id: UUID

    @State private var plans: Bool
    @State private var name = ""
    @State private var edited: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.recipeActions) private var actions

    init(model: CoursesModel, id: UUID, plans: Bool) {
        self.model = model
        self.id = id
        _plans = State(initialValue: plans)
    }

    var body: some View {
        if let card = model.ready.first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ReadyPicture(card: card, size: card.isDish ? 190 : 110)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DSSpace.l)
                    TextField(text: $name) { Text("lists.namePlaceholder") }
                        .font(DSFont.title)
                        .submitLabel(.done)
                        .onSubmit { rename(card) }
                    if card.isDish { portions(card) }
                    products(card)
                    if !card.steps.isEmpty { steps(card) }
                }
                .padding(.horizontal, DSSpace.page)
                .padding(.bottom, DSSpace.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { foot(card) }
            .foregroundStyle(DSColor.textPrimary)
            .background(DSColor.sheet.ignoresSafeArea())
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Drawing("x", .line, size: 19).frame(width: 52, height: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(DSColor.textSecondary)
                .accessibilityLabel(Text("cal.close"))
            }
            .animation(DSMotion.settle, value: edited)
            .animation(DSMotion.settle, value: plans)
            .onAppear { name = card.name }
            .onDisappear { rename(card) }
        }
    }

    private func rename(_ card: ReadyCard) {
        let new = name.trimmingCharacters(in: .whitespaces)
        if !new.isEmpty, new != card.name { model.edit(id) { $0.name = String(new.prefix(ShoppingLimits.nameMaxLength)) } }
    }

    private func portions(_ card: ReadyCard) -> some View {
        HStack {
            Text(verbatim: PlannerFormat.minutes(card.minutes))
                .font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
            Spacer()
            ServingsStepper(card: card) { model.setServings(card, $0) }
        }
    }

    private func title(_ key: LocalizedStringKey) -> some View {
        Text(key).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary).padding(.top, DSSpace.xl)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Products

    @ViewBuilder
    private func products(_ card: ReadyCard) -> some View {
        title(card.isDish ? "courses.ingredients" : "courses.products")
        ForEach(card.lines) { line in
            row(line, of: card)
            if edited == line.id {
                AmountEditor(
                    name: line.name, kind: line.kind, amount: card.quantities[line.id] ?? line.amount,
                    onAmount: { model.setLineAmount(line.id, of: card, $0) },
                    onKind: { kind in model.editLine(line.id, of: id) { $0.kind = kind } },
                    onRemove: { model.edit(id) { list in list.lines.removeAll { $0.id == line.id } } })
            }
        }
        WritingLine(placeholder: card.isDish ? "courses.addIngredient" : "courses.addProduct") {
            model.addLine($0, to: card)
        }
    }

    /// Unticked = already at home: it is not bought.
    private func row(_ line: ReadyLine, of card: ReadyCard) -> some View {
        HStack(spacing: DSSpace.m) {
            Button { model.editLine(line.id, of: id) { $0.isAtHome.toggle() } } label: {
                HStack(spacing: DSSpace.m) {
                    Drawing(ProductCatalog.drawing(for: line.name), size: 19)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: line.name).font(DSFont.callout)
                        if line.isAtHome {
                            Text("courses.atHome").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                        } else if let kind = line.kind {
                            Text(verbatim: kind).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .opacity(line.isAtHome ? 0.6 : 1)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(line.isAtHome ? [] : .isSelected)
            Button { edited = edited == line.id ? nil : line.id } label: {
                QuantityPill(text: (card.quantities[line.id] ?? line.amount).text(french: L10n.isFrench))
            }
            .buttonStyle(.plain)
            CheckRing(isDone: !line.isAtHome).accessibilityHidden(true)
        }
    }

    // MARK: Steps

    @ViewBuilder
    private func steps(_ card: ReadyCard) -> some View {
        title("courses.steps")
        ForEach(Array(card.steps.enumerated()), id: \.element.id) { index, step in
            HStack(alignment: .firstTextBaseline, spacing: DSSpace.m) {
                Text(verbatim: "\(index + 1)").foregroundStyle(DSColor.textSecondary)
                Text(verbatim: step.text).frame(maxWidth: .infinity, alignment: .leading)
                if step.minutes > 0 {
                    Button {
                        dismiss()
                        actions.start(card.name, step.minutes)
                    } label: {
                        HStack(spacing: 5) {
                            Drawing("hrs", .line, size: 15)
                            Text(verbatim: PlannerFormat.minutes(step.minutes)).font(DSFont.footnote)
                        }
                        .foregroundStyle(DSColor.textPrimary)
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("courses.startStep \(step.minutes)"))
                }
            }
            .font(DSFont.callout)
            .padding(.vertical, DSSpace.xs)
        }
    }

    // MARK: Foot

    private func foot(_ card: ReadyCard) -> some View {
        VStack(spacing: 0) {
            if plans { days(card) }
            HStack(spacing: DSSpace.l) {
                if card.isDish {
                    Button { plans.toggle() } label: {
                        Text("courses.planShort").font(DSFont.callout).frame(maxWidth: .infinity, minHeight: 50)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                BigButton(title: Text(card.isIn ? "courses.takeAll" : "courses.addAll")) {
                    dismiss()
                    model.toggle(card)
                }
                .disabled(card.neededCount == 0 && !card.isIn)
            }
        }
        .padding(.horizontal, DSSpace.page)
        .background(DSColor.sheet)
    }

    private func days(_ card: ReadyCard) -> some View {
        let today = Calendar.current.startOfDay(for: Date())
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                Button {
                    dismiss()
                    actions.plan(card.name, max(card.minutes, 5), day)
                } label: {
                    VStack(spacing: 1) {
                        Text(verbatim: day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption).foregroundStyle(DSColor.textSecondary)
                        Text(verbatim: day.formatted(.dateTime.day())).font(DSFont.body.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: day.formatted(.dateTime.weekday(.wide).day())))
            }
        }
        .transition(.opacity)
    }
}

/// What a recipe asks of the calendar.
struct RecipeActions {
    /// Name, minutes: starts now.
    var start: (String, Int) -> Void = { _, _ in }
    /// Name, minutes, day: the dish is cooked that day.
    var plan: (String, Int, Date) -> Void = { _, _, _ in }
}

private struct RecipeActionsKey: EnvironmentKey {
    static let defaultValue = RecipeActions()
}

extension EnvironmentValues {
    var recipeActions: RecipeActions {
        get { self[RecipeActionsKey.self] }
        set { self[RecipeActionsKey.self] = newValue }
    }
}
