import SwiftUI
import CompletionCore

/// Under the "I'd like to..." field: endings of the sentence that follow what is typed (5 at most), or, for a very
/// vague idea, a few closed questions with propositions that sharpen, or a question over areas, or the list of areas.
/// Everything comes from the banks. The person can always ignore it and keep their own words.
/// Every action is a tap on a button (no gesture needed); animations are off when "Reduce Motion" is on.
struct CompletionPanelView: View {
    let assistant: CompletionAssistant
    /// Called with the text to put in the field (a chosen proposition).
    let onPick: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch assistant.panel {
            case .none:
                EmptyView()
            case .suggestions:
                suggestionList
            case .clarification:
                if let panel = assistant.familyPanel {
                    familyQuestion(title: "completion.clarify.title", panel: panel)
                }
            case .refinement:
                if let panel = assistant.refinementPanel { refinement(panel) }
            case .manual:
                if let panel = assistant.familyPanel {
                    familyQuestion(title: "completion.manual.title", panel: panel)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: assistant.panel)
        .onChange(of: assistant.suggestions.count) { _, count in
            // Tells VoiceOver how many suggestions there are now.
            if count > 0 { AccessibilityNotification.Announcement(String(localized: "welcome.goal.count \(count)")).post() }
        }
    }

    // MARK: Endings of the sentence

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(assistant.suggestions) { choice in
                ChoiceRow(text: choice.text, systemImage: "arrow.up.left") { pick(choice) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("welcome.goal.suggestions"))
        .accessibilityValue(Text("welcome.goal.count \(assistant.suggestions.count)"))
    }

    // MARK: Closed question over areas, manual list

    private func familyQuestion(title: LocalizedStringKey, panel: FamilyPanel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(panel.options) { option in
                AnswerButton(text: option.label, isSecondary: option.id == unknownAnswerID) {
                    assistant.chooseFamily(option.id)
                }
            }
        }
    }

    // MARK: Refinement of a vague idea

    private func refinement(_ panel: RefinementPanel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("completion.refine.intro")
                .font(.callout)
                .foregroundStyle(.secondary)
            if let question = panel.question {
                VStack(alignment: .leading, spacing: 8) {
                    Text(question)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(panel.answers) { answer in
                        AnswerButton(text: answer.label, isSecondary: answer.id == unknownAnswerID) {
                            assistant.answer(answer.id)
                        }
                    }
                }
            }
            if panel.canGoBack {
                Button { assistant.undoLastAnswer() } label: {
                    Label("completion.refine.back", systemImage: "chevron.backward")
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
            if panel.showsProvisional {
                VStack(alignment: .leading, spacing: 8) {
                    Text("completion.refine.ideas")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(panel.provisional) { choice in
                        ChoiceRow(text: choice.text, systemImage: "plus.circle") { pick(choice) }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityValue(Text("welcome.goal.count \(panel.provisional.count)"))
            }
            Text("completion.refine.continue.hint")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func pick(_ choice: CompletionChoice) {
        if let text = assistant.choose(choice.id) { onPick(text) }
    }
}

/// A proposition: touch it to put it in the field.
private struct ChoiceRow: View {
    let text: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("completion.row.hint"))
    }
}

/// A closed answer. "I don't know" is drawn calmer than the real answers.
private struct AnswerButton: View {
    let text: String
    let isSecondary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .tint(isSecondary ? Color.secondary : DSColor.accent)
    }
}
