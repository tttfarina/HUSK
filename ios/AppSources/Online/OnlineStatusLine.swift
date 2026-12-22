import SwiftUI
import ConversationCore

/// A quiet line above the field when the online assistant cannot be used for a reason the person should know: no
/// network, or the allowance of the day used up. The assistant keeps answering locally; nothing is an error here, so
/// the line is neutral (no red, no alert). Nothing is shown when the online assistant is active, switched off by the
/// person, not configured or waiting for their consent: those are in the settings.
struct OnlineStatusLine: View {
    let online: OnlineServices

    var body: some View {
        if let content {
            Label {
                Text(LocalizedStringKey(content.key))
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

    private var content: (key: String, symbol: String)? {
        switch online.gate.status {
        case .offline: return ("chat.status.offline", "wifi.slash")
        case .quotaReached: return ("chat.status.quota", "moon.zzz")
        case .notConfigured, .needsConsent, .disabled, .paused, .active: return nil
        }
    }
}
