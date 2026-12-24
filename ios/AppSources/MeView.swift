import SwiftUI
import UIKit
import ProfileCore
import ProgressCore
import PlannerCore

/// The settings of the personal space (opens as a sheet): profile, plans, events (coming), archives, growth settings,
/// the online assistant (state, consent), other settings, mood (coming).
struct MeView: View {
    let profileSession: ProfileSession
    let services: OrganizerServices
    let assistant: AssistantSession?
    let reminders: ReminderCenter
    let onPlanChanged: () -> Void

    @State private var showsProfile = false
    @State private var confirmClear = false
    @State private var confirmEraseLearning = false
    @State private var learningErased = false
    @State private var confirmEraseProgress = false
    @State private var progressErased = false
    @SwiftUI.AppStorage(DictationController.autoSendKey) private var voiceAutoSend = false
    @SwiftUI.AppStorage(DictationController.serverConsentKey) private var voiceServerConsent = false
    @SwiftUI.AppStorage(SpokenReplyService.speakRepliesKey) private var speakReplies = false
    @SwiftUI.AppStorage("assistant.returnSends") private var returnSends = false
    @SwiftUI.AppStorage("assistant.instantReplies") private var instantReplies = false
    @Environment(\.adaptation) private var adaptation
    @Environment(\.progress) private var progress
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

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
                reminderSection
                growthSection
                if let online = assistant?.online { OnlineSettingsSection(online: online) }
                voiceSection
                if assistant != nil || adaptation != nil {
                    Section {
                        if assistant != nil {
                            Button { confirmClear = true } label: {
                                Label("assistant.history.clear", systemImage: "trash")
                                    .frame(minHeight: 44)
                            }
                        }
                        if adaptation != nil {
                            Button { confirmEraseLearning = true } label: {
                                Label("adaptation.erase", systemImage: "trash")
                                    .frame(minHeight: 44)
                            }
                            if learningErased {
                                Label("adaptation.erase.done", systemImage: "checkmark")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("me.settings")
                    } footer: {
                        if adaptation != nil { Text("adaptation.erase.footer") }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .dsScreenBackground()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("capture.done") { dismiss() }
                }
            }
            .confirmationDialog(
                Text("progress.erase.title"), isPresented: $confirmEraseProgress, titleVisibility: .visible
            ) {
                Button("progress.erase", role: .destructive) {
                    progressErased = progress?.erase() ?? false
                }
                Button("task.form.cancel", role: .cancel) {}
            } message: {
                Text("progress.erase.message")
            }
            .confirmationDialog(
                Text("adaptation.erase.title"), isPresented: $confirmEraseLearning, titleVisibility: .visible
            ) {
                Button("adaptation.erase", role: .destructive) {
                    learningErased = (try? adaptation?.eraseLearning()) != nil
                }
                Button("task.form.cancel", role: .cancel) {}
            }
            .confirmationDialog(
                Text("assistant.history.clear.title"), isPresented: $confirmClear, titleVisibility: .visible
            ) {
                Button("assistant.history.clear", role: .destructive) { assistant?.clearHistory() }
                Button("task.form.cancel", role: .cancel) {}
            }
            .navigationTitle(Text("more.title"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showsProfile) {
                MyProfileView(session: profileSession)
            }
        }
    }

    /// When the phone says that a task begins.
    private var reminderSection: some View {
        Section {
            Picker("reminder.when", selection: Binding(get: { reminders.lead }, set: { reminders.choose($0) })) {
                Text("reminder.never").tag(ReminderCenter.never)
                ForEach(ReminderPlanner.leads, id: \.self) { minutes in
                    (minutes == 0 ? Text("reminder.atStart") : Text("reminder.before \(minutes)")).tag(minutes)
                }
            }
            .frame(minHeight: DSMetrics.minTap)
            if reminders.isDenied, reminders.lead != ReminderCenter.never {
                Text("reminder.denied").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
                Button("voice.openSettings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .frame(minHeight: DSMetrics.minTap)
            }
        } header: {
            Text("reminder.title")
        } footer: {
            Text("reminder.footer")
        }
    }

    /// Voice. Dictation is never required; the reading aloud is off until chosen.
    private var voiceSection: some View {
        Section {
            Toggle(isOn: $voiceAutoSend) {
                Label("voice.autoSend", systemImage: "paperplane").frame(minHeight: DSMetrics.minTap)
            }
            Toggle(isOn: $speakReplies) {
                Label("voice.speakReplies", systemImage: "speaker.wave.2").frame(minHeight: DSMetrics.minTap)
            }
            Toggle(isOn: $instantReplies) {
                Label("chat.instantReplies", systemImage: "bolt").frame(minHeight: DSMetrics.minTap)
            }
            Toggle(isOn: $returnSends) {
                Label("chat.returnSends", systemImage: "return").frame(minHeight: DSMetrics.minTap)
            }
            Toggle(isOn: $voiceServerConsent) {
                Label("voice.serverConsent", systemImage: "icloud").frame(minHeight: DSMetrics.minTap)
            }
        } header: {
            Text("voice.section")
        } footer: {
            Text("voice.section.footer")
        }
    }

    /// The growing element: show or pause it, its animation, which element, and erasing it. Days without action
    /// never take anything away; pausing only stops the counting.
    @ViewBuilder
    private var growthSection: some View {
        if let progress {
            Section {
                Toggle("progress.settings.show", isOn: Binding(
                    get: { progress.state.isEnabled }, set: { progress.setEnabled($0) }))
                    .frame(minHeight: 44)
                Toggle("progress.settings.animate", isOn: Binding(
                    get: { progress.state.animatesGrowth }, set: { progress.setAnimatesGrowth($0) }))
                    .frame(minHeight: 44)
                    .disabled(!progress.state.isEnabled)
                Picker("progress.settings.element", selection: Binding(
                    get: { progress.state.element }, set: { if let value = $0 { progress.chooseElement(value) } })
                ) {
                    Text("progress.settings.element.none").tag(GrowingElement?.none)
                    ForEach(GrowingElement.allCases) { element in
                        Text(L10n.key("progress.element.\(element.rawValue)")).tag(GrowingElement?.some(element))
                    }
                }
                .frame(minHeight: 44)
                Button(role: .destructive) { confirmEraseProgress = true } label: {
                    Label("progress.erase", systemImage: "trash").frame(minHeight: 44)
                }
                if progressErased {
                    Label("progress.erase.done", systemImage: "checkmark")
                        .font(.callout)
                        .foregroundStyle(DSColor.textSecondary)
                }
            } header: {
                Text("progress.settings.title")
            } footer: {
                Text("progress.settings.footer")
            }
        }
    }

    private func row(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, image: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DSFont.headline).foregroundStyle(DSColor.textPrimary)
                Text(subtitle).font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
            }
        } icon: {
            Image(systemName: image).foregroundStyle(DSColor.accent)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
