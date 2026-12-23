import SwiftUI

/// Three soft dots: the assistant is writing. Still (no movement) with "Reduce motion".
/// For VoiceOver it is one element that says the name of the assistant writes.
struct TypingIndicator: View {
    let name: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    var body: some View {
        HStack(alignment: .top, spacing: DSSpace.s) {
            StarBadge()
            dots
                .padding(.horizontal, DSSpace.l)
                .padding(.vertical, DSSpace.m)
                .dsPaper(radius: DSRadius.l)
        }
        .onAppear { lifted = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("chat.typing \(name)"))
    }

    private var dots: some View {
        HStack(spacing: DSSpace.xs + 2) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(DSColor.textSecondary)
                    .frame(width: 8, height: 8)
                    .offset(y: lifted && !reduceMotion ? -4 : 0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 0.45).repeatForever(autoreverses: true).delay(Double(index) * 0.15),
                        value: lifted)
            }
        }
        .padding(.vertical, DSSpace.xs)
    }
}
