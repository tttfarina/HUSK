import SwiftUI
import TaskCore
import ShoppingCore

/// After a gesture, the word "Annuler" alone; what happened is only said to VoiceOver. A problem, which has nothing to
/// undo, is written. One at a time, five seconds, above the bar.
@Observable
@MainActor
final class UndoCenter {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let canUndo: Bool
        /// A second word beside "Annuler": the same change for the next days of a repeated task.
        var more: String?
    }

    /// What the second word does, and what is said after.
    struct More {
        let label: String
        let done: String
        let action: () -> Void
    }

    private(set) var message: Message?
    @ObservationIgnored private var restore: (() -> Void)?
    @ObservationIgnored private var more: More?

    func show(_ text: String, restore: (() -> Void)? = nil, more: More? = nil) {
        self.restore = restore
        self.more = more
        message = Message(text: text, canUndo: restore != nil, more: more?.label)
        AccessibilityNotification.Announcement(text).post()
    }

    /// Runs a change, then says what `message` answers (nil: nothing to say, nothing to undo). `copy` is taken before
    /// the change; without it, the message comes without "Annuler".
    func run<Result, Copy>(
        copy: Copy?, _ change: () throws -> Result, message: (Result) -> String?, changed: () -> Void,
        restore: @escaping (Copy) -> Void, more: More? = nil
    ) -> Result? {
        do {
            let result = try change()
            changed()
            if let text = message(result) {
                show(text, restore: copy.map { copy in { restore(copy) } }, more: more)
            } else {
                // A previous snapshot would also roll back this silent change.
                clear()
            }
            return result
        } catch {
            show(L10n.string("error.save"))
            changed()
            return nil
        }
    }

    func undo() {
        let action = restore
        clear()
        action?()
    }

    /// The second word. "Annuler" still puts everything back, the first change included.
    func takeMore() {
        guard let more else { return }
        let restore = restore
        clear()
        more.action()
        show(more.done, restore: restore)
    }

    func clear() {
        restore = nil
        more = nil
        message = nil
    }
}

struct UndoToast: View {
    let center: UndoCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let message = center.message {
                HStack(spacing: DSSpace.l) {
                    if !message.canUndo { Text(verbatim: message.text).font(DSFont.subheadline).lineLimit(2) }
                    if let more = message.more { word(Text(verbatim: more)) { center.takeMore() } }
                    if message.canUndo { word(Text("undo.action")) { center.undo() } }
                }
                .foregroundStyle(DSColor.onAccent)
                .padding(.horizontal, DSSpace.l)
                .frame(minHeight: DSMetrics.minTap)
                .background(Capsule().fill(DSColor.accent))
                .padding(.horizontal, DSSpace.page)
                .padding(.bottom, DSSpace.m)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .task(id: message.id) {
                    try? await Task.sleep(for: .seconds(message.more == nil ? 5 : 9))
                    if !Task.isCancelled, center.message?.id == message.id { center.clear() }
                }
            }
        }
        .animation(DSMotion.settle, value: center.message)
    }

    private func word(_ text: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            text.font(DSFont.headline).frame(minHeight: DSMetrics.minTap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
