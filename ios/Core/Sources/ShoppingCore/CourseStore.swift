import Foundation
import SwiftData
import TaskCore

/// The whole life of the shopping: prepare a list, validate it for a day, tick in the shop, put it away, redo it.
/// Works on the device only. The list being prepared is the same one the assistant adds to.
@MainActor
public final class CourseStore {
    let context: ModelContext
    let taskStore: TaskStore
    let now: () -> Date
    let calendar: Calendar

    public init(
        context: ModelContext, taskStore: TaskStore, now: @escaping () -> Date = Date.init, calendar: Calendar = .current
    ) {
        self.context = context
        self.taskStore = taskStore
        self.now = now
        self.calendar = calendar
    }

    // MARK: Reading

    /// Products of a trip, or of the list being prepared (nil), in order of addition.
    public func items(of trip: ShoppingTrip?) throws -> [ShoppingItem] {
        try itemsByTrip()[trip?.id] ?? []
    }

    /// All the products at once, by trip (nil: the list being prepared), each in order of addition.
    public func itemsByTrip() throws -> [UUID?: [ShoppingItem]] {
        Dictionary(grouping: try context.fetch(FetchDescriptor<ShoppingItem>()), by: \.tripID).mapValues { items in
            items.sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
        }
    }

    /// Planned trips, nearest first; those without a day come last.
    public func plannedTrips() throws -> [ShoppingTrip] {
        try context.fetch(FetchDescriptor<ShoppingTrip>()).filter { $0.doneAt == nil }
            .sorted { ($0.day ?? .distantFuture, $0.createdAt) < ($1.day ?? .distantFuture, $1.createdAt) }
    }

    /// Finished trips, latest first.
    public func pastTrips() throws -> [ShoppingTrip] {
        try context.fetch(FetchDescriptor<ShoppingTrip>()).filter { $0.doneAt != nil }
            .sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
    }

    public func readyLists() throws -> [ReadyList] {
        try context.fetch(FetchDescriptor<ReadyList>())
            .sorted { ($0.position, $0.createdAt) < ($1.position, $1.createdAt) }
    }

    // MARK: Products

    /// Adds what was typed ("2 kg de tomates cerises"). A product already there gets the new quantity on top.
    @discardableResult
    public func add(_ text: String, to trip: ShoppingTrip? = nil) throws -> ShoppingItem {
        guard let phrase = ProductReader.read(text) else { throw ShoppingError.nothingToAdd }
        guard phrase.name.count <= ShoppingLimits.nameMaxLength else { throw ShoppingError.nameTooLong }
        let items = try items(of: trip)
        if let same = items.first(where: { !$0.isChecked && $0.isSame(name: phrase.name, kind: phrase.kind) }) {
            if let amount = phrase.amount {
                merge([amount], into: same)
            }
            if same.kind == nil { same.kind = phrase.kind }
            try context.save()
            return same
        }
        guard items.count < ShoppingLimits.maxItems else { throw ShoppingError.nothingToAdd }
        let item = ShoppingItem(name: phrase.name, position: nextPosition(items), createdAt: now())
        item.tripID = trip?.id
        item.kind = phrase.kind
        item.need = ProductNeed(own: phrase.amount ?? ProductCatalog.usualAmount(of: phrase.name))
        context.insert(item)
        try context.save()
        return item
    }

    public func setAmount(_ item: ShoppingItem, _ amount: ShoppingAmount) throws {
        var need = item.need
        need.fixed = amount
        item.need = need
        try context.save()
    }

    /// Sets or clears the type. A blank text clears it.
    public func setKind(_ item: ShoppingItem, _ kind: String?) throws {
        let text = kind?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        item.kind = text.isEmpty ? nil : String(text.prefix(ShoppingLimits.nameMaxLength))
        try context.save()
    }

    public func toggle(_ item: ShoppingItem) throws {
        item.isChecked.toggle()
        item.checkedAt = item.isChecked ? now() : nil
        try context.save()
    }

    public func remove(_ item: ShoppingItem) throws {
        context.delete(item)
        try context.save()
    }

    public func empty(_ trip: ShoppingTrip?) throws {
        for item in try items(of: trip) { context.delete(item) }
        try context.save()
    }

    // MARK: Dishes and ready-made lists

    public func isIn(_ list: ReadyList) throws -> Bool {
        try items(of: nil).contains { !$0.isChecked && $0.need.sources.contains { $0.listID == list.id } }
    }

    /// Puts everything the list needs in the list being prepared.
    public func put(_ list: ReadyList) throws {
        try insert(list)
        try context.save()
    }

    /// Takes back what only this list asked for.
    public func pull(_ list: ReadyList) throws {
        try withdraw(list)
        try context.save()
    }

    /// Changes a dish or a list, and follows the change in the list being prepared.
    public func edit(_ list: ReadyList, _ change: (ReadyList) -> Void) throws {
        let present = try isIn(list)
        if present { try withdraw(list) }
        change(list)
        list.servings = min(max(list.servings, ReadyList.servingsRange.lowerBound), ReadyList.servingsRange.upperBound)
        if present { try insert(list) }
        try context.save()
    }

