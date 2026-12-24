import Foundation
import SwiftData

/// What happened when text was added to the list.
public struct ShoppingAddResult: Equatable, Sendable {
    /// New articles created.
    public let addedIDs: [UUID]
    /// Articles that were already ticked and are back on the list.
    public let revivedIDs: [UUID]
    /// Lines ignored because the article is already on the list.
    public let duplicateCount: Int
    /// Lines refused for being too long, or beyond the safety limit.
    public let skippedCount: Int

    public var changedCount: Int { addedIDs.count + revivedIDs.count }
}

/// Reads and writes the shopping list on the device (no network).
@MainActor
public final class ShoppingStore {
    private let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
    }

    /// Display order: to buy first, ticked ones at the bottom. Each group in order of addition.
    public static func displayOrder(_ items: [ShoppingItem]) -> [ShoppingItem] {
        items.sorted { a, b in
            if a.isChecked != b.isChecked { return !a.isChecked }
            if a.position != b.position { return a.position < b.position }
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public func allItems() throws -> [ShoppingItem] {
        Self.displayOrder(try prepared())
    }

    /// The products of the list being prepared. Those of planned and past trips are read by `CourseStore`.
    private func prepared() throws -> [ShoppingItem] {
        try context.fetch(FetchDescriptor<ShoppingItem>()).filter { $0.tripID == nil }
    }

    public func items(ids: [UUID]) throws -> [ShoppingItem] {
        let wanted = Set(ids)
        return try context.fetch(FetchDescriptor<ShoppingItem>()).filter { wanted.contains($0.id) }
    }

    /// Adds one article per line. A line already on the list is not added twice;
    /// if it was ticked, it comes back to buy. Throws `nothingToAdd` when no line is usable
    /// (blank text, or every line too long); nothing is changed then.
    @discardableResult
    public func add(text: String) throws -> ShoppingAddResult {
        let parsed = ShoppingParser.parse(text)
        guard !parsed.lines.isEmpty else { throw ShoppingError.nothingToAdd }

        let existing = try prepared()
        var byKey: [String: ShoppingItem] = [:]
        for item in existing { byKey[ShoppingParser.duplicateKey(item.name)] = item }
        var nextPosition = (existing.map(\.position).max() ?? -1) + 1
        var count = existing.count
        let date = now()

        var added: [UUID] = []
        var revived: [UUID] = []
        var duplicates = 0
        var skipped = parsed.tooLongCount
        for line in parsed.lines {
            let key = ShoppingParser.duplicateKey(line.name)
            if let found = byKey[key] {
                if found.isChecked {
                    found.isChecked = false
                    found.checkedAt = nil
                    found.position = nextPosition
                    nextPosition += 1
                    revived.append(found.id)
                } else {
                    duplicates += 1
                }
                continue
            }
            guard count < ShoppingLimits.maxItems else { skipped += 1; continue }
            let quantity = line.quantity.flatMap { $0.count <= ShoppingLimits.quantityMaxLength ? $0 : nil }
            let item = ShoppingItem(name: line.name, quantity: quantity, position: nextPosition, createdAt: date)
            nextPosition += 1
            count += 1
            context.insert(item)
            byKey[key] = item
            added.append(item.id)
        }
        try context.save()
        return ShoppingAddResult(
            addedIDs: added, revivedIDs: revived, duplicateCount: duplicates, skippedCount: skipped)
    }

    /// Ticks or unticks an article. Returns the new value.
    @discardableResult
    public func toggle(_ item: ShoppingItem) throws -> Bool {
        item.isChecked.toggle()
        item.checkedAt = item.isChecked ? now() : nil
        try context.save()
        return item.isChecked
    }

    /// Ticks articles (used to undo a revival).
    public func check(ids: [UUID]) throws {
        let date = now()
        for item in try items(ids: ids) {
            item.isChecked = true
            item.checkedAt = date
        }
        try context.save()
    }

    /// Changes the name and the quantity. A blank quantity means "no quantity".
    /// Throws without changing anything when the name is blank or a text is too long.
    public func update(_ item: ShoppingItem, name: String, quantity: String?) throws {
        let newName = name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !newName.isEmpty else { throw ShoppingError.emptyName }
        guard newName.count <= ShoppingLimits.nameMaxLength else { throw ShoppingError.nameTooLong }
        let trimmed = quantity?.trimmingCharacters(in: .whitespacesAndNewlines)
        let newQuantity = (trimmed?.isEmpty ?? true) ? nil : trimmed
        if let newQuantity, newQuantity.count > ShoppingLimits.quantityMaxLength {
            throw ShoppingError.quantityTooLong
        }
        item.name = newName
        // A quantity typed by hand replaces what was computed from the dishes.
        if item.quantity != newQuantity { item.needData = nil }
        item.quantity = newQuantity
        try context.save()
    }

    public func delete(_ item: ShoppingItem) throws {
        context.delete(item)
        try context.save()
    }

    public func deleteItems(ids: [UUID]) throws {
        for item in try items(ids: ids) { context.delete(item) }
        try context.save()
    }

    /// Removes every ticked article. Returns how many were removed.
    @discardableResult
    public func clearChecked() throws -> Int {
        let checked = try prepared().filter(\.isChecked)
        for item in checked { context.delete(item) }
        try context.save()
        return checked.count
    }
}
