import SwiftUI
import ShoppingCore

/// A product on the screen. A copy, like `AgendaTask`.
struct ProductLine: Identifiable, Equatable {
    let id: UUID
    let name: String
    let kind: String?
    let quantity: String
    let amount: ShoppingAmount
    let drawing: String
    let aisle: ShopAisle
    let isChecked: Bool
}

/// A dish or a ready-made list.
struct ReadyCard: Identifiable, Equatable {
    let id: UUID
    let name: String
    let isDish: Bool
    let drawing: String
    let servings: Int
    let minutes: Int
    let lines: [ReadyLine]
    /// The quantities for the present number of portions.
    let quantities: [UUID: ShoppingAmount]
    let steps: [ReadyStep]
    let isIn: Bool

    var neededCount: Int { lines.filter { !$0.isAtHome }.count }
    /// The first three different drawings, for a list.
    var drawings: [String] {
        var found: [String] = []
        for line in lines where found.count < 3 {
            let drawing = ProductCatalog.drawing(for: line.name)
            if !found.contains(drawing) { found.append(drawing) }
        }
        return found.isEmpty ? ["bag"] : found
    }
}

struct TripCard: Identifiable, Equatable {
    let id: UUID
    let day: Date?
    let products: [ProductLine]
    let dishes: [ReadyCard]
}

/// The shopping: a list is prepared, validated for a day, then ticked in the shop. The days are always in sight.
@Observable
@MainActor
final class CoursesModel {
    enum Page: Equatable { case prepare, trip(UUID), past }

    @ObservationIgnored let store: CourseStore
    @ObservationIgnored let undo: UndoCenter
    @ObservationIgnored let flights = Flights()
    @ObservationIgnored var onChanged: () -> Void = {}
    private let calendar = Calendar.current

    private(set) var page = Page.prepare
    /// The past trip whose detail is shown.
    var openedPast: UUID?
    /// The day aimed at. The usual one is proposed; the person touches another, or the same to have none.
    private(set) var day: Date?
    private(set) var isMoving = false
    /// The product whose quantity is open.
    var edited: UUID?
    private(set) var prepared: [ProductLine] = []
    private(set) var ready: [ReadyCard] = []
    private(set) var planned: [TripCard] = []
    private(set) var past: [TripCard] = []

    init(store: CourseStore, undo: UndoCenter) {
        self.store = store
        self.undo = undo
        seedOnce()
        reload()
        day = (try? store.suggestedDay()) ?? nil
    }

    /// The dishes and lists offered at first do not come back once the person deleted them all.
    private func seedOnce() {
        let key = "courses.seeded"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        do {
            try store.seedIfNeeded(french: L10n.isFrench)
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            // Tried again at the next launch.
        }
    }

    // MARK: Reading

    func reload() {
        try? store.followCalendar()
        // Read once for all the trips and lists.
        let items = (try? store.itemsByTrip()) ?? [:]
        let waiting = items[nil] ?? []
        let used = Set(waiting.filter { !$0.isChecked }.flatMap { $0.need.sources.map(\.listID) })
        prepared = waiting.map { Self.line($0) }
        ready = ((try? store.readyLists()) ?? []).map { card($0, isIn: used.contains($0.id)) }
        planned = ((try? store.plannedTrips()) ?? []).map { trip($0, items[$0.id] ?? []) }
        past = ((try? store.pastTrips()) ?? []).map { trip($0, items[$0.id] ?? []) }
        // The app stayed open past midnight: another day is proposed.
        if let day, day < calendar.startOfDay(for: Date()) { self.day = (try? store.suggestedDay()) ?? nil }
        if case .trip(let id) = page, !planned.contains(where: { $0.id == id }) { page = .prepare }
    }

    private static func line(_ item: ShoppingItem) -> ProductLine {
        ProductLine(
            id: item.id, name: item.name, kind: item.kind, quantity: item.quantityText(french: L10n.isFrench),
            amount: item.totals.first ?? ShoppingAmount(1), drawing: ProductCatalog.drawing(for: item.name),
            aisle: ProductCatalog.aisle(of: item.name), isChecked: item.isChecked)
    }

