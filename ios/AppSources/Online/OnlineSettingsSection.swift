import SwiftUI
import ConversationCore

/// The "Online assistant" part of the settings: the state in one calm sentence, the switch, what is left of the
/// allowance, the consent (read it again, withdraw it) and what the server has on record. Erasing the conversation
/// history is next to it (same list). Withdrawing the consent stops everything at once; the assistant keeps working
/// on the phone.
struct OnlineSettingsSection: View {
    let online: OnlineServices

    @State private var showsConsent = false
    @State private var confirmWithdraw = false

    var body: some View {
        Section {
            // The dialogs hang on one row only (on the Section they would be attached to every row).
            statusRow
                .sheet(isPresented: $showsConsent) { OnlineConsentView(online: online) }
                .confirmationDialog(
                    Text("online.consent.withdraw.title"), isPresented: $confirmWithdraw, titleVisibility: .visible
                ) {
                    Button("online.consent.withdraw", role: .destructive) {
                        Task { await online.decline() }
                    }
                    Button("task.form.cancel", role: .cancel) {}
                } message: {
                    Text("online.consent.withdraw.message")
                }
                .task { await online.refresh() }
            if online.isConfigured {
                Toggle("online.settings.switch", isOn: Binding(
                    get: { online.gate.isEnabled }, set: { online.gate.isEnabled = $0 }))
                    .frame(minHeight: DSMetrics.minTap)
                    .disabled(online.consent.state != .granted)
                if let remaining = online.gate.quotaRemaining, online.gate.status == .active {
                    Label("online.quota.remaining \(remaining)", systemImage: "gauge.with.dots.needle.33percent")
                        .font(DSFont.callout)
                        .foregroundStyle(DSColor.textSecondary)
                        .frame(minHeight: DSMetrics.minTap, alignment: .leading)
                }
                consentRows
            }
        } header: {
            Text("online.settings.title")
        } footer: {
            Text("online.settings.footer")
        }
    }

    // MARK: Rows

    private var statusRow: some View {
        Label {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(LocalizedStringKey(statusKey))
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textPrimary)
            }
        } icon: {
            Image(systemName: statusSymbol).foregroundStyle(DSColor.accent)
        }
        .frame(minHeight: DSMetrics.minTap, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var consentRows: some View {
        Label {
            Text(LocalizedStringKey(consentKey))
                .font(DSFont.callout)
                .foregroundStyle(DSColor.textSecondary)
        } icon: {
            Image(systemName: "hand.raised").foregroundStyle(DSColor.textSecondary)
        }
        .frame(minHeight: DSMetrics.minTap, alignment: .leading)
        .accessibilityElement(children: .combine)

        if online.consent.state == .granted, let record = online.consent.record {
            Text(LocalizedStringKey(record.serverInSync ? "online.consent.serverOK" : "online.consent.serverPending"))
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
        }

        Button { showsConsent = true } label: {
            Label(
                online.consent.state == .granted ? "online.consent.read" : "online.consent.choose",
                systemImage: "doc.text")
                .frame(minHeight: DSMetrics.minTap)
        }
        if online.consent.state == .granted {
            Button(role: .destructive) { confirmWithdraw = true } label: {
                Label("online.consent.withdraw", systemImage: "xmark.circle").frame(minHeight: DSMetrics.minTap)
            }
        }
    }

    // MARK: Texts

    private var statusKey: String {
        switch online.gate.status {
        case .notConfigured: return "online.status.notConfigured"
        case .needsConsent: return "online.status.needsConsent"
        case .disabled: return "online.status.disabled"
        case .offline: return "online.status.offline"
        case .quotaReached: return "online.status.quotaReached"
        case .assistantPaused: return "online.status.assistantPaused"
        case .paused: return "online.status.paused"
        case .active: return "online.status.active"
        }
    }

    private var statusSymbol: String {
        switch online.gate.status {
        case .active: return "cloud"
        case .offline: return "wifi.slash"
        case .quotaReached, .assistantPaused: return "moon.zzz"
        case .paused: return "pause.circle"
        case .notConfigured, .needsConsent, .disabled: return "iphone"
        }
    }

    private var consentKey: String {
        switch online.consent.state {
        case .notAsked: return "online.consent.state.notAsked"
        case .granted: return "online.consent.state.granted"
        case .declined: return "online.consent.state.declined"
        case .outdated: return "online.consent.state.outdated"
        }
    }
}
