import SwiftUI
import ProfileCore

/// The "Me" tab: profile, plans, events (coming), archives, settings, mood (coming).
struct MeView: View {
    let profileSession: ProfileSession
    let services: OrganizerServices
    let assistant: AssistantSession?
    let onPlanChanged: () -> Void

    @State private var showsProfile = false
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showsProfile = true } label: {
                        row("me.profile", subtitle: "me.profile.subtitle", image: "person.crop.circle")
                    }
                    .buttonStyle(.plain)
                }
                Section {
                    if let plan = services.plan {
                        NavigationLink {
                            PlansView(plan: plan, profile: profileSession.profile, onChange: onPlanChanged)
                        } label: {
                            row("organize.plans", subtitle: "organize.plans.subtitle", image: "list.bullet.rectangle")
                        }
                    }
                    row("me.events", subtitle: "me.soon", image: "party.popper")
                    NavigationLink {
                        ArchivesView(store: services.noteStore, onChange: { services.noteModel.reload() })
                    } label: {
                        row("organize.archives", subtitle: "organize.archives.subtitle", image: "archivebox")
                    }
                    row("me.mood", subtitle: "me.soon", image: "face.smiling")
                }
                if let assistant {
                    Section {
                        Button { confirmClear = true } label: {
                            Label("assistant.history.clear", systemImage: "trash")
                                .frame(minHeight: 44)
                        }
                    } header: {
                        Text("me.settings")
                    }
                    .confirmationDialog(
                        Text("assistant.history.clear.title"), isPresented: $confirmClear, titleVisibility: .visible
                    ) {
                        Button("assistant.history.clear", role: .destructive) { assistant.clearHistory() }
                        Button("task.form.cancel", role: .cancel) {}
                    }
                }
            }
            .navigationTitle(Text("tab.me"))
            .sheet(isPresented: $showsProfile) {
                MyProfileView(session: profileSession)
            }
        }
    }

    private func row(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, image: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: image).foregroundStyle(Color.accentColor)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