    private func card(_ list: ReadyList, isIn: Bool) -> ReadyCard {
        let lines = list.lines
        return ReadyCard(
            id: list.id, name: list.name, isDish: list.isDish, drawing: list.drawing ?? "nul", servings: list.servings,
            minutes: list.minutes, lines: lines,
            quantities: Dictionary(lines.map { ($0.id, list.scaled($0)) }, uniquingKeysWith: { first, _ in first }),
            steps: list.steps, isIn: isIn)
    }

    private func trip(_ trip: ShoppingTrip, _ items: [ShoppingItem]) -> TripCard {
        let sources = Set(items.flatMap { $0.need.sources.map(\.listID) })
        return TripCard(
            id: trip.id, day: trip.day ?? trip.doneAt.map { calendar.startOfDay(for: $0) },
            products: items.map { Self.line($0) }, dishes: ready.filter { sources.contains($0.id) })
    }

    var openTrip: TripCard? {
        guard case .trip(let id) = page else { return nil }
        return planned.first { $0.id == id }
    }

    /// Nil on the list being prepared: the name of the list is shown.
    var title: String? {
        switch page {
        case .prepare: return nil
        case .past: return L10n.string("courses.past")
        case .trip: return openTrip.map { Self.dayName($0.day) }
        }
    }

    func plannedTrip(on date: Date) -> TripCard? { planned.first { isDay($0.day, date) } }
    func pastTrip(on date: Date) -> TripCard? { past.first { isDay($0.day, date) } }

    private func isDay(_ day: Date?, _ date: Date) -> Bool {
        day.map { calendar.isDate($0, inSameDayAs: date) } ?? false
    }

