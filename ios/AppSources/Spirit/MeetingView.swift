import SwiftUI
import OnboardingCore
import ProfileCore

/// The first meeting with the spirit: a spark, its look, its name, and what it is (an AI that proposes; the person
/// decides).
struct MeetingView: View {
    let profileSession: ProfileSession
    let onFinished: () -> Void

    private enum Stage: Int { case spark, growing, look, name, hello }

    @State private var stage = Stage.spark
    @State private var look: SpiritLook
    @State private var name = ""
    @State private var motion = SpiritMotion(growth: 0.06)
    @FocusState private var isNaming: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(profileSession: ProfileSession, onFinished: @escaping () -> Void) {
        self.profileSession = profileSession
        self.onFinished = onFinished
        _look = State(initialValue: profileSession.profile.spirit)
    }

    private var canName: Bool { AssistantName.problem(name) == nil }

    private var mood: SpiritMood {
        switch stage {
        case .spark, .growing, .look: return .calm
        case .name: return canName ? .tender : .listening
        case .hello: return .proud
        }
    }

    var body: some View {
        VStack(spacing: DSSpace.l) {
            Spacer(minLength: 0)
            title
                .font(DSFont.title)
                .multilineTextAlignment(.center)
                .frame(minHeight: 72, alignment: .bottom)
                .accessibilityAddTraits(.isHeader)
            SpiritView(look: look, mood: mood, growth: stage == .spark ? 0.06 : 1, motion: motion)
                .frame(maxWidth: .infinity)
                .frame(height: stage == .name ? 190 : 290)
                .contentShape(Rectangle())
                .onTapGesture(perform: touch)
                .gesture(DragGesture(minimumDistance: 24).onEnded { value in
                    guard stage == .look, abs(value.translation.width) > 36 else { return }
                    turnNature(value.translation.width < 0 ? 1 : -1)
                })
                .accessibilityElement()
                .accessibilityLabel(Text(stage == .spark ? "meeting.spark" : "meeting.spirit"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, touch)
            content
                .frame(maxWidth: 460)
                .transition(.opacity)
            Spacer(minLength: 0)
        }
        .padding(DSSpace.page)
        .foregroundStyle(DSColor.textPrimary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DSColor.background.ignoresSafeArea())
        .animation(reduceMotion ? nil : DSMotion.settle, value: stage)
        .onChange(of: look) { _, new in
            motion.flash(.surprise, 0.35)
            profileSession.setSpirit(new)
        }
    }

    @ViewBuilder
    private var title: some View {
        switch stage {
        case .spark: Text("meeting.spark")
        case .growing: Text(verbatim: " ")
        case .look: Text("meeting.look")
        case .name: Text("meeting.askName")
        case .hello: Text("meeting.hello \(AssistantName.normalized(name))")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .spark, .growing:
            Color.clear.frame(height: 120)
        case .look:
            VStack(spacing: DSSpace.l) {
                SpiritPicker(look: $look)
                button("meeting.continue") { stage = .name; isNaming = true }
            }
        case .name:
            VStack(spacing: DSSpace.l) {
                TextField(text: $name) { Text("meeting.name") }
                    .font(DSFont.title2)
                    .multilineTextAlignment(.center)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($isNaming)
                    .onSubmit { if canName { settleName() } }
                HStack(spacing: DSSpace.xl) {
                    ForEach(SpiritLook.nameSuggestions, id: \.self) { suggestion in
                        Button {
                            name = suggestion
                            motion.flash(.joy, 0.7)
                        } label: {
                            Text(verbatim: suggestion).font(DSFont.callout).foregroundStyle(DSColor.textSecondary)
                                .frame(minHeight: DSMetrics.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                button("meeting.itsName", action: settleName).disabled(!canName).opacity(canName ? 1 : 0.35)
            }
        case .hello:
            VStack(spacing: DSSpace.xl) {
                Text("meeting.honest").font(DSFont.callout).foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.center)
                button("meeting.start", action: finish)
            }
        }
    }

    private func button(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DSFont.callout.weight(.medium))
                .foregroundStyle(DSColor.onAccent)
                .padding(.horizontal, DSSpace.xl)
                .frame(minHeight: 48)
                .background(Capsule().fill(DSColor.accent))
        }
        .buttonStyle(.plain)
    }

    private func touch() {
        switch stage {
        case .spark:
            stage = .growing
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 1500))
                if stage == .growing { stage = .look }
            }
        case .look: turnNature(1)
        case .growing: break
        case .name, .hello: motion.flash(.joy, 0.9)
        }
    }

    private func turnNature(_ step: Int) {
        let all = SpiritNature.allCases
        let index = all.firstIndex(of: look.nature) ?? 0
        let nature = all[(index + step + all.count) % all.count]
        look = SpiritLook(nature: nature, tint: nature.naturalTint, eyes: look.eyes)
    }

    private func settleName() {
        isNaming = false
        profileSession.profile.assistantName = AssistantName.clean(name)
        motion.flash(.joy, 1.4)
        stage = .hello
    }

    private func finish() {
        let profile = profileSession.profile
        profile.spiritMetAt = Date()
        // Also marks the introduction as seen, so that nothing else comes back at the next opening.
        try? IntroductionFlow(profile: profile, store: profileSession.store).skip()
        try? profileSession.store.save(profile)
        onFinished()
    }
}
