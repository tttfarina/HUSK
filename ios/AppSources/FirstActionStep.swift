import SwiftUI
import OnboardingCore

/// Screen 3 of the welcome, kept minimal and isolated: it only shows the first action of the closed list.
/// To be replaced by the choice of organisation proposals (see docs/specs/onboarding-dynamique.md follow-up).
struct FirstActionStep: View {
    let flow: OnboardingFlow

    var body: some View {
        let action = flow.firstAction
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("welcome.action.title \(flow.profile.displayName)")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "flag.checkered")
                        .font(.title)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(action.title[flow.language])
                        .font(.title3.bold())
                    Text(action.detail[flow.language])
                        .foregroundStyle(.secondary)
                    Label {
                        Text("welcome.action.minutes \(action.minutes)")
                    } icon: {
                        Image(systemName: "clock")
                    }
                    .font(.callout)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
                .accessibilityElement(children: .combine)
                Text("welcome.action.hint")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }
}
