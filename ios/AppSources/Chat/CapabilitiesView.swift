import SwiftUI

/// "What I can do": the things the assistant does, by category, each with two examples to tap. Tapping an example
/// sends it to the conversation as if the person had typed it. Short, calm, no pressure: it only shows what is possible.
/// It also says, once and kindly, what the assistant does not do, so a refusal is never a surprise.
struct CapabilitiesView: View {
    /// Sends an example to the conversation.
    let onTry: (String) -> Void
    /// "How do you work?": the honest answer, shown in the conversation.
    let onHow: () -> Void
    @Environment(\.dismiss) private var dismiss

    private struct Category: Identifiable {
        let id: String
        let symbol: String

        var titleKey: String { "capabilities.\(id).title" }
        var exampleKeys: [String] { ["capabilities.\(id).example1", "capabilities.\(id).example2"] }
    }

    private static let categories: [Category] = [
        Category(id: "tasks", symbol: "checkmark.circle"),
        Category(id: "subtasks", symbol: "list.number"),
        Category(id: "events", symbol: "calendar.badge.clock"),
        Category(id: "planning", symbol: "sun.max"),
        Category(id: "shopping", symbol: "cart"),
        Category(id: "notes", symbol: "note.text")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.xl) {
                    Text("capabilities.intro")
                        .font(DSFont.body)
                        .foregroundStyle(DSColor.textSecondary)
                    ForEach(Self.categories) { category in
                        section(category)
                    }
                    Text("capabilities.outside")
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                    Button {
                        onHow()
                        dismiss()
                    } label: {
                        Label("assistant.how", systemImage: "questionmark.circle")
                            .font(DSFont.callout)
                            .frame(minHeight: DSMetrics.minTap)
                    }
                }
                .padding(DSSpace.l)
            }
            .dsScreenBackground()
            .navigationTitle(Text("assistant.capabilities"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
            }
        }
    }

    private func section(_ category: Category) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            SectionHeader(title: LocalizedStringKey(category.titleKey), systemImage: category.symbol)
            ForEach(category.exampleKeys, id: \.self) { key in
                let example = L10n.string(key)
                Button {
                    onTry(example)
                    dismiss()
                } label: {
                    Chip(verbatim: example, systemImage: "text.bubble")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: example))
                .accessibilityHint(Text("capabilities.example.hint"))
            }
        }
        .accessibilityElement(children: .contain)
    }
}
