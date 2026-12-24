import SwiftUI
import ShoppingCore

/// The products, by aisle when there are many. Each says how much and of what type.
struct ProductLines: View {
    let model: CoursesModel
    let lines: [ProductLine]
    var ticks = false

    var body: some View {
        let groups = ShopAisle.allCases.map { aisle in (aisle, lines.filter { $0.aisle == aisle }) }.filter { !$0.1.isEmpty }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groups, id: \.0) { aisle, products in
                if lines.count > 6 {
                    Text(L10n.key("aisle.\(aisle.rawValue)")).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                        .padding(.top, DSSpace.m)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(products) { line in product(line) }
            }
        }
    }

    @ViewBuilder
    private func product(_ line: ProductLine) -> some View {
        ProductRow(model: model, line: line, ticks: ticks)
            .contextMenu {
                if !line.isChecked {
                    Button("courses.quantity", systemImage: "slider.horizontal.3") { model.edited = line.id }
                }
                Button("courses.takeOut", systemImage: "trash", role: .destructive) { model.remove(line) }
            }
        if model.edited == line.id, !line.isChecked {
            AmountEditor(
                name: line.name, kind: line.kind, amount: line.amount, onAmount: { model.setAmount(line.id, $0) },
                onKind: { model.setKind(line.id, $0) }, onRemove: { model.remove(line) })
                .transition(.opacity)
        }
    }
}

private struct ProductRow: View {
    let model: CoursesModel
    let line: ProductLine
    let ticks: Bool

    var body: some View {
        HStack(spacing: DSSpace.m) {
            Button { model.touch(line) } label: {
                HStack(spacing: DSSpace.l) {
                    Drawing(line.drawing, size: 21).opacity(line.isChecked ? 0.45 : 1)
                        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).middle } action: {
                            model.flights.lines[line.id] = $0
                        }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: line.name).font(DSFont.body).strikethrough(line.isChecked)
                            .foregroundStyle(line.isChecked ? DSColor.textSecondary : DSColor.textPrimary)
                        if let kind = line.kind, !line.isChecked {
                            Text(verbatim: kind).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: line.kind == nil ? 46 : 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(ticks && line.isChecked ? Text("courses.inBasket") : Text(verbatim: line.quantity))
            if line.isChecked {
                Text(verbatim: line.quantity).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
            } else {
                Button { model.edited = model.edited == line.id ? nil : line.id } label: {
                    QuantityPill(text: line.quantity)
                }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("courses.quantity"))
                    .accessibilityValue(Text(verbatim: line.quantity))
            }
            if ticks {
                Button { model.touch(line) } label: { CheckRing(isDone: line.isChecked) }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: line.isChecked)
    }
}

struct QuantityPill: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(DSFont.footnote.weight(.medium).monospacedDigit())
            .foregroundStyle(DSColor.textPrimary)
            .padding(.horizontal, 11)
            .frame(minHeight: 28)
            .background(Capsule().fill(DSColor.surfaceMuted))
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
    }
}

/// Opens under a product: how much, in which unit, of which type.
struct AmountEditor: View {
    let name: String
    let kind: String?
    let amount: ShoppingAmount
    let onAmount: (ShoppingAmount) -> Void
    let onKind: (String?) -> Void
    let onRemove: () -> Void
    @State private var typed = ""

    private var kinds: [String] {
        var known = ProductCatalog.kinds(of: name, french: L10n.isFrench)
        if let kind, !known.contains(kind) { known.insert(kind, at: 0) }
        return known
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            HStack {
                StepLine(text: amount.text(french: L10n.isFrench)) { onAmount(amount.stepped(up: $0 > 0)) }
                Spacer()
                Button(action: onRemove) {
                    Text("courses.takeOut").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            FlowLayout(spacing: DSSpace.l) {
                ForEach(ShoppingUnit.choices) { unit in
                    word(L10n.string("unit.\(unit.rawValue)"), isOn: amount.unit == unit) {
                        if amount.unit != unit { onAmount(ShoppingAmount(unit.startValue, unit)) }
                    }
                }
            }
            if !kinds.isEmpty {
                FlowLayout(spacing: DSSpace.l) {
                    ForEach(kinds, id: \.self) { value in
                        word(value, isOn: kind == value) { onKind(kind == value ? nil : value) }
                    }
                }
            }
            TextField(text: $typed) { Text("courses.otherKind") }
                .font(DSFont.subheadline)
                .submitLabel(.done)
                .frame(minHeight: DSMetrics.minTap)
                .onSubmit {
                    if !typed.trimmingCharacters(in: .whitespaces).isEmpty { onKind(typed) }
                    typed = ""
                }
        }
        .padding(.leading, 37)
        .padding(.bottom, DSSpace.s)
    }

    private func word(_ text: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: text).font(DSFont.subheadline.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? DSColor.textPrimary : DSColor.textSecondary)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