    @discardableResult
    public func createList(name: String, isDish: Bool, lines: [ReadyLine] = []) throws -> ReadyList {
        let clean = name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !clean.isEmpty else { throw ShoppingError.emptyName }
        guard clean.count <= ShoppingLimits.nameMaxLength else { throw ShoppingError.nameTooLong }
        let position = (try readyLists().map(\.position).max() ?? -1) + 1
        let list = ReadyList(
            name: ProductReader.capitalized(clean), isDish: isDish, servings: isDish ? 2 : 1, lines: lines,
            position: position, createdAt: now())
        context.insert(list)
        try context.save()
        return list
    }

    public func deleteList(_ list: ReadyList) throws {
        try withdraw(list)
        context.delete(list)
        try context.save()
    }

    /// The products of the list being prepared, as lines of a new ready-made list.
    public func linesOfPreparedList() throws -> [ReadyLine] {
        try items(of: nil).map { ReadyLine(name: $0.name, amount: $0.totals[0], kind: $0.kind) }
    }

    /// The dishes and lists offered the first time, once.
    public func seedIfNeeded(french: Bool) throws {
        guard try context.fetch(FetchDescriptor<ReadyList>()).isEmpty else { return }
        for (index, sample) in ReadySamples.all(french: french).enumerated() {
            sample.position = index
            sample.createdAt = now()
            context.insert(sample)
        }
        try context.save()
    }

    // MARK: Trips

    /// The day proposed for the next trip: the usual weekday, free, within two weeks.
    public func suggestedDay() throws -> Date? {
        let past = try pastTrips().compactMap { $0.day ?? $0.doneAt }
        let taken = try plannedTrips().compactMap(\.day)
        return CourseDay.suggested(past: past, taken: taken, today: now(), calendar: calendar)
    }

    /// Validates the list being prepared for a day. Joins the trip already planned that day, if any.
    /// `title` is the localized title of the calendar task. Returns nil when the list is empty.
    @discardableResult
    public func validate(on day: Date?, title: String) throws -> ShoppingTrip? {
        let products = try items(of: nil).filter { !$0.isChecked }
        guard !products.isEmpty else { return nil }
        let start = day.map { calendar.startOfDay(for: $0) }
        if let start, let existing = try plannedTrips().first(where: { $0.day == start }) {
            for item in products { try join(item, to: existing) }
            try updateTask(of: existing, title: title)
            try context.save()
            return existing
        }
        let trip = ShoppingTrip(day: start, createdAt: now())
        context.insert(trip)
        for item in products { item.tripID = trip.id }
        try updateTask(of: trip, title: title)
        try context.save()
        return trip
    }

    /// The trips follow their task when it was moved in the calendar. A task deleted there leaves the trip without a day.
    /// The link is kept, so that undoing the deletion puts the trip back on its day.
    public func followCalendar() throws {
        var changed = false
        for trip in try plannedTrips() {
            guard let id = trip.taskID else { continue }
            let day = try taskStore.task(id: id)?.plannedDate.map { calendar.startOfDay(for: $0) }
            guard day != trip.day else { continue }
            trip.day = day
            changed = true
        }
        if changed { try context.save() }
    }

    /// Moves a planned trip. Two trips on the same day become one.
    @discardableResult
    public func move(_ trip: ShoppingTrip, to day: Date, title: String) throws -> ShoppingTrip {
        let start = calendar.startOfDay(for: day)
        if let other = try plannedTrips().first(where: { $0.day == start && $0.id != trip.id }) {
            for item in try items(of: trip) { try join(item, to: other) }
            try deleteTask(of: trip)
            context.delete(trip)
            try updateTask(of: other, title: title)
            try context.save()
            return other
        }
        trip.day = start
        try updateTask(of: trip, title: title)
        try context.save()
        return trip
    }

    /// Copies the products of a trip (planned or past) into the list being prepared. Returns how many were taken.
    @discardableResult
    public func copy(_ trip: ShoppingTrip) throws -> Int {
        let products = try items(of: trip)
        for item in products {
            let copy = ShoppingItem(name: item.name, quantity: item.quantity, position: 0, createdAt: now())
            copy.kind = item.kind
            copy.needData = item.needData
            context.insert(copy)
            try join(copy, to: nil)
        }
        try context.save()
        return products.count
    }

    public func delete(_ trip: ShoppingTrip) throws {
        for item in try items(of: trip) { context.delete(item) }
        if trip.doneAt == nil { try deleteTask(of: trip) }
        context.delete(trip)
        try context.save()
    }

    /// "Courses terminées": what is in the basket goes to the past trips, the rest returns to the list being
    /// prepared. Returns how many products are kept for later.
    @discardableResult
    public func finish(_ trip: ShoppingTrip) throws -> Int {
        let left = try items(of: trip).filter { !$0.isChecked }
        for item in left { try join(item, to: nil) }
        trip.doneAt = now()
        if let id = trip.taskID, let task = try taskStore.task(id: id), task.state != .done {
            try taskStore.setState(task, .done)
        }
        try context.save()
        return left.count
    }

