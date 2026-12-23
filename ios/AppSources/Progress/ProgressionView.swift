import SwiftUI
import OnboardingCore
import ProfileCore
import ProgressCore

/// The progress screen (a sheet): something small and alive that grows with the days you were active. It never wilts and
/// never goes back; days without action take nothing away (at worst it rests). Under it, three simple numbers.
struct ProgressionView: View {
    let progress: ProgressServices
    let assistant: AssistantSession?
    let profileSession: ProfileSession
    let services: OrganizerServices
    let onPlanChanged: () -> Void

    @State private var showsMore = false
    /// True while the element springs up after a new stage was reached.
    @State private var growing = false
    /// A stage was reached since the last visit (message of encouragement, happy face).
    @State private var justAdvanced = false
    /// The last stage the person has seen on this screen (-1 = never opened).
    @SwiftUI.AppStorage("progress.lastSeenStage") private var lastSeenStage = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss

    private var state: ProgressState { progress.state }
    private var look: AssistantLook { assistant?.look ?? profileSession.profile.assistantLook }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DSSpace.xl) {
                    if !state.isEnabled {
                        pausedCard
                    } else if let element = state.element {
                        growth(of: element)
                    } else {
                        chooser
                    }
                    statistics
                }
                .padding(DSSpace.l)
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationTitle(Text("tab.progress"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsMore = true } label: {
                        Image(systemName: "gearshape")
                            .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                    }
                    .accessibilityLabel(Text("progress.gear"))
                }
            }
        }
        .sheet(isPresented: $showsMore) {
            MeView(
                profileSession: profileSession, services: services, assistant: assistant,
                onPlanChanged: onPlanChanged)
        }
        .onAppear(perform: showGrowth)
        .onChange(of: state.stage) { showGrowth() }
        .onDisappear { justAdvanced = false }
    }

    // MARK: Growth

    @ViewBuilder
    private func growth(of element: GrowingElement) -> some View {
        let stage = state.stage
        let pose = state.pose(now: Date())
        GrowthSceneView(
            element: element, stage: stage, cosmetics: state.cosmetics, pose: pose,
            moment: DSDayMoment(hour: Calendar.current.component(.hour, from: Date())),
            settled: !growing)
            .accessibilityLabel(Text(sceneDescription(element: element, stage: stage, pose: pose)))

        VStack(spacing: DSSpace.xs) {
            Text(LocalizedStringKey("progress.stage.\(stage.rawValue)"))
                .font(DSFont.title)
                .foregroundStyle(DSColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(LocalizedStringKey("progress.element.\(element.rawValue)"))
                .font(DSFont.callout)
                .foregroundStyle(DSColor.textSecondary)
        }
        .multilineTextAlignment(.center)

        nextStageCard(stage)
        messageCard(pose: pose)
    }

    private func nextStageCard(_ stage: GrowthStage) -> some View {
        let info = state.progress
        return Card {
            HStack(spacing: DSSpace.l) {
                ProgressRing(
                    fraction: info.fraction, lineWidth: 5, tint: DSColor.accent,
                    label: "progress.ring.a11y",
                    value: Text("progress.stage.count \(stage.rawValue + 1)")
                ) {
                    Text("\(stage.rawValue + 1)/\(GrowthStage.allCases.count)")
                        .font(DSFont.figureSmall)
                        .foregroundStyle(DSColor.textPrimary)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    if let next = info.next, let days = info.activeDaysToNext {
                        Text("progress.next \(L10n.string("progress.stage.\(next.rawValue)"))")
                            .font(DSFont.headline)
                            .foregroundStyle(DSColor.textPrimary)
                        Text("progress.next.days \(days)")
                            .font(DSFont.callout)
                            .foregroundStyle(DSColor.textSecondary)
                    } else {
                        Text("progress.max")
                            .font(DSFont.headline)
                            .foregroundStyle(DSColor.textPrimary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// A sentence of the fixed bank, said by the assistant's character: only its face changes with the mood.
    private func messageCard(pose: GrowthPose) -> some View {
        let context = EncouragementBank.context(for: state, justAdvanced: justAdvanced, now: Date())
        let text = EncouragementBank.message(
            context, tone: look.tone, language: AppLanguage.current, seed: state.activeDays)
        let mood: AvatarMood = justAdvanced ? .cheer : (pose == .resting ? .rest : .normal)
        return Card(tint: DSColor.accentSoft) {
            HStack(spacing: DSSpace.m) {
                AssistantAvatar(look: look, name: assistant?.name, size: 48, mood: mood)
                Text(text)
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func sceneDescription(element: GrowingElement, stage: GrowthStage, pose: GrowthPose) -> String {
        var parts = [
            L10n.string("progress.element.\(element.rawValue)"),
            L10n.string("progress.stage.\(stage.rawValue)"),
            String(format: L10n.string("progress.stage.count %lld"), stage.rawValue + 1)
        ]
        if pose == .resting { parts.append(L10n.string("progress.resting.badge")) }
        return parts.joined(separator: ", ")
    }

    /// Plays the growth when a stage was reached since the last visit (unless animations are off).
    private func showGrowth() {
        guard state.isEnabled, state.element != nil else { return }
        let current = state.stage.rawValue
        let advanced = lastSeenStage >= 0 && current > lastSeenStage
        lastSeenStage = current
        justAdvanced = advanced
        guard advanced, state.animatesGrowth, !reduceMotion else { return }
        growing = true
        withAnimation(.easeInOut(duration: 0.9)) { growing = false }
    }

    // MARK: Choosing, paused

    private var chooser: some View {
        VStack(spacing: DSSpace.m) {
            VStack(spacing: DSSpace.xs) {
                Text("progress.choose.title")
                    .font(DSFont.title2)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("progress.choose.hint")
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            ForEach(GrowingElement.allCases) { element in
                Button { progress.chooseElement(element) } label: {
                    Card {
                        HStack(spacing: DSSpace.l) {
                            GrowthPlantView(element: element, stage: .flowers)
                                .frame(width: 96, height: 96)
                                .background(
                                    RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                                        .fill(DSColor.anytime))
                            Text(LocalizedStringKey("progress.element.\(element.rawValue)"))
                                .font(DSFont.headline)
                                .foregroundStyle(DSColor.textPrimary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .foregroundStyle(DSColor.textSecondary)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey("progress.element.\(element.rawValue)")))
            }
        }
    }

    private var pausedCard: some View {
        EmptyState(
            illustration: .sprout, title: "progress.disabled.title", message: "progress.disabled.message",
            actionTitle: "progress.enable", action: { progress.setEnabled(true) })
    }

    // MARK: Statistics

    private var statistics: some View {
        let columns = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : Array(repeating: GridItem(.flexible(), spacing: DSSpace.m), count: 3)
        return LazyVGrid(columns: columns, spacing: DSSpace.m) {
            stat(icon: "sun.max", tint: DSColor.morning, value: state.activeDays, label: "progress.stat.days")
            stat(icon: "checkmark.circle", tint: DSColor.anytime, value: state.tasksCompleted, label: "progress.stat.tasks")
            stat(icon: "timer", tint: DSColor.afternoon, value: state.focusMinutes, label: "progress.stat.minutes")
        }
    }

    private func stat(icon: String, tint: Color, value: Int, label: LocalizedStringKey) -> some View {
        Card(tint: tint, padding: DSSpace.m) {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Image(systemName: icon)
                    .foregroundStyle(DSColor.textPrimary)
                    .accessibilityHidden(true)
                Text("\(value)")
                    .font(DSFont.figureSmall)
                    .foregroundStyle(DSColor.textPrimary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(label)
                    .font(DSFont.footnote)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
