import SwiftUI

/// The consent to use the online assistant: what is sent, to whom, why, and what is kept, in plain words, then
/// "Accept" and "Refuse" with the same weight. Refusing is a complete choice: everything keeps working on the phone.
/// The sheet cannot be swiped away by accident: the person answers one way or the other.
struct OnlineConsentView: View {
    let online: OnlineServices

    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.l) {
                    Image(systemName: "cloud")
                        .font(.largeTitle)
                        .foregroundStyle(DSColor.accent)
                        .accessibilityHidden(true)
                    Text("consent.title")
                        .font(DSFont.title2)
                        .foregroundStyle(DSColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("consent.intro")
                        .font(DSFont.body)
                        .foregroundStyle(DSColor.textPrimary)
                    point("consent.what.title", "consent.what.body", symbol: "paperplane")
                    point("consent.who.title", "consent.who.body", symbol: "server.rack")
                    point("consent.why.title", "consent.why.body", symbol: "calendar.badge.checkmark")
                    point("consent.keep.title", "consent.keep.body", symbol: "lock")
                    Text("consent.local")
                        .font(DSFont.callout)
                        .foregroundStyle(DSColor.textSecondary)
                    Text("consent.policy \(online.consent.policyVersion)")
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                }
                .padding(DSSpace.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
            .dsScreenBackground()
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }

    private func point(_ title: LocalizedStringKey, _ body: LocalizedStringKey, symbol: String) -> some View {
        HStack(alignment: .top, spacing: DSSpace.m) {
            Image(systemName: symbol)
                .foregroundStyle(DSColor.accentText)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(title)
                    .font(DSFont.headline)
                    .foregroundStyle(DSColor.textPrimary)
                Text(body)
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        VStack(spacing: DSSpace.s) {
            SoftButton(title: "consent.accept", systemImage: "checkmark", kind: .primary) {
                choose(accept: true)
            }
            SoftButton(title: "consent.decline", kind: .secondary) {
                choose(accept: false)
            }
        }
        .disabled(isWorking)
        .padding(.horizontal, DSSpace.l)
        .padding(.vertical, DSSpace.m)
        .background(DSColor.background)
    }

    /// The choice counts on the phone at once; the server is told in the background (and again later if that fails),
    /// so the sheet never waits for the network.
    private func choose(accept: Bool) {
        isWorking = true
        Task {
            if accept { await online.accept() } else { await online.decline() }
        }
        dismiss()
    }
}