    // MARK: Private

    private func nextPosition(_ items: [ShoppingItem]) -> Int { (items.map(\.position).max() ?? -1) + 1 }

    private func insert(_ list: ReadyList) throws {
        var items = try items(of: nil)
        for line in list.needed {
            let source = ProductNeed.Source(listID: list.id, amount: list.scaled(line))
            if let same = items.first(where: { !$0.isChecked && $0.isSame(name: line.name, kind: line.kind) }) {
                var need = same.need
                // What was set by hand becomes the base the dish adds to: the dishes already there keep their share.
                if let fixed = need.fixed {
                    let shared = need.sources.filter { $0.amount.unit == fixed.unit }.reduce(0) { $0 + $1.amount.value }
                    if need.own != nil, fixed.value > shared {
                        need.own = ShoppingAmount(fixed.value - shared, fixed.unit)
                    }
                    need.fixed = nil
                }
                need.sources.append(source)
                same.need = need
                if same.kind == nil { same.kind = line.kind }
            } else {
                let item = ShoppingItem(name: line.name, position: nextPosition(items), createdAt: now())
                item.kind = line.kind
                item.need = ProductNeed(sources: [source])
                context.insert(item)
                items.append(item)
            }
        }
    }

    private func withdraw(_ list: ReadyList) throws {
        for item in try items(of: nil) where !item.isChecked {
            var need = item.need
            guard need.sources.contains(where: { $0.listID == list.id }) else { continue }
            need.sources.removeAll { $0.listID == list.id }
            if need.own == nil && need.sources.isEmpty {
                context.delete(item)
            } else {
                if need.own == nil { need.fixed = nil }
                item.need = need
            }
        }
    }

    /// Puts a product in a list, on top of the same one if it is already there.
    private func join(_ item: ShoppingItem, to trip: ShoppingTrip?) throws {
        let others = try items(of: trip).filter { $0.id != item.id }
        if let same = others.first(where: { !$0.isChecked && $0.isSame(name: item.name, kind: item.kind) }) {
            var need = same.need
            let extra = item.need
            if need.fixed == nil && extra.fixed == nil && (need.own == nil || extra.own == nil) {
                need.own = need.own ?? extra.own
                need.sources += extra.sources
                same.need = need
            } else {
                merge(item.totals, into: same)
            }
            if same.kind == nil { same.kind = item.kind }
            context.delete(item)
        } else {
            item.tripID = trip?.id
            item.isChecked = false
            item.checkedAt = nil
            item.position = nextPosition(others)
        }
    }

    /// Adds amounts to a product. Units that do not mix are kept side by side, as a source of their own.
    private func merge(_ amounts: [ShoppingAmount], into item: ShoppingItem) {
        var need = item.need
        for amount in amounts {
            if let fixed = need.fixed, fixed.unit == amount.unit {
                need.fixed?.value += amount.value
            } else if need.fixed == nil, let own = need.own, own.unit == amount.unit {
                need.own?.value += amount.value
            } else {
                if let fixed = need.fixed {
                    need = ProductNeed(own: fixed)
                }
                if need.own == nil { need.own = amount } else {
                    need.sources.append(.init(listID: item.id, amount: amount))
                }
            }
        }
        item.need = need
    }

    private func updateTask(of trip: ShoppingTrip, title: String) throws {
        guard let day = trip.day else { return try deleteTask(of: trip) }
        let minutes = ShoppingEstimate.minutes(forItemCount: try items(of: trip).count)
        if let id = trip.taskID, let task = try taskStore.task(id: id) {
            try taskStore.setSchedule(task, plannedDate: day, startMinute: task.startMinuteOfDay, minutes: minutes)
        } else {
            trip.taskID = try taskStore.createOrganized(
                title: title, domain: .shopping, estimatedMinutes: minutes, plannedDate: day).id
        }
    }

    private func deleteTask(of trip: ShoppingTrip) throws {
        if let id = trip.taskID, let task = try taskStore.task(id: id) { try taskStore.delete(task) }
        trip.taskID = nil
    }
}

/// Which day to propose for the next shopping trip.
public enum CourseDay {
    /// The weekday of most past trips (the latest one wins a tie), else tomorrow. Skips the days already taken, one
    /// week at a time. Nil beyond two weeks.
    public static func suggested(past: [Date], taken: [Date], today: Date, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: today)
        var counts: [Int: Int] = [:]
        for date in past { counts[calendar.component(.weekday, from: date), default: 0] += 1 }
        var offset = 1
        if let most = counts.values.max(),
           let latest = past.sorted(by: >).first(where: { counts[calendar.component(.weekday, from: $0)] == most }) {
            offset = (calendar.component(.weekday, from: latest) - calendar.component(.weekday, from: start) + 7) % 7
        }
        while offset <= 14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            if !taken.contains(where: { calendar.isDate($0, inSameDayAs: day) }) { return day }
            offset += 7
        }
        return nil
    }
}
