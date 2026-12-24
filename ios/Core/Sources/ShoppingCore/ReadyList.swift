import Foundation
import SwiftData

/// One line of a dish or of a ready-made list, for `baseServings` people.
public struct ReadyLine: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: ShoppingAmount
    public var kind: String?
    /// Already in the cupboard: not added to the shopping list.
    public var isAtHome: Bool

    public init(id: UUID = UUID(), name: String, amount: ShoppingAmount, kind: String? = nil, isAtHome: Bool = false) {
        self.id = id
        self.name = name
        self.amount = amount
        self.kind = kind
        self.isAtHome = isAtHome
    }
}

public struct ReadyStep: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var minutes: Int

    public init(id: UUID = UUID(), text: String, minutes: Int) {
        self.id = id
        self.text = text
        self.minutes = minutes
    }
}

/// A list kept to be used again: a dish (its ingredients) or a list of the person ("Ménage", "Bébé").
@Model
public final class ReadyList {
    @Attribute(.unique) public var id: UUID
    public var name: String
    /// True for a dish: it has portions and steps.
    public var isDish: Bool
    /// Key of the drawing of the plate. Nil = an empty plate.
    public var drawing: String?
    public var servings: Int
    public var baseServings: Int
    public var minutes: Int
    public var linesData: Data?
    public var stepsData: Data?
    public var position: Int
    public var createdAt: Date

    public init(
        id: UUID = UUID(), name: String, isDish: Bool, drawing: String? = nil, servings: Int = 1, minutes: Int = 0,
        lines: [ReadyLine] = [], steps: [ReadyStep] = [], position: Int, createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isDish = isDish
        self.drawing = drawing
        self.servings = servings
        self.baseServings = servings
        self.minutes = minutes
        self.linesData = try? JSONEncoder().encode(lines)
        self.stepsData = try? JSONEncoder().encode(steps)
        self.position = position
        self.createdAt = createdAt
    }

    public var lines: [ReadyLine] {
        get { linesData.flatMap { try? JSONDecoder().decode([ReadyLine].self, from: $0) } ?? [] }
        set { linesData = try? JSONEncoder().encode(newValue) }
    }

    public var steps: [ReadyStep] {
        get { stepsData.flatMap { try? JSONDecoder().decode([ReadyStep].self, from: $0) } ?? [] }
        set { stepsData = try? JSONEncoder().encode(newValue) }
    }

    /// What has to be bought.
    public var needed: [ReadyLine] { lines.filter { !$0.isAtHome } }

    /// The amount of a line for the present number of portions.
    public func scaled(_ line: ReadyLine) -> ShoppingAmount {
        ShoppingAmount(line.amount.value * Double(servings) / Double(max(baseServings, 1)), line.amount.unit)
    }

    public static let servingsRange = 1...12
}

/// A shopping trip: planned (`doneAt` nil) or finished. Its products are the `ShoppingItem` with its id.
@Model
public final class ShoppingTrip {
    @Attribute(.unique) public var id: UUID
    /// Start of the day it is planned on. Nil = kept without a day.
    public var day: Date?
    public var doneAt: Date?
    /// The "do the shopping" task of the calendar.
    public var taskID: UUID?
    public var createdAt: Date

    public init(id: UUID = UUID(), day: Date? = nil, createdAt: Date = Date()) {
        self.id = id
        self.day = day
        self.doneAt = nil
        self.taskID = nil
        self.createdAt = createdAt
    }
}
