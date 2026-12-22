import SwiftUI
import OnboardingCore
import ProfileCore

/// The four introduction pages, before the short welcome (first launch) or from the settings (replay).
/// Swipe or "Next"; "Skip" at any time. One short sentence per page, a drawn illustration, no pressure.
struct IntroductionView: View {
    @State private var flow: IntroductionFlow
    @State private var saveFailed = false
    /// Called when the introduction is over (finished or skipped).
    let onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(profile: Profile, store: ProfileStore, isReplay: Bool = false, onFinished: @escaping () -> Void) {
        _flow = State(initialValue: IntroductionFlow(profile: profile, store: store, isReplay: isReplay))
        self.onFinished = onFinished
    }

    private var pageBinding: Binding<IntroPage> {
        Binding(get: { flow.page }, set: { flow.show($0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: pageBinding) {
                ForEach(flow.pages, id: \.self) { page in
                    IntroPageView(page: page, count: flow.pages.count)
                        .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            footer
        }
        .background(DSColor.background.ignoresSafeArea())
        .onChange(of: flow.page) { _, page in
            // VoiceOver hears the title of the new page.
            AccessibilityNotification.Announcement(L10n.string("intro.\(page.id).title")).post()
        }
        .alert(Text("error.save.title"), isPresented: $saveFailed) {
            Button("error.ok", role: .cancel) { onFinished() }
        } message: {
            Text("error.save.message")
        }
    }

    // MARK: Header and footer

    private var header: some View {
        HStack {
            Color.clear.frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
            Spacer()
            dots
            Spacer()
            Button { run { try flow.skip() } } label: {
                Text("intro.skip")
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.accentText)
                    .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
            }
            // Nothing to skip on the last page: the main button already ends it.
            .opacity(flow.isLast ? 0 : 1)
            .disabled(flow.isLast)
            .accessibilityHidden(flow.isLast)
        }
        .padding(.horizontal, DSSpace.m)
        .padding(.top, DSSpace.s)
    }

    /// The current dot is also larger, so colour is not the only cue.
    private var dots: some View {
        HStack(spacing: DSSpace.s) {
            ForEach(flow.pages, id: \.self) { page in
                Capsule()
                    .fill(page == flow.page ? DSColor.accent : DSColor.separator)
                    .frame(width: page == flow.page ? 22 : 8, height: 8)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: flow.page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("intro.progress \(flow.index + 1) \(flow.pages.count)"))
    }

    private var footer: some View {
        VStack(spacing: DSSpace.s) {
            SoftButton(title: flow.isLast ? "intro.start" : "intro.next") {
                if flow.isLast {
                    run { try flow.next() }
                } else {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { _ = try? flow.next() }
                }
            }
        }
        .padding(.horizontal, DSSpace.xl)
        .padding(.vertical, DSSpace.l)
    }

    /// Ends the introduction (skip, or "Start" on the last page). If the "seen" mark cannot be saved, says so:
    /// the introduction may come back once.
    private func run(_ action: () throws -> Void) {
        do {
            try action()
            onFinished()
        } catch {
            saveFailed = true
        }
    }
}

/// One page: the drawing, the title, one short sentence. Scrolls when the text size is very large.
private struct IntroPageView: View {
    let page: IntroPage
    let count: Int

    var body: some View {
        ScrollView {
            VStack(spacing: DSSpace.xl) {
                IntroIllustration(page: page)
                    .frame(maxWidth: 320)
                    .aspectRatio(1.1, contentMode: .fit)
                    .accessibilityHidden(true)
                VStack(spacing: DSSpace.m) {
                    Text(LocalizedStringKey("intro.\(page.id).title"))
                        .font(DSFont.title)
                        .foregroundStyle(DSColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(LocalizedStringKey("intro.\(page.id).body"))
                        .font(DSFont.body)
                        .foregroundStyle(DSColor.textSecondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, DSSpace.xl)
            .padding(.vertical, DSSpace.l)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("intro.progress \(page.rawValue + 1) \(count)"))
    }
}
