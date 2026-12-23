import SwiftUI
import ProfileCore

/// "My profile": every answer can be seen, changed or removed. Also export and deletion.
struct MyProfileView: View {
    let session: ProfileSession
    @State private var saveFailed = false
    @State private var confirmDelete = false
    @State private var exportFile: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                // "Complete my profile": the questions that are no longer asked at the start.
                Section {
                    Text("welcome.profile.hint")
                        .font(.callout)
                }
                Section {
                    AssistantNameEditor(profile: session.profile)
                } header: {
                    Text("profile.assistantName.title")
                } footer: {
                    Text("profile.assistantName.footer")
                }
                if let goal = session.profile.welcomeGoalText {
                    Section {
                        Text("welcome.goal.profile.value \(goal)")
                        Button(role: .destructive) { session.profile.clearWelcomeGoal() } label: {
                            Label("welcome.goal.remove", systemImage: "xmark.circle")
                        }
                    } header: {
                        Text("welcome.goal.profile.title")
                    }
                }
                if session.profile.isReviewDue(now: .now) {
                    Section {
                        Label("profile.review.hint", systemImage: "heart")
                    }
                }
                ForEach(ProfileQuestion.visible(for: session.profile), id: \.self) { question in
                    Section {
                        ProfileQuestionInput(profile: session.profile, question: question)
                    } header: {
                        Text(LocalizedStringKey("profile.q.\(question.rawValue).title"))
                    } footer: {
                        Text(LocalizedStringKey("profile.q.\(question.rawValue).reason"))
                    }
                }
                dataSection
            }
            .dsScreenBackground()
            .navigationTitle(Text("profile.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("capture.done", action: saveAndClose)
                }
            }
            .interactiveDismissDisabled()
            .onDisappear {
                // The export holds personal data: do not leave it in the temporary folder.
                if let exportFile { try? FileManager.default.removeItem(at: exportFile) }
            }
            .alert(Text("error.save.title"), isPresented: $saveFailed) {
                Button("error.ok", role: .cancel) {}
            } message: {
                Text("error.save.message")
            }
            .confirmationDialog(Text("profile.delete.title"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("profile.delete.confirm", role: .destructive, action: deleteEverything)
                Button("note.edit.cancel", role: .cancel) {}
            } message: {
                Text("profile.delete.message")
            }
        }
    }

    private var dataSection: some View {
        Section {
            Text("profile.privacy.local")
                .font(.callout)
            if let exportFile {
                ShareLink(item: exportFile) {
                    Label("profile.export.share", systemImage: "square.and.arrow.up")
                }
            } else {
                Button { prepareExport() } label: {
                    Label("profile.export", systemImage: "square.and.arrow.up")
                }
            }
            Button(role: .destructive) { confirmDelete = true } label: {
                Label("profile.delete", systemImage: "trash")
            }
        } header: {
            Text("profile.data.title")
        }
    }

    private func saveAndClose() {
        do {
            try session.store.save(session.profile)
            dismiss()
        } catch {
            // Invalid or unsaved edits: go back to the last saved state rather than keep them half-applied.
            session.store.discardChanges()
            saveFailed = true
        }
    }

    /// Writes the export to a temporary file (named without any personal data) for the share sheet.
    private func prepareExport() {
        do {
            try session.store.save(session.profile)
            let data = try session.store.exportData()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("profile-export.json")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            exportFile = url
        } catch {
            saveFailed = true
        }
    }

    private func deleteEverything() {
        if let exportFile { try? FileManager.default.removeItem(at: exportFile) }
        do {
            try session.deleteEverything()
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
