import Foundation
import Observation
import TaskCore

/// What "Add to my day" did.
public enum ShoppingDayResult: Equatable, Sendable {
    case created
    /// A "do the shopping" task for today already exists: nothing was duplicated.
    case alreadyPlanned
    /// Nothing left to buy.
    case nothingToBuy
}

/// State of the shopping screen. No UI code here.
@MainActor
@Observable
public final class ShoppingViewModel {
    public private(set) var items: [ShoppingItem] = []
    /// Summary of the last paste or entry, for a discreet message.
    public private(set) var lastAdd: ShoppingAddResult?
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false
    /// Set when the last entry was refused (nothing usable, text too long).
    public private(set) var lastError: ShoppingError?

    private let store: ShoppingStore
    private let taskStore: TaskStore
    private let now: () -> Date
    private let calendar: Calendar

    public init(
        store: ShoppingStore, taskStore: TaskStore,
        now: @escaping () -> Date = Date.init, calendar: Calendar = .current
    ) {
        self.store = store
        self.taskStore = taskStore
        self.now = now
        self.calendar = calendar
        reload()
    }

    public func reload() {
        do { items = try store.allItems() } catch { saveFailed = true }
    }

    public var toBuy: [ShoppingItem] { items.filter { !$0.isChecked } }
    public var checked: [ShoppingItem] { items.filter(\.isChecked) }

    /// Adds the text, one article per line. Returns true when something was added or brought back.
    @discardableResult
    public func add(_ text: String) -> Bool {
        lastError = nil
        lastAdd = nil
        var changed = false
        do {
            let result = try store.add(text: text)
            lastAdd = result
            changed = result.changedCount > 0
        } catch let error as ShoppingError {
            lastError = error
        } catch {
            saveFailed = true
        }
        reload()
        return changed
    }

    public func toggle(_ item: ShoppingItem) {
        perform { _ = try store.toggle(item) }
    }

    @discardableResult
    public func update(_ item: ShoppingItem, name: String, quantity: String?) -> Bool {
        lastError = nil
        var ok = false
        do {
            try store.update(item, name: name, quantity: quantity)
            ok = true
        } catch let error as ShoppingError {
            lastError = error
        } catch {
            saveFailed = true
        }
        reload()
        return ok
    }

    public func delete(_ item: ShoppingItem) {
        perform { try store.delete(item) }
    }

    /// "Empty ticked articles".
    public func clearChecked() {
        perform { _ = try store.clearChecked() }
    }

    /// Creates a "Do the shopping" task planned today, sized from the number of articles to buy.
    /// `title` is the localized title, given by the app. Never creates two of them for the same day.
    @discardableResult
    public func addToMyDay(title: String) -> ShoppingDayResult {
        let count = toBuy.count
        guard count > 0 else { return .nothingToBuy }
        let date = now()
        do {
            let existing = try taskStore.allTasks().contains { task in
                task.domain == .shopping && task.state != .done && task.title == title
                    && task.plannedDate.map { calendar.isDate($0, inSameDayAs: date) } == true
            }
            if existing { return .alreadyPlanned }
            try taskStore.createOrganized(
                title: title, domain: .shopping,
                estimatedMinutes: ShoppingEstimate.minutes(forItemCount: count), plannedDate: date)
            return .created
        } catch let error as TaskError {
            // Only possible if the app gives an empty or oversized title: a programming error.
            assertionFailure("Invalid shopping task title: \(error)")
            return .nothingToBuy
        } catch {
            saveFailed = true
            return .nothingToBuy
        }
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { saveFailed = true }
        reload()
    }
}
