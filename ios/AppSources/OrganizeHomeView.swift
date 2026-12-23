import SwiftUI
import CaptureCore
import ProfileCore

/// The "Organise" tab: one calm entry point to emptying your head, sorting,
/// tasks by domain, shopping and archives.
struct OrganizeHomeView: View {
    let services: OrganizerServices
    let profile: Profile?
    /// Called after a plan was created, paused, resumed or deleted, so Today and the planner reload.
    let onPlanChanged: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        BrainDumpView(services: services)
                    } label: {
                        rowLabel("organize.dump", subtitle: "organize.dump.subtitle", image: "square.and.pencil")
                    }
                    NavigationLink {
                        TriageView(services: services)
                    } label: {
                        HStack {
                            rowLabel("organize.triage", subtitle: "organize.triage.subtitle", image: "tray.full")
                            Spacer(minLength: 8)
                            if services.noteModel.notes.count > 0 {
                                Text("\(services.noteModel.notes.count)")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel(Text("organize.triage.count \(services.noteModel.notes.count)"))
                            }
                        }
                    }
                }
                Section {
                    NavigationLink {
                        DomainTasksView(model: services.domainModel, todayModel: services.todayModel)
                    } label: {
                        rowLabel("organize.tasks", subtitle: "organize.tasks.subtitle", image: "square.grid.2x2")
                    }
                    NavigationLink {
                        ShoppingView(model: services.shoppingModel)
                    } label: {
                        rowLabel("domain.shopping", subtitle: "organize.shopping.subtitle", image: "cart")
                    }
                }
                if let plan = services.plan {
                    Section {
                        NavigationLink {
                            PlansView(plan: plan, profile: profile, onChange: onPlanChanged)
                        } label: {
                            rowLabel("organize.plans", subtitle: "organize.plans.subtitle", image: "list.bullet.rectangle")
                        }
                    }
                }
                Section {
                    NavigationLink {
                        ArchivesView(store: services.noteStore, onChange: { services.noteModel.reload() })
                    } label: {
                        rowLabel("organize.archives", subtitle: "organize.archives.subtitle", image: "archivebox")
                    }
                }
            }
            .dsScreenBackground()
            .navigationTitle(Text("organize.title"))
            .onAppear { services.noteModel.reload() }
        }
    }

    private func rowLabel(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, image: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: image)
                .foregroundStyle(DSColor.accent)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
