import SwiftUI
import ProfileCore

/// Welcome questionnaire: one question per screen, the reason shown under it,
/// everything skippable except the name.
struct QuestionnaireView: View {
    let questionnaire: ProfileQuestionnaire
    @State private var saveFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            header
            if let question = questionnaire.current {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(LocalizedStringKey("profile.q.\(question.rawValue).title"))
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Label {
                            Text(LocalizedStringKey("profile.q.\(question.rawValue).reason"))
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        ProfileQuestionInput(profile: questionnaire.profile, question: question)
                    }
                    .padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .id(question)
                .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                buttons(for: question)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: questionnaire.current)
        .onChange(of: scenePhase) { _, phase in
            // Keeps what was typed if the app is interrupted.
            if phase != .active { try? questionnaire.saveProgress() }
        }
        .alert(Text("error.save.title"), isPresented: $saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { run { try questionnaire.back() } } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .opacity(questionnaire.canGoBack ? 1 : 0)
            .disabled(!questionnaire.canGoBack)
            .accessibilityLabel(Text("profile.back"))
            .accessibilityHidden(!questionnaire.canGoBack)

            ProgressView(value: questionnaire.progress)
                .accessibilityLabel(Text("profile.progress"))
                .accessibilityValue(Text(questionnaire.progress, format: .percent.precision(.fractionLength(0))))
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private func buttons(for question: ProfileQuestion) -> some View {
        let isLast = questionnaire.questions.last == question
        return VStack(spacing: 8) {
            Button { run { try questionnaire.next() } } label: {
                Text(LocalizedStringKey(isLast ? "profile.finish" : "profile.next"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!questionnaire.canAdvance)

            if !question.isRequired {
                Button { run { try questionnaire.skip() } } label: {
                    Text(LocalizedStringKey(Self.isSensitive(question) ? "profile.skip.private" : "profile.skip"))
                        .frame(minHeight: 44)
                }
            }
        }
        .padding()
    }

    private static func isSensitive(_ question: ProfileQuestion) -> Bool {
        [.birthDate, .childrenCount, .childAgeBands, .difficulties].contains(question)
    }

    /// Only a save failure is reported, in a calm message: no profile content, no technical detail.
    private func run(_ action: () throws -> Void) {
        do { try action() } catch ProfileError.nameRequired { /* the button is disabled anyway */ } catch { saveFailed = true }
    }
}
