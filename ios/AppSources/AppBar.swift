import SwiftUI
import ProfileCore

/// The three places of the app.
enum AppTab: Hashable { case lists, assistant, day }

/// The bar at the foot of the screen: three drawings, no word, the spirit in the middle.
/// While a task is carried, the bar becomes the place where it can be thrown away.
/// Every drawing keeps its name for VoiceOver and for the large content viewer.
struct AppBar: View {
    @Binding var selection: AppTab
    /// Nil when the assistant is not available: the bar then has two drawings.
    let assistantName: String?
    let look: SpiritLook
    let agenda: AgendaModel
    /// A long press on the spirit: the assistant opens listening.
    let onTalk: () -> Void

    var body: some View {
        ZStack {
            if agenda.carried != nil { bin } else { places }
        }
        .frame(height: 58)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            (selection == .day && agenda.mode == .day ? DSColor.dayPaper : DSColor.background)
                .overlay(alignment: .top) { Rectangle().fill(DSColor.separator).frame(height: DSMetrics.hairline) }
                .ignoresSafeArea(edges: .bottom)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global).insetBy(dx: 0, dy: -20) } action: { agenda.map.bin = $0 }
        .animation(DSMotion.calm, value: agenda.carried == nil)
        // Drawings do not need to grow without end: the names are read in the large content viewer.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Only a red bin, that fills and grows when the task is over it. The whole bar takes the task.
    private var bin: some View {
        let isAimed = agenda.carried?.target == .bin
        return Image(systemName: isAimed ? "trash.fill" : "trash")
            .font(.system(.title, weight: .medium))
            .foregroundStyle(DSColor.bin)
            .scaleEffect(isAimed ? 1.35 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(DSMotion.calm, value: isAimed)
            .accessibilityLabel(Text("drawing.bin"))
    }

    private var places: some View {
        HStack(spacing: 0) {
            item(.lists, label: Text("tab.lists")) { Drawing("list", .line, size: 20) }
            if let assistantName {
                item(.assistant, label: Text("assistant.open \(assistantName)")) {
                    SpiritMark(look: look, isAlive: true, completedAt: selection == .day ? agenda.completedAt : nil)
                        .frame(width: 44, height: 44)
                }
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                    selection = .assistant
                    onTalk()
                })
                .accessibilityAction(named: Text("voice.talk \(assistantName)")) {
                    selection = .assistant
                    onTalk()
                }
            }
            item(.day, label: Text("tab.day")) { DayMark(size: 20) }
        }
        .padding(.horizontal, DSSpace.s)
    }

    private func item(_ tab: AppTab, label: Text, @ViewBuilder drawing: () -> some View) -> some View {
        let isSelected = selection == tab
        return Button { selection = tab } label: {
            drawing()
                .foregroundStyle(DSColor.textPrimary)
                .opacity(isSelected ? 1 : tab == .assistant ? 0.8 : 0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { label }
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

/// A page of calendar with the number of the day.
struct DayMark: View {
    let size: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let side = size * scale
        RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
            .strokeBorder(lineWidth: side * 0.078)
            .overlay {
                Text(verbatim: Date().formatted(.dateTime.day()))
                    .font(.system(size: side * 0.5, weight: .semibold).monospacedDigit())
            }
            .frame(width: side, height: side)
    }
}
