import SwiftUI
import ProfileCore

extension ProfileSession {
    /// Keeps the look and shows it everywhere at once. Goes back to the saved one when it cannot be written.
    @discardableResult
    func setSpirit(_ look: SpiritLook) -> Bool {
        profile.spirit = look
        do {
            try store.save(profile)
            SpiritPalette.shared.look = look
            return true
        } catch {
            store.discardChanges()
            SpiritPalette.shared.look = profile.spirit
            return false
        }
    }
}

/// What the spirit is made of, its colour, its eyes.
struct SpiritPicker: View {
    @Binding var look: SpiritLook
    /// Once a colour was chosen by hand, changing the nature keeps it.
    @State private var keepsTint = false

    var body: some View {
        VStack(spacing: DSSpace.l) {
            HStack(spacing: 0) {
                ForEach(SpiritNature.allCases) { nature in
                    let tint = keepsTint ? look.tint : nature.naturalTint
                    Button {
                        look.nature = nature
                        look.tint = tint
                    } label: {
                        SpiritMark(look: SpiritLook(nature: nature, tint: tint, eyes: look.eyes))
                            .frame(width: 50, height: 56)
                            .opacity(look.nature == nature ? 1 : 0.55)
                            .overlay(alignment: .bottom) {
                                Capsule().fill(look.nature == nature ? DSColor.textPrimary : .clear)
                                    .frame(width: 16, height: 2)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(L10n.key("spirit.nature.\(nature.rawValue)")))
                    .accessibilityAddTraits(look.nature == nature ? .isSelected : [])
                }
            }
            HStack(spacing: DSSpace.xs) {
                ForEach(SpiritTint.allCases) { tint in
                    Button {
                        keepsTint = true
                        look.tint = tint
                    } label: {
                        Circle().fill(Color(hex: SpiritColors(tint).main))
                            .frame(width: 26, height: 26)
                            .padding(4)
                            .overlay(Circle().strokeBorder(look.tint == tint ? DSColor.textPrimary : .clear, lineWidth: 1.5))
                            .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(L10n.key("spirit.tint.\(tint.rawValue)")))
                    .accessibilityAddTraits(look.tint == tint ? .isSelected : [])
                }
            }
            HStack(spacing: DSSpace.xl) {
                ForEach(SpiritEyes.allCases) { eyes in
                    Button { look.eyes = eyes } label: {
                        Text(L10n.key("spirit.eyes.\(eyes.rawValue)"))
                            .font(DSFont.subheadline.weight(look.eyes == eyes ? .semibold : .regular))
                            .foregroundStyle(look.eyes == eyes ? DSColor.textPrimary : DSColor.textSecondary)
                            .frame(minHeight: DSMetrics.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(look.eyes == eyes ? .isSelected : [])
                }
            }
        }
        .onAppear { keepsTint = look.tint != look.nature.naturalTint }
        .sensoryFeedback(.selection, trigger: look)
    }
}

/// "Apparence": the season on or off, and the spirit (look, name, way of speaking).
struct AppearanceView: View {
    let profileSession: ProfileSession
    let assistant: AssistantSession?

    @SwiftUI.AppStorage("season.isOn") private var hasSeason = true
    @State private var look: SpiritLook
    @State private var name: String
    @State private var tone: AssistantTone
    @State private var saveFailed = false
    @State private var motion = SpiritMotion()
    @FocusState private var isNaming: Bool

    init(profileSession: ProfileSession, assistant: AssistantSession?) {
        self.profileSession = profileSession
        self.assistant = assistant
        _look = State(initialValue: profileSession.profile.spirit)
        _name = State(initialValue: profileSession.profile.assistantName ?? "")
        _tone = State(initialValue: profileSession.profile.assistantLook.tone)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DSSpace.l) {
                Toggle(isOn: $hasSeason) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("appearance.season").font(DSFont.callout)
                        Text(hasSeason ? "appearance.season.on" : "appearance.season.off")
                            .font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                    }
                }
                .tint(DSColor.flameDeep)
                if assistant != nil {
                    Rectangle().fill(DSColor.separator).frame(height: 1)
                    SpiritView(look: look, mood: isNaming ? .listening : .calm, motion: motion)
                        .frame(height: 210)
                        .onTapGesture { motion.flash(.joy, 0.9) }
                    TextField(text: $name) { Text("meeting.name") }
                        .font(DSFont.title2)
                        .multilineTextAlignment(.center)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($isNaming)
                        .onSubmit(saveName)
                    SpiritPicker(look: $look)
                    Rectangle().fill(DSColor.separator).frame(height: 1)
                    tones
                }
            }
            .foregroundStyle(DSColor.textPrimary)
            .padding(DSSpace.page)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DSColor.background.ignoresSafeArea())
        .navigationTitle(Text("appearance.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: look) { _, new in
            motion.flash(.surprise, 0.35)
            if !profileSession.setSpirit(new) { saveFailed = true }
        }
        .onChange(of: isNaming) { _, focused in if !focused { saveName() } }
        .onDisappear(perform: saveName)
        .alert(Text("error.save.title"), isPresented: $saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var tones: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("assistant.customize.tone").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
            ForEach(AssistantTone.allCases) { value in
                Button { setTone(value) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.key("assistant.tone.\(value.rawValue)"))
                                .font(DSFont.callout.weight(tone == value ? .semibold : .regular))
                            Text(L10n.key("assistant.tone.\(value.rawValue).hint"))
                                .font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer()
                        if tone == value { Drawing("ok", .line, size: 18) }
                    }
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tone == value ? .isSelected : [])
            }
        }
    }

    /// A refused name (a link, a number, too long) is not kept: the previous one comes back.
    private func saveName() {
        let typed = AssistantName.normalized(name)
        guard typed != (profileSession.profile.assistantName ?? "") else { return }
        guard typed.isEmpty || AssistantName.problem(typed) == nil else {
            name = profileSession.profile.assistantName ?? ""
            return
        }
        profileSession.profile.assistantName = AssistantName.clean(typed)
        save()
        assistant?.updateName(profileSession.profile.assistantName)
    }

    private func setTone(_ value: AssistantTone) {
        tone = value
        profileSession.profile.assistantLook.tone = value
        save()
        assistant?.updateLook(profileSession.profile.assistantLook)
    }

    private func save() {
        do { try profileSession.store.save(profileSession.profile) } catch {
            profileSession.store.discardChanges()
            saveFailed = true
        }
    }
}
