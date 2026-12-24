import SwiftUI
import TaskCore
import ShoppingCore

/// The short message after a gesture, with "Annuler". One at a time, five seconds, above the bar.
@Observable
@MainActor
final class UndoCenter {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let canUndo: Bool
    }

    private(set) var message: Message?
    @ObservationIgnored private var restore: (() -> Void)?

    func show(_ text: String, restore: (() -> Void)? = nil) {
        self.restore = restore
        message = Message(text: text, canUndo: restore != nil)
        AccessibilityNotification.Announcement(text).post()
    }

    /// Runs a change, then says what `message` answers (nil: nothing to say, nothing to undo). `copy` is taken before
    /// the change; without it, the message comes without "Annuler".
    func run<Result, Copy>(
        copy: Copy?, _ change: () throws -> Result, message: (Result) -> String?, changed: () -> Void,
        restore: @escaping (Copy) -> Void
    ) -> Result? {
        do {
            let result = try change()
            changed()
            if let text = message(result) { show(text, restore: copy.map { copy in { restore(copy) } }) }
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

    func clear() {
        restore = nil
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
                    Text(verbatim: message.text).font(DSFont.subheadline).lineLimit(2)
                    if message.canUndo {
                        Button { center.undo() } label: {
                            Text("undo.action").font(DSFont.headline)
                                .frame(minHeight: DSMetrics.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .foregroundStyle(DSColor.onAccent)
                .padding(.horizontal, DSSpace.l)
                .frame(minHeight: DSMetrics.minTap)
                .background(Capsule().fill(DSColor.accent))
                .padding(.horizontal, DSSpace.page)
                .padding(.bottom, DSSpace.m)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .task(id: message.id) {
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled, center.message?.id == message.id { center.clear() }
                }
            }
        }
        .animation(DSMotion.settle, value: center.message)
    }
}