    /// Fourteen days on each side of today.
    var strip: [Date] {
        let today = calendar.startOfDay(for: Date())
        return (-14...14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    func isSelected(_ date: Date) -> Bool {
        switch page {
        case .prepare: return isDay(day, date)
        case .trip: return isDay(openTrip?.day, date)
        case .past: return isDay(past.first { $0.id == openedPast }?.day, date)
        }
    }

    /// "Aujourd'hui", "Demain", "Samedi 26", "Sans jour".
    static func dayName(_ day: Date?) -> String {
        guard let day else { return L10n.string("courses.noDay") }
        if Calendar.current.isDateInToday(day) { return L10n.string("day.today") }
        if Calendar.current.isDateInTomorrow(day) { return L10n.string("day.tomorrow") }
        return day.formatted(.dateTime.weekday(.wide).day()).withCapital
    }

    private static func dayInSentence(_ day: Date) -> String { dayName(day).localizedLowercase }

    var validateTitle: String {
        guard let day else { return L10n.string("courses.validate.noDay") }
        return plannedTrip(on: day) == nil
            ? String(localized: "courses.validate \(Self.dayInSentence(day))")
            : String(localized: "courses.join \(Self.dayInSentence(day))")
    }

    var sharedText: String {
        let lines = openTrip?.products ?? prepared
        let name = title ?? L10n.string("lists.name.shopping")
        return ([name] + lines.filter { !$0.isChecked }.map { line in
            "- \([line.name, line.kind].compactMap { $0 }.joined(separator: " ")), \(line.quantity)"
        }).joined(separator: "\n")
    }

    /// Bought often and not in the list.
    var staples: [String] {
        let present = Set(prepared.map { ProductCatalog.key($0.name) })
        let missing = ProductCatalog.staples(french: L10n.isFrench).filter { !present.contains(ProductCatalog.key($0)) }
        return Array(missing.prefix(4))
    }

    // MARK: Changing

    @discardableResult
    func act<Result>(_ change: (CourseStore) throws -> Result, message: (Result) -> String?) -> Result? {
        let (oldPage, oldDay) = (page, day)
        return undo.run(
            copy: try? store.backup(), { try change(store) }, message: message, changed: { changed() },
            restore: { [weak self] copy in
                guard let self else { return }
                try? self.store.restore(copy)
                self.page = oldPage
                self.day = oldDay
                self.changed()
            })
    }

    private func changed() {
        reload()
        onChanged()
    }

    private func item(_ id: UUID) -> ShoppingItem? {
        (try? store.itemsByTrip())?.values.joined().first { $0.id == id }
    }

    private func list(_ id: UUID) -> ReadyList? { try? store.readyLists().first { $0.id == id } }
    private func realTrip(_ id: UUID) -> ShoppingTrip? {
        (((try? store.plannedTrips()) ?? []) + ((try? store.pastTrips()) ?? [])).first { $0.id == id }
    }

    // MARK: Products

    func add(_ text: String) {
        let trip: ShoppingTrip?
        if case .trip(let id) = page { trip = realTrip(id) } else { trip = nil }
        act({ try $0.add(text, to: trip) }, message: { _ in nil })
    }

    func addAll(_ texts: [String]) {
        act({ store in try texts.addEach { _ = try store.add($0) } }, message: { count in
            String(localized: "lists.scanned \(count)")
        })
    }

    func setAmount(_ id: UUID, _ amount: ShoppingAmount) {
        guard let item = item(id) else { return }
        act({ try $0.setAmount(item, amount) }, message: { _ in nil })
    }

    func setKind(_ id: UUID, _ kind: String?) {
        guard let item = item(id) else { return }
        act({ try $0.setKind(item, kind) }, message: { _ in nil })
    }

    func remove(_ line: ProductLine) {
        guard let item = item(line.id) else { return }
        edited = nil
        act({ try $0.remove(item) }, message: { _ in String(localized: "courses.taken \(line.name)") })
    }

    /// Touching a product: its quantity while preparing, the basket in the shop.
    func touch(_ line: ProductLine) {
        if case .trip = page {
            guard let item = item(line.id) else { return }
            if !line.isChecked { flights.fly([(line.drawing, line.id)], to: .basket) }
            act({ try $0.toggle(item) }, message: { _ in nil })
        } else {
            edited = edited == line.id ? nil : line.id
        }
    }

    // MARK: Dishes and lists

    func toggle(_ card: ReadyCard) {
        guard let list = list(card.id) else { return }
        if card.isIn {
            act({ try $0.pull(list) }, message: { _ in String(localized: "courses.taken \(card.name)") })
        } else {
            act({ try $0.put(list) }, message: { _ in String(localized: "courses.put \(card.name) \(card.neededCount)") })
        }
    }

    func setServings(_ card: ReadyCard, _ servings: Int) {
        edit(card.id) { $0.servings = servings }
    }

    func edit(_ id: UUID, _ change: (ReadyList) -> Void) {
        guard let list = list(id) else { return }
        act({ try $0.edit(list, change) }, message: { _ in nil })
    }

    func editLine(_ line: UUID, of id: UUID, _ change: (inout ReadyLine) -> Void) {
        edit(id) { list in
            var lines = list.lines
            if let index = lines.firstIndex(where: { $0.id == line }) { change(&lines[index]) }
            list.lines = lines
        }
    }

    /// The amount typed is for the present portions; the list keeps it for its own number of portions.
    private static func base(_ amount: ShoppingAmount, of list: ReadyList) -> ShoppingAmount {
        ShoppingAmount(amount.value * Double(max(list.baseServings, 1)) / Double(max(list.servings, 1)), amount.unit)
    }

    func setLineAmount(_ line: UUID, of card: ReadyCard, _ amount: ShoppingAmount) {
        edit(card.id) { list in
            var lines = list.lines
            guard let index = lines.firstIndex(where: { $0.id == line }) else { return }
            lines[index].amount = Self.base(amount, of: list)
            list.lines = lines
        }
    }

    func addLine(_ text: String, to card: ReadyCard) {
        guard let phrase = ProductReader.read(text) else { return }
        edit(card.id) { list in
            let usual = phrase.amount ?? ProductCatalog.usualAmount(of: phrase.name)
            list.lines.append(ReadyLine(name: phrase.name, amount: Self.base(usual, of: list), kind: phrase.kind))
        }
    }

    func create(_ name: String, isDish: Bool, lines: [ReadyLine] = []) -> UUID? {
        act({ try $0.createList(name: name, isDish: isDish, lines: lines).id }, message: { _ in nil })
    }

    func create(_ recipe: ReadRecipe) -> UUID? {
        act({ store in
            let list = try store.createList(name: recipe.name, isDish: true, lines: recipe.lines)
            try store.edit(list) {
                $0.baseServings = recipe.servings
                $0.servings = recipe.servings
                $0.minutes = recipe.minutes
                $0.steps = recipe.steps
            }
            return list.id
        }, message: { _ in nil })
    }

    /// "Garder ma course actuelle" as a list of one's own.
    func createFromPrepared() -> UUID? {
        act({ store in
            let lines = try store.linesOfPreparedList()
            return try store.createList(name: L10n.string("courses.myList"), isDish: false, lines: lines).id
        }, message: { _ in nil })
    }

    func delete(_ card: ReadyCard) {
        guard let list = list(card.id) else { return }
        act({ try $0.deleteList(list) }, message: { _ in String(localized: "undo.deleted \(card.name)") })
    }

    // MARK: Days and trips

    func goBack() {
        page = .prepare
        isMoving = false
        openedPast = nil
        edited = nil
    }

    func showPast() {
        let wasPast = page == .past
        goBack()
        if !wasPast { page = .past }
    }

    func open(_ trip: UUID, moving: Bool = false) {
        goBack()
        page = .trip(trip)
        isMoving = moving
    }

    func touch(_ date: Date) {
        let today = calendar.startOfDay(for: Date())
        if isMoving, let trip = openTrip, date >= today { return move(trip, to: date) }
        if date < today {
            guard let trip = pastTrip(on: date) else { return }
            let wasOpen = page == .past && openedPast == trip.id
            goBack()
            if !wasOpen {
                page = .past
                openedPast = trip.id
            }
            return
        }
        let (wasPreparing, current) = (page == .prepare, openTrip?.id)
        let wasSelected = isSelected(date)
        goBack()
        if let trip = plannedTrip(on: date), prepared.isEmpty {
            if current != trip.id { page = .trip(trip.id) }
            return
        }
        day = wasPreparing && wasSelected ? nil : date
    }

    private func move(_ trip: TripCard, to date: Date) {
        isMoving = false
        guard let real = realTrip(trip.id), trip.day != date else { return }
        let kept = act({ try $0.move(real, to: date, title: L10n.string("courses.task")).id }, message: { _ in
            String(localized: "undo.moved \(Self.dayInSentence(date))")
        })
        if let kept { page = .trip(kept) }
    }

    func validate() {
        guard !prepared.isEmpty else { return }
        let target = day
        let joins = target.flatMap { plannedTrip(on: $0) } != nil
        if let target { flights.fly(prepared.prefix(10).map { ($0.drawing, $0.id) }, to: .day(target)) }
        edited = nil
        act({ try $0.validate(on: target, title: L10n.string("courses.task")) }, message: { _ in
            guard let target else { return L10n.string("courses.keptNoDay") }
            let name = Self.dayInSentence(target)
            return joins ? String(localized: "courses.joined \(name)") : String(localized: "courses.planned \(name)")
        })
        day = (try? store.suggestedDay()) ?? nil
    }

    func copy(_ trip: TripCard) {
        guard let real = realTrip(trip.id) else { return }
        act({ try $0.copy(real) }, message: { count in String(localized: "courses.copied \(count)") })
        goBack()
    }

    func delete(_ trip: TripCard) {
        guard let real = realTrip(trip.id) else { return }
        act({ try $0.delete(real) }, message: { _ in L10n.string("courses.deleted") })
    }

    func empty() { act({ try $0.empty(nil) }, message: { _ in L10n.string("courses.emptied") }) }

    func finish(_ trip: TripCard) {
        guard let real = realTrip(trip.id) else { return }
        act({ try $0.finish(real) }, message: { left in
            left == 0 ? L10n.string("courses.finished") : String(localized: "courses.finishedLeft \(left)")
        })
        goBack()
    }
}
