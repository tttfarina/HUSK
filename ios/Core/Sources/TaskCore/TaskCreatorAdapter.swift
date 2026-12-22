import Foundation
import CaptureCore

/// Plugs `TaskStore` into the capture feature: "turn into task" creates a real task.
/// `TaskCreating` is not main-actor isolated, but the capture view model calls it on the
/// main actor, so we assert that isolation instead of hopping.
public struct TaskCreatorAdapter: TaskCreating {
    private let store: TaskStore

    @MainActor
    public init(store: TaskStore) {
        self.store = store
    }

    public func createTask(title: String) throws {
        try MainActor.assumeIsolated {
            try store.createFromNote(text: title)
        }
    }
}
