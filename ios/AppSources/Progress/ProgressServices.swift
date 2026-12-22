import SwiftUI
import Observation
import SwiftData
import ProgressCore

/// The growth counter as the views see it: the saved state, kept in memory and refreshed after each change.
/// Everything is local (no network). A failed save never blocks the person: the counter just stays as it was.
@MainActor
@Observable
final class ProgressServices {
    private(set) var state: ProgressState
    @ObservationIgnored private let store: ProgressStore

    init(context: ModelContext) {
        let store = ProgressStore(context: context)
        self.store = store
        self.state = (try? store.state()) ?? ProgressState()
    }

    /// Records one useful action (done task, finished timer, planning). Silent: nothing is shown here.
    func record(_ activity: ProgressActivity) {
        guard (try? store.record(activity)) != nil else { return }
        refresh()
    }

    func chooseElement(_ element: GrowingElement) { change { try store.chooseElement(element) } }
    func setEnabled(_ enabled: Bool) { change { try store.setEnabled(enabled) } }
    func setAnimatesGrowth(_ animates: Bool) { change { try store.setAnimatesGrowth(animates) } }

    /// "Erase my progress": back to a fresh seed.
    @discardableResult
    func erase() -> Bool {
        let done = (try? store.erase()) != nil
        refresh()
        return done
    }

    private func change(_ work: () throws -> Void) {
        try? work()
        refresh()
    }

    private func refresh() {
        state = (try? store.state()) ?? state
    }
}

// MARK: Environment

private struct ProgressServicesKey: EnvironmentKey {
    static let defaultValue: ProgressServices? = nil
}

extension EnvironmentValues {
    /// The growth counter, when available (set once by the root view).
    var progress: ProgressServices? {
        get { self[ProgressServicesKey.self] }
        set { self[ProgressServicesKey.self] = newValue }
    }
}
