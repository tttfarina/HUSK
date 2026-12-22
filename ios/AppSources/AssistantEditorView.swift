import SwiftUI
import ProfileCore

/// Shaping the assistant: body, colour, face, accessory and tone, all chosen from the lists the app provides.
/// Each choice is saved in the profile at once and applied to every avatar of the app.
struct AssistantEditorView: View {
    let assistant: AssistantSession
    let profileSession: ProfileSession

    @State private var look: AssistantLook
    @State private var saveFailed = false
    @Environment(\.dismiss) private var dismiss

    init(assistant: AssistantSession, profileSession: ProfileSession) {
        self.assistant = assistant
        self.profileSession = profileSession
        _look = State(initialValue: profileSession.profile.assistantLook)
    }

    private let columns = [GridItem(.adaptive(minimum: 84), spacing: DSSpace.m)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DSSpace.xl) {
                    preview
                    group("assistant.customize.shape") {
                        ForEach(AvatarShape.allCases) { shape in
                            tile(
                                selected: look.shape == shape, label: L10n.string("avatar.shape.\(shape.rawValue)"),
                                avatar: AssistantLook(shape: shape, color: look.color, face: look.face, accessory: .none)
                            ) { look.shape = shape }
                        }
                    }
                    group("assistant.customize.color") {
                        ForEach(AvatarColor.allCases) { color in
                            swatch(color)
                        }
                    }
                    group("assistant.customize.face") {
                        ForEach(AvatarFace.allCases) { face in
                            tile(
                                selected: look.face == face, label: L10n.string("avatar.face.\(face.rawValue)"),
                                avatar: AssistantLook(shape: look.shape, color: look.color, face: face, accessory: .none)
                            ) { look.face = face }
                        }
                    }
                    group("assistant.customize.accessory") {
                        ForEach(AvatarAccessory.allCases) { accessory in
                            tile(
                                selected: look.accessory == accessory,
                                label: L10n.string("avatar.accessory.\(accessory.rawValue)"),
                                avatar: AssistantLook(
                                    shape: look.shape, color: look.color, face: look.face, accessory: accessory)
                            ) { look.accessory = accessory }
                        }
                    }
                    toneGroup
                    Text("assistant.customize.footer")
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(DSSpace.l)
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationTitle(Text("assistant.customize.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("capture.done") { dismiss() }
                }
            }
            .onChange(of: look) { _, newValue in apply(newValue) }
            .alert(Text("error.save.title"), isPresented: $saveFailed) {
                Button("error.ok", role: .cancel) {}
            } message: {
                Text("error.save.message")
            }
        }
    }

    // MARK: Pieces

    private var preview: some View {
        Card {
            VStack(spacing: DSSpace.s) {
                AssistantAvatar(look: look, name: assistant.name, size: 120, describes: true)
                Text(assistant.displayName)
                    .font(DSFont.title2)
                    .foregroundStyle(DSColor.textPrimary)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func group<Content: View>(
        _ title: LocalizedStringKey, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.m) {
            SectionHeader(title: title)
            LazyVGrid(columns: columns, spacing: DSSpace.m) { content() }
        }
    }

    private func tile(selected: Bool, label: String, avatar: AssistantLook, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: DSSpace.xs) {
                AssistantAvatar(look: avatar, size: 56)
                Text(label)
                    .font(DSFont.footnote)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(DSSpace.s)
            .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                    .fill(selected ? DSColor.accentSoft : DSColor.surface))
            .overlay(
                RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                    .stroke(selected ? DSColor.accent : DSColor.separator, lineWidth: selected ? 3 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func swatch(_ color: AvatarColor) -> some View {
        let selected = look.color == color
        let label = L10n.string("avatar.color.\(color.rawValue)")
        return Button { look.color = color } label: {
            ZStack {
                Circle().fill(DSColor.avatar(color))
                Circle().stroke(selected ? DSColor.accent : DSColor.separator, lineWidth: selected ? 3 : 1)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.headline)
                        .foregroundStyle(DSColor.avatarInk)
                }
            }
            .frame(width: 52, height: 52)
            .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var toneGroup: some View {
        VStack(alignment: .leading, spacing: DSSpace.m) {
            SectionHeader(title: "assistant.customize.tone")
            ForEach(AssistantTone.allCases) { tone in
                let selected = look.tone == tone
                Button { look.tone = tone } label: {
                    HStack(spacing: DSSpace.m) {
                        VStack(alignment: .leading, spacing: DSSpace.xs) {
                            Text(LocalizedStringKey("assistant.tone.\(tone.rawValue)"))
                                .font(DSFont.headline)
                                .foregroundStyle(DSColor.textPrimary)
                            Text(LocalizedStringKey("assistant.tone.\(tone.rawValue).hint"))
                                .font(DSFont.footnote)
                                .foregroundStyle(DSColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(selected ? DSColor.accent : DSColor.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(DSSpace.m)
                    .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                    .background(
                        RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                            .fill(selected ? DSColor.accentSoft : DSColor.surface))
                    .overlay(
                        RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                            .stroke(selected ? DSColor.accent : DSColor.separator, lineWidth: selected ? 3 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    // MARK: Saving

    /// Keeps the choice in the profile and shows it everywhere. On a failure, goes back to what was saved.
    private func apply(_ newValue: AssistantLook) {
        let profile = profileSession.profile
        profile.assistantLook = newValue
        do {
            try profileSession.store.save(profile)
            assistant.updateLook(newValue)
        } catch {
            profileSession.store.discardChanges()
            look = profile.assistantLook
            saveFailed = true
        }
    }
}
