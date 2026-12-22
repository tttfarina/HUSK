import SwiftUI
import ProfileCore

/// Choosing the assistant's name: closed suggestions, or a free name (30 characters at most, no link, no number).
/// Used by the welcome and by "My profile". Leaving it empty keeps the default name.
struct AssistantNameEditor: View {
    @Bindable var profile: Profile

    private var typed: String { profile.assistantName ?? "" }

    private var problem: AssistantName.Problem? {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : AssistantName.problem(typed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(AssistantName.suggestions, id: \.self) { name in
                    suggestionButton(name)
                }
            }
            TextField("assistant.name.placeholder", text: nameBinding)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 44)
                .accessibilityLabel(Text("assistant.name.field"))
            if let problem {
                Label(Self.messageKey(problem), systemImage: "text.badge.minus")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func suggestionButton(_ name: String) -> some View {
        let isSelected = typed == name
        Button { profile.assistantName = name } label: {
            Text(name)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(isSelected ? Color.accentColor : Color.secondary)
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .padding(4)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { profile.assistantName ?? "" },
            set: { profile.assistantName = $0.isEmpty ? nil : $0 })
    }

    private static func messageKey(_ problem: AssistantName.Problem) -> LocalizedStringKey {
        switch problem {
        case .empty: return "assistant.name.problem.empty"
        case .tooLong: return "assistant.name.problem.tooLong"
        case .containsDigit: return "assistant.name.problem.digit"
        case .containsLink: return "assistant.name.problem.link"
        }
    }
}
