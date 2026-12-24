import Foundation
import SwiftData

/// Limits shared by the UI and the store (single source of truth).
public enum ShoppingLimits {
    public static let nameMaxLength = 100
    public static let quantityMaxLength = 20
    /// Safety net against a huge paste. Extra lines are skipped, never merged.
    public static let maxItems = 500
}

/// One line of the shopping list.
@Model
public final class ShoppingItem {
    @Attribute(.unique) public var id: UUID
    public var name: String
    /// Free text ("2", "1 kg"). Nil = no quantity.
    public var quantity: String?
    public var isChecked: Bool
    /// Order of addition. Checked items keep it; they are only displayed after the others.
    public var position: Int
    public var createdAt: Date
    public var checkedAt: Date?
    // Courses. All optional so existing stores migrate without any change (lightweight migration).
    /// The trip this product belongs to. Nil = the list being prepared.
    public var tripID: UUID?
    /// "grappe", "demi-écrémé", a brand... Nil = no matter which.
    public var kind: String?
    /// Encoded `ProductNeed` (who asked for it and how much). Nil = only the free text of `quantity`.
    public var needData: Data?

    public init(
        id: UUID = UUID(),
        name: String,
        quantity: String? = nil,
        isChecked: Bool = false,
        position: Int,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.isChecked = isChecked
        self.position = position
        self.createdAt = createdAt
        self.checkedAt = nil
        self.tripID = nil
        self.kind = nil
        self.needData = nil
    }
}

public enum ShoppingError: Error, Equatable, Sendable {
    case nameTooLong
    case quantityTooLong
    case emptyName
    /// The pasted text held no usable line.
    case nothingToAdd
}
