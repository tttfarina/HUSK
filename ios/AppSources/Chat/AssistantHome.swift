import SwiftUI
import ConversationCore

/// The greeting of an empty conversation: the assistant's face and one line that follows the season and the hour
/// ("Happy holidays, Lea"). The field is right under it.
struct AssistantHomeGreeting: View {
    let assistant: AssistantSession
    let personName: String
    /// While the keyboard is open only the sentence stays.
    let isCompact: Bool

    var body: some View {
        VStack(spacing: DSSpace.l) {
            if !isCompact {
                AssistantAvatar(look: assistant.look, name: assistant.name, size: 72)
                    .transition(.opacity)
            }
            Text(verbatim: sentence)
                .font(DSFont.title)
                .foregroundStyle(DSColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, DSSpace.xl)
    }

    private var sentence: String {
        let key = "assistant.hello.\(AssistantGreeting.current(at: Date(), calendar: .current).rawValue)"
        let name = personName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? L10n.string(key) : L10n.string("\(key).name", name)
    }
}

/// A light of the moment of the day at the top of the empty screen, fading into the background of the app.
struct AssistantHomeBackdrop: View {
    var body: some View {
        let moment = DSDayMoment(hour: Calendar.current.component(.hour, from: Date()))
        LinearGradient(
            colors: [DSColor.skyTop(moment).opacity(0.55), DSColor.skyBottom(moment).opacity(0.3), DSColor.background.opacity(0)],
            startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// The three quick answers to a difficult day, under the field of the empty screen only.
struct AssistantQuickRow: View {
    let assistant: AssistantSession
    let onSend: (String) -> Void

    var body: some View {
        let language = AppLanguage.current
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DSSpace.s) {
                ForEach(assistant.quickChips, id: \.id) { chip in
                    Button { onSend(chip.text[language]) } label: {
                        Chip(verbatim: L10n.string("quick.\(chip.id)"))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DSSpace.l)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}
