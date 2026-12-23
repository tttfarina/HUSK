import SwiftUI
import ConversationCore

/// A quiet line above the field when the online assistant cannot be used for a reason the person should know: no
/// network, the allowance of the day used up, or the service paused until tomorrow (with its own fixed sentence).
/// The assistant keeps answering locally; nothing is an error here, so the line is neutral (no red, no alert). Nothing is shown when the online assistant is active, switched off by the
/// person, not configured or waiting for their consent: those are in the settings.
struct OnlineStatusLine: View {
    let online: OnlineServices

    var body: some View {
        if let content {
            Label {
                content.text
                    .font(DSFont.footnote)
                    .foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.leading)
            } icon: {
                Image(systemName: content.symbol)
                    .foregroundStyle(DSColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DSSpace.l)
            .padding(.top, DSSpace.s)
            .accessibilityElement(children: .combine)
        }
    }

    private var content: (text: Text, symbol: String)? {
        switch online.gate.status {
        case .offline: return (Text("chat.status.offline"), "wifi.slash")
        case .quotaReached: return (Text("chat.status.quota"), "moon.zzz")
        case .assistantPaused:
            // The fixed sentence of the server when it gave one, a localized one of the app otherwise.
            if let message = online.gate.assistantPausedMessage { return (Text(verbatim: message), "moon.zzz") }
            return (Text("chat.status.assistantPaused"), "moon.zzz")
        case .notConfigured, .needsConsent, .disabled, .paused, .active: return nil
        }
    }
}
