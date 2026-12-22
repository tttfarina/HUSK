import SwiftUI
import ConversationCore

/// A sentence that appears word by word, quickly (see `TextReveal`: never more than about 0.6 s in all). Touching it
/// shows everything at once. With "Reduce motion", or when `animated` is false, the whole text is there from the start.
///
/// The final text is laid out (invisibly) from the first moment, so the bubble keeps its size and nothing jumps.
/// The accessibility label belongs to the bubble around this view: VoiceOver always reads the whole sentence.
struct RevealingText: View {
    let text: String
    let animated: Bool

    @State private var shown: Int
    @State private var skipped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(text: String, animated: Bool) {
        self.text = text
        self.animated = animated
        _shown = State(initialValue: animated ? 0 : TextReveal.wordCount(text))
    }

    private var total: Int { TextReveal.wordCount(text) }

    var body: some View {
        Text(text)
            .opacity(0)
            .overlay(alignment: .topLeading) {
                Text(TextReveal.prefix(of: text, words: shown))
            }
            .contentShape(Rectangle())
            .onTapGesture {
                skipped = true
                shown = total
            }
            .task(id: animated) { await reveal() }
    }

    private func reveal() async {
        if !animated || reduceMotion {
            shown = total
            return
        }
        guard shown < total else { return }
        let plan = TextReveal.plan(for: text, animated: true)
        for count in 1...total {
            try? await Task.sleep(for: .seconds(plan.perWordDelay))
            if Task.isCancelled || skipped { return }
            shown = max(shown, count)
        }
    }
}
