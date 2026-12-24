import Foundation
import SwiftData
import TaskCore

/// A copy of the shopping taken just before a gesture: products, trips, dishes and lists, plus the calendar tasks of
/// the trips. "Annuler" puts everything back.
public struct CourseBackup {
    struct Product {
        let id: UUID, name: String, quantity: String?, isChecked: Bool, checkedAt: Date?, position: Int, created: Date
        let trip: UUID?, kind: String?, need: Data?
    }
    struct Trip { let id: UUID, day: Date?, doneAt: Date?, task: UUID?, created: Date }
    struct List {
        let id: UUID, name: String, isDish: Bool, drawing: String?, servings: Int, base: Int, minutes: Int
        let lines: Data?, steps: Data?, position: Int, created: Date
    }
    let products: [Product]
    let trips: [Trip]
    let lists: [List]
    let tasks: TaskBackup
}

extension CourseStore {
    public func backup() throws -> CourseBackup {
        CourseBackup(
            products: try context.fetch(FetchDescriptor<ShoppingItem>()).map {
                CourseBackup.Product(
                    id: $0.id, name: $0.name, quantity: $0.quantity, isChecked: $0.isChecked, checkedAt: $0.checkedAt,
                    position: $0.position, created: $0.createdAt, trip: $0.tripID, kind: $0.kind, need: $0.needData)
            },
            trips: try context.fetch(FetchDescriptor<ShoppingTrip>()).map {
                CourseBackup.Trip(id: $0.id, day: $0.day, doneAt: $0.doneAt, task: $0.taskID, created: $0.createdAt)
            },
            lists: try context.fetch(FetchDescriptor<ReadyList>()).map {
                CourseBackup.List(
                    id: $0.id, name: $0.name, isDish: $0.isDish, drawing: $0.drawing, servings: $0.servings,
                    base: $0.baseServings, minutes: $0.minutes, lines: $0.linesData, steps: $0.stepsData,
                    position: $0.position, created: $0.createdAt)
            },
            tasks: try taskStore.backup())
    }

    public func restore(_ backup: CourseBackup) throws {
        try restoreProducts(backup.products)
        try restoreTrips(backup.trips)
        try restoreLists(backup.lists)
        try context.save()
        try taskStore.restore(backup.tasks)
    }

    private func restoreProducts(_ copies: [CourseBackup.Product]) throws {
        var present: [UUID: ShoppingItem] = [:]
        for item in try context.fetch(FetchDescriptor<ShoppingItem>()) { present[item.id] = item }
        for copy in copies {
            let item: ShoppingItem
            if let found = present.removeValue(forKey: copy.id) {
                item = found
            } else {
                item = ShoppingItem(id: copy.id, name: copy.name, position: copy.position, createdAt: copy.created)
                context.insert(item)
            }
            item.name = copy.name
            item.quantity = copy.quantity
            item.isChecked = copy.isChecked
            item.checkedAt = copy.checkedAt
            item.position = copy.position
            item.tripID = copy.trip
            item.kind = copy.kind
            item.needData = copy.need
        }
        for added in present.values { context.delete(added) }
    }

    private func restoreTrips(_ copies: [CourseBackup.Trip]) throws {
        var present: [UUID: ShoppingTrip] = [:]
        for trip in try context.fetch(FetchDescriptor<ShoppingTrip>()) { present[trip.id] = trip }
        for copy in copies {
            let trip: ShoppingTrip
            if let found = present.removeValue(forKey: copy.id) {
                trip = found
            } else {
                trip = ShoppingTrip(id: copy.id, createdAt: copy.created)
                context.insert(trip)
            }
            trip.day = copy.day
            trip.doneAt = copy.doneAt
            trip.taskID = copy.task
        }
        for added in present.values { context.delete(added) }
    }

    private func restoreLists(_ copies: [CourseBackup.List]) throws {
        var present: [UUID: ReadyList] = [:]
        for list in try context.fetch(FetchDescriptor<ReadyList>()) { present[list.id] = list }
        for copy in copies {
            let list: ReadyList
            if let found = present.removeValue(forKey: copy.id) {
                list = found
            } else {
                list = ReadyList(
                    id: copy.id, name: copy.name, isDish: copy.isDish, position: copy.position, createdAt: copy.created)
                context.insert(list)
            }
            list.name = copy.name
            list.isDish = copy.isDish
            list.drawing = copy.drawing
            list.servings = copy.servings
            list.baseServings = copy.base
            list.minutes = copy.minutes
            list.linesData = copy.lines
            list.stepsData = copy.steps
            list.position = copy.position
        }
        for added in present.values { context.delete(added) }
    }
}
