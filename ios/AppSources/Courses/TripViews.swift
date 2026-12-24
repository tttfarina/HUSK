import SwiftUI

/// In the shop: the products to tick, and those already in the basket.
struct TripContent: View {
    let model: CoursesModel
    let trip: TripCard
    @SwiftUI.AppStorage("courses.basketIsOpen") private var showsBasket = false

    var body: some View {
        let left = trip.products.filter { !$0.isChecked }
        let basket = trip.products.filter(\.isChecked)
        if showsBasket, !basket.isEmpty {
            Text("courses.basket").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary).padding(.top, DSSpace.m)
            ForEach(basket) { line in ProductLines(model: model, lines: [line], ticks: true) }
        }
        if left.isEmpty {
            Text(basket.isEmpty ? "courses.noProduct" : "courses.allTaken")
                .font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary).frame(minHeight: 60)
        }
        ProductLines(model: model, lines: left, ticks: true)
    }
}

/// In the header while shopping: how many products are in the basket. Touching it shows them.
struct BasketButton: View {
    let model: CoursesModel
    @SwiftUI.AppStorage("courses.basketIsOpen") private var showsBasket = false

    var body: some View {
        let count = model.openTrip?.products.filter(\.isChecked).count ?? 0
        Button { withAnimation(DSMotion.settle) { showsBasket.toggle() } } label: {
            HStack(spacing: 5) {
                Drawing("bag", size: 25)
                if count > 0 { Text(verbatim: "\(count)").font(DSFont.subheadline.monospacedDigit()) }
            }
            .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).middle } action: { model.flights.goals[.basket] = $0 }
        .accessibilityLabel(Text("courses.basket"))
        .accessibilityValue(Text(verbatim: "\(count)"))
    }
}

struct TripMenu: View {
    let model: CoursesModel
    let trip: TripCard

    var body: some View {
        Button("courses.changeDay", systemImage: "calendar") { model.open(trip.id, moving: true) }
        Button("courses.duplicate", systemImage: "doc.on.doc") { model.copy(trip) }
        Button("courses.deleteTrip", systemImage: "trash", role: .destructive) { model.delete(trip) }
    }
}

/// What the "more" menu offers on the shopping sheet.
struct CoursesMenu: View {
    let model: CoursesModel

    var body: some View {
        switch model.page {
        case .prepare:
            if !model.prepared.isEmpty { Button("courses.empty", systemImage: "trash") { model.empty() } }
            Button("courses.seePast", systemImage: "clock") { model.showPast() }
        case .trip: if let trip = model.openTrip { TripMenu(model: model, trip: trip) }
        case .past: Button("courses.prepare", systemImage: "plus") { model.goBack() }
        }
    }
}

/// Under the list being prepared: the trips that already have a day.
struct PlannedTrips: View {
    let model: CoursesModel

    var body: some View {
        if !model.planned.isEmpty {
            Text("courses.planned").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                .padding(.top, DSSpace.xl)
                .accessibilityAddTraits(.isHeader)
            ForEach(model.planned) { trip in
                Button { model.open(trip.id) } label: { TripRow(trip: trip) }
                    .buttonStyle(.plain)
                    .contextMenu { TripMenu(model: model, trip: trip) }
            }
        }
    }
}

struct TripRow: View {
    let trip: TripCard

    var body: some View {
        HStack(spacing: DSSpace.s) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: CoursesModel.dayName(trip.day)).font(DSFont.callout.weight(.medium))
                Text("courses.count \(trip.products.count)").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
            }
            Spacer(minLength: 0)
            if trip.dishes.isEmpty { Drawing("bag", size: 26) }
            ForEach(trip.dishes.prefix(3)) { card in ReadyPicture(card: card, size: 44) }
        }
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }
}

struct PastTrips: View {
    let model: CoursesModel

    var body: some View {
        if model.past.isEmpty {
            Text("courses.noPast").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary).frame(minHeight: 60)
        }
        ForEach(model.past) { trip in
            let isOpen = model.openedPast == trip.id
            Button { withAnimation(DSMotion.settle) { model.openedPast = isOpen ? nil : trip.id } } label: {
                TripRow(trip: trip)
            }
                .buttonStyle(.plain)
                .accessibilityValue(Text(isOpen ? "cal.unfolded" : "cal.folded"))
                .contextMenu {
                    Button("courses.again", systemImage: "arrow.counterclockwise") { model.copy(trip) }
                    Button("cal.delete", systemImage: "trash", role: .destructive) { model.delete(trip) }
                }
            if isOpen { detail(trip) }
        }
    }

    private func detail(_ trip: TripCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BigButton(title: Text("courses.again")) { model.copy(trip) }
            ForEach(trip.products.filter(\.isChecked)) { line in
                HStack(spacing: DSSpace.m) {
                    Drawing(line.drawing, size: 18)
                    Text(verbatim: line.name)
                        + Text(verbatim: line.kind.map { " " + $0 } ?? "").foregroundColor(DSColor.textSecondary)
                    Spacer(minLength: 0)
                    Text(verbatim: line.quantity).foregroundStyle(DSColor.textSecondary)
                }
                .font(DSFont.subheadline)
                .frame(minHeight: 32)
            }
        }
        .padding(.bottom, DSSpace.m)
    }
}
