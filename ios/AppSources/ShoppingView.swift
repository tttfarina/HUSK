import SwiftUI
import ShoppingCore

/// The shopping list: paste or type, tick, empty what is ticked.
struct ShoppingView: View {
    @Bindable var model: ShoppingViewModel
    @State private var text = ""
    @State private var itemBeingEdited: ShoppingItem?
    @State private var confirmClear = false
    @State private var dayResult: ShoppingDayResult?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        List {
            Section { addField }
            if model.items.isEmpty {
                Section {
                    Text("shopping.empty")
                        .foregroundStyle(.secondary)
                }
            }
            if !model.toBuy.isEmpty {
                Section {
                    ForEach(model.toBuy) { row($0) }
                }
                Section {
                    Button { addToMyDay() } label: {
                        Label("shopping.day.add", systemImage: "calendar.badge.plus")
                    }
                    if let dayResult { dayMessage(dayResult) }
                }
            }
            if !model.checked.isEmpty {
                Section(header: Text("shopping.section.checked")) {
                    ForEach(model.checked) { row($0) }
                    Button { confirmClear = true } label: {
                        Label("shopping.clear", systemImage: "trash")
                    }
                }
            }
        }
        .dsScreenBackground()
        .navigationTitle(Text("domain.shopping"))
        .animation(reduceMotion ? nil : .default, value: model.items.map(\.id))
        .onAppear { model.reload() }
        .sheet(item: $itemBeingEdited) { item in
            ShoppingItemSheet(model: model, item: item)
        }
        .confirmationDialog(Text("shopping.clear.title"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button("shopping.clear", role: .destructive) { model.clearChecked() }
            Button("task.form.cancel", role: .cancel) {}
        }
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var addField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                TextField("shopping.add.placeholder", text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
                Button(action: add) {
                    Image(systemName: "plus.circle.fill").font(.title)
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(Text("shopping.add"))
            }
            if let result = model.lastAdd, result.duplicateCount > 0 {
                Text("shopping.duplicates \(result.duplicateCount)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let result = model.lastAdd, result.skippedCount > 0 {
                Text("shopping.skipped \(result.skippedCount)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if model.lastError == .nothingToAdd {
                Text("shopping.error.tooLong")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ item: ShoppingItem) -> some View {
        HStack(spacing: 12) {
            Button { model.toggle(item) } label: {
                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.isChecked ? DSColor.accent : Color.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(item.isChecked ? "shopping.uncheck" : "shopping.check"))

            HStack {
                Text(item.name)
                    .strikethrough(item.isChecked)
                    .foregroundStyle(item.isChecked ? .secondary : .primary)
                Spacer(minLength: 8)
                if let quantity = item.quantity {
                    Text(quantity)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { itemBeingEdited = item }
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(item.isChecked ? "shopping.state.checked" : "shopping.state.toBuy"))
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { model.delete(item) } label: {
                Label("task.delete", systemImage: "trash")
            }
        }
        .accessibilityAction(named: Text("note.edit")) { itemBeingEdited = item }
        .accessibilityAction(named: Text("task.delete")) { model.delete(item) }
    }

    @ViewBuilder
    private func dayMessage(_ result: ShoppingDayResult) -> some View {
        switch result {
        case .created:
            Label("shopping.day.created", systemImage: "checkmark.circle").foregroundStyle(.secondary)
        case .alreadyPlanned:
            Label("shopping.day.already", systemImage: "info.circle").foregroundStyle(.secondary)
        case .nothingToBuy:
            EmptyView()
        }
    }

    private func add() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.add(text)
        // Kept in the field only when nothing could be added (too long), so it is not lost.
        if model.lastError == nil { text = "" }
        focused = true
    }

    private func addToMyDay() {
        dayResult = model.addToMyDay(title: String(localized: "shopping.task.title"))
    }
}

/// Edit the name and the quantity of one article.
private struct ShoppingItemSheet: View {
    let model: ShoppingViewModel
    let item: ShoppingItem
    @State private var name: String
    @State private var quantity: String
    @Environment(\.dismiss) private var dismiss

    init(model: ShoppingViewModel, item: ShoppingItem) {
        self.model = model
        self.item = item
        _name = State(initialValue: item.name)
        _quantity = State(initialValue: item.quantity ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("shopping.edit.name", text: $name)
                TextField("shopping.edit.quantity", text: $quantity)
                if name.count > ShoppingLimits.nameMaxLength || quantity.count > ShoppingLimits.quantityMaxLength {
                    Label("shopping.error.tooLong", systemImage: "text.badge.minus")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .dsScreenBackground()
            .navigationTitle(Text("shopping.edit.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("task.form.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("task.form.save") {
                        if model.update(item, name: name, quantity: quantity) { dismiss() }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
