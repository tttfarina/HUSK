import SwiftUI
import ProfileCore

/// The assistant's face: a circle with the initial of its name, in the system accent colour.
struct AssistantAvatar: View {
    let name: String?
    var size: CGFloat = 36

    var body: some View {
        Text(AssistantName.initial(name))
            .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.accentColor))
            .accessibilityHidden(true)
    }
}
