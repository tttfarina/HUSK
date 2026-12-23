import SwiftUI
import OnboardingCore
import PlanCore

/// Screen 3 of the welcome: from the goal to organisation proposals (several to choose from), a few questions
/// per chosen proposal, then a week-by-week preview of the plan (see docs/specs/plan-objectif.md).
/// Nothing is created unless the person confirms. "Skip" leaves with nothing added.
///
/// If the banks could not be read (`plan` is nil), the old single first action is shown instead,
/// so a broken bank never blocks the welcome.
struct FirstActionStep: View {
    let flow: OnboardingFlow
    let plan: PlanServices?
    let onFinished: (PlanOutcome) -> Void

    @State private var model: PlanJourneyModel?

    /// `planFamilyID`: the plan family found while the goal was typed (completion), so the proposals open on it.
    init(flow: OnboardingFlow, plan: PlanServices?, planFamilyID: String? = nil, onFinished: @escaping (PlanOutcome) -> Void) {
        self.flow = flow
        self.plan = plan
        self.onFinished = onFinished
        let goal = flow.goalText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        _model = State(initialValue: plan?.makeJourney(
            goal: goal, suggestionID: flow.selectedSuggestionId, profile: flow.profile, familyID: planFamilyID))
    }

    var body: some View {
        if let model {
            PlanJourneyView(model: model, storageKey: "plan.journey.welcome", onLeave: nil, onFinished: onFinished)
        } else {
            LegacyFirstAction(flow: flow)
        }
    }
}

/// The previous third screen: one small first action from a closed list. Kept as the fallback.
private struct LegacyFirstAction: View {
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
                        .foregroundStyle(DSColor.accent)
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
                .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
                .accessibilityElement(children: .combine)
                Text("welcome.action.hint")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }
}
