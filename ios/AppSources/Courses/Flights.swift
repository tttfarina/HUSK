import SwiftUI

/// Small drawings that fly from their line to the day, or to the basket.
@Observable
@MainActor
final class Flights {
    enum Goal: Hashable { case day(Date), basket }
    struct Flight: Identifiable {
        let id = UUID()
        let drawing: String
        let from: CGPoint
        let to: CGPoint
        let delay: Double
    }

    /// Where things are on the screen. Written by the views, never observed.
    @ObservationIgnored var lines: [UUID: CGPoint] = [:]
    @ObservationIgnored var goals: [Goal: CGPoint] = [:]
    private(set) var current: [Flight] = []

    func fly(_ drawings: [(String, UUID)], to goal: Goal) {
        guard !UIAccessibility.isReduceMotionEnabled, let end = goals[goal] else { return }
        for (index, entry) in drawings.enumerated() {
            guard let start = lines[entry.1] else { continue }
            current.append(Flight(drawing: entry.0, from: start, to: end, delay: Double(index) * 0.035))
        }
    }

    func land(_ id: UUID) { current.removeAll { $0.id == id } }
}

extension CGRect {
    var middle: CGPoint { CGPoint(x: midX, y: midY) }
}

struct FlightLayer: View {
    let flights: Flights
    @State private var origin = CGPoint.zero

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(flights.current) { flight in
                FlyingDrawing(flight: flight, origin: origin) { flights.land(flight.id) }
            }
        }
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingDrawing: View {
    let flight: Flights.Flight
    let origin: CGPoint
    let onLanded: () -> Void
    @State private var hasLeft = false

    var body: some View {
        let place = hasLeft ? flight.to : flight.from
        Drawing(flight.drawing, size: 21)
            .scaleEffect(hasLeft ? 0.45 : 1)
            .opacity(hasLeft ? 0.5 : 1)
            .position(x: place.x - origin.x, y: place.y - origin.y)
            .task {
                withAnimation(.timingCurve(0.5, 0, 0.3, 1, duration: 0.46).delay(flight.delay)) { hasLeft = true }
                try? await Task.sleep(for: .seconds(0.48 + flight.delay))
                onLanded()
            }
    }
}
