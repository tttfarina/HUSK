import SwiftUI

/// The days, always in sight: a basket on the planned ones, a check on the past ones.
struct CourseStrip: View {
    let model: CoursesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: Date().formatted(.dateTime.month(.wide)).withCapital)
                Spacer()
                Button { model.showPast() } label: {
                    Text("courses.past").fontWeight(model.page == .past ? .semibold : .regular)
                        .foregroundStyle(model.page == .past ? DSColor.textPrimary : DSColor.textSecondary)
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.page == .past ? .isSelected : [])
            }
            .font(DSFont.subheadline)
            .foregroundStyle(DSColor.textSecondary)
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(model.strip, id: \.self) { day in cell(day).id(day) }
                    }
                }
                .onAppear { reader.scrollTo(Calendar.current.startOfDay(for: Date()), anchor: .leading) }
            }
            .padding(.horizontal, -DSSpace.s)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func cell(_ day: Date) -> some View {
        let today = Calendar.current.startOfDay(for: Date())
        let isPast = day < today
        let planned = model.plannedTrip(on: day)
        let hasPast = model.pastTrip(on: day) != nil
        let isSelected = model.isSelected(day)
        return Button { model.touch(day) } label: {
            VStack(spacing: 1) {
                Group {
                    if day == today { Text("courses.today") } else {
                        Text(
                            verbatim: day.formatted(.dateTime.weekday(.abbreviated)).replacingOccurrences(of: ".", with: ""))
                    }
                }
                .font(.caption)
                .foregroundStyle(DSColor.textSecondary)
                Text(verbatim: day.formatted(.dateTime.day())).font(DSFont.body.weight(.medium).monospacedDigit())
                Group {
                    if planned != nil { Drawing("bag", size: 16) }
                    else if hasPast { Drawing("ok", .line, size: 12).foregroundStyle(DSColor.textSecondary) }
                    else { Color.clear }
                }
                .frame(width: 16, height: 17)
                .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).middle } action: {
                    model.flights.goals[.day(day)] = $0
                }
            }
            .frame(width: 48, height: 68)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? DSColor.flame.opacity(0.24) : .clear))
            .opacity(isPast && !hasPast ? 0.28 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isPast && !hasPast)
        .accessibilityLabel(Text(verbatim: day.formatted(.dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(
            planned != nil ? Text("courses.hasTrip") : hasPast ? Text("courses.hasPast") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu { if let planned { TripMenu(model: model, trip: planned) } }
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}
