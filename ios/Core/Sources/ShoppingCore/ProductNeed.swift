import Foundation

/// How much of a product is needed, and for what: what the person asked for, plus what each dish or ready-made
/// list asked for. Quantities add up, and a dish can be taken back without losing the rest.
public struct ProductNeed: Codable, Equatable, Sendable {
    public struct Source: Codable, Equatable, Sendable {
        public var listID: UUID
        public var amount: ShoppingAmount

        public init(listID: UUID, amount: ShoppingAmount) {
            self.listID = listID
            self.amount = amount
        }
    }

    /// Written by the person. Nil when the product is only there for a dish.
    public var own: ShoppingAmount?
    /// Set by hand with the stepper: it wins over the sum.
    public var fixed: ShoppingAmount?
    public var sources: [Source]

    public init(own: ShoppingAmount? = nil, fixed: ShoppingAmount? = nil, sources: [Source] = []) {
        self.own = own
        self.fixed = fixed
        self.sources = sources
    }

    /// The total, one amount per unit. Pieces are turned into weight when the weight of one piece is known.
    public func totals(for name: String) -> [ShoppingAmount] {
        if let fixed { return [fixed] }
        var sums: [ShoppingAmount] = []
        for amount in [own].compactMap({ $0 }) + sources.map(\.amount) {
            if let index = sums.firstIndex(where: { $0.unit == amount.unit }) {
                sums[index].value += amount.value
            } else {
                sums.append(amount)
            }
        }
        if let weight = ProductCatalog.pieceWeight(of: name),
           let grams = sums.firstIndex(where: { $0.unit == .gram }),
           let pieces = sums.firstIndex(where: { $0.unit == .piece }) {
            sums[grams].value = ((sums[grams].value + sums[pieces].value * weight) / 50).rounded() * 50
            sums.remove(at: pieces)
        }
        return sums.isEmpty ? [ShoppingAmount(1)] : sums
    }
}

extension ShoppingItem {
    /// Older products only have a free text: it is read when possible.
    public var need: ProductNeed {
        get {
            if let needData, let decoded = try? JSONDecoder().decode(ProductNeed.self, from: needData) { return decoded }
            return ProductNeed(own: quantity.flatMap(ProductReader.amount(of:)) ?? ProductCatalog.usualAmount(of: name))
        }
        set {
            needData = try? JSONEncoder().encode(newValue)
            let text = newValue.totals(for: name).map { $0.text() }.joined(separator: " + ")
            quantity = text.count <= ShoppingLimits.quantityMaxLength ? text : nil
        }
    }

    public var totals: [ShoppingAmount] { need.totals(for: name) }

    public func quantityText(french: Bool) -> String {
        // A free text that is not a quantity ("un peu") is kept as it was written.
        if needData == nil, let quantity, ProductReader.amount(of: quantity) == nil { return quantity }
        return totals.map { $0.text(french: french) }.joined(separator: " + ")
    }

    /// Same product: same name (accents, case and plural aside) and compatible type.
    func isSame(name other: String, kind otherKind: String?) -> Bool {
        guard ProductCatalog.key(name) == ProductCatalog.key(other) else { return false }
        guard let kind, let otherKind else { return true }
        return ProductCatalog.key(kind) == ProductCatalog.key(otherKind)
    }
}
