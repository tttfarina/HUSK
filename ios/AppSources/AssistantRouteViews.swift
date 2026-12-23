import SwiftUI
import IntentCore
import ProfileCore
import PlanCore

/// A route of the assistant, shown as a sheet.
struct RouteItem: Identifiable {
    let id = UUID()
    let route: AssistantRoute
}

/// The existing screen a route opens. Each one keeps its own behaviour; the assistant only sends the person there.
struct AssistantRouteSheet: View {
    let item: RouteItem
    let services: OrganizerServices
    let profile: Profile
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch item.route {
        case .brainDump:
            NavigationStack { BrainDumpView(services: services) }
        case .prioritize:
            QuickClassifyView(store: services.taskStore, domain: nil)
        case .createPlan(let goal, let familyID):
            if let plan = services.plan {
                PlanRouteView(plan: plan, profile: profile, goal: goal, familyID: familyID) {
                    onChanged()
                    dismiss()
                }
            } else {
                NavigationStack { BrainDumpView(services: services) }
            }
        case .findNote(let query):
            NoteSearchView(model: services.noteModel, query: query)
        case .archives:
            NavigationStack {
                ArchivesView(store: services.noteStore, onChange: { services.noteModel.reload() })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("assistant.close") { dismiss() }
                        }
                    }
            }
        case .timer, .quickAction:
            // Handled by the assistant itself (timer: a sheet of the root view; quick actions: cards in the assistant screen).
            EmptyView()
        }
    }
}

/// The plan journey opened from the assistant (or the list of plans when there is no goal yet).
private struct PlanRouteView: View {
    let plan: PlanServices
    let profile: Profile
    let goal: String?
    let familyID: String?
    let onDone: () -> Void
    @State private var model: PlanJourneyModel?

    var body: some View {
        NavigationStack {
            if let goal, let model {
                PlanJourneyView(model: model, storageKey: "plan.journey.assistant", onLeave: onDone) { _ in onDone() }
            } else if goal == nil {
                PlansView(plan: plan, profile: profile, onChange: {})
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("assistant.close", action: onDone)
                        }
                    }
            } else {
                ProgressView()
            }
        }
        .onAppear {
            if model == nil, let goal {
                model = plan.makeJourney(goal: goal, suggestionID: nil, profile: profile, familyID: familyID)
            }
        }
    }
}
