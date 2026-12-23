import Foundation

/// How the assistant screen opens: just the greeting, the keyboard ready, or already listening.
enum AssistantStart: String, Identifiable {
    case home, typing, voice
    var id: String { rawValue }
}
