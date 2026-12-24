import SwiftUI
import ConversationCore
import IntentCore
import TaskCore

/// "Tes demandes": what was asked, and what came of it. Opens from the left edge.
struct RequestDrawer: View {
    let assistant: AssistantSession
    let onAgain: (String) -> Void
    let onCapabilities: () -> Void
    let onClose: () -> Void

    @State private var opened: UUID?

    private struct Request: Identifiable {
        let id: UUID
        let date: Date
        let text: String
        var answers: [String] = []
        var proposals: [Proposal] = []
    }

    private var requests: [Request] {
        var list: [Request] = []
        for message in assistant.thread.messages {
            switch message.content {
            case .user(let text): list.append(Request(id: message.id, date: message.date, text: text))
            case .assistantText(let text):
                if !list.isEmpty { list[list.count - 1].answers.append(text) }
            case .proposal(let proposal):
                if !list.isEmpty { list[list.count - 1].proposals.append(proposal) }
            default: break
            }
        }
        return list.reversed()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("requests.title").font(DSFont.title2).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Drawing("x", .line, size: 20)
                        .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("cal.close"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if requests.isEmpty {
                        Text("requests.empty").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
                            .padding(.vertical, DSSpace.l)
                    }
                    ForEach(requests) { request in
                        row(request)
                        Rectangle().fill(DSColor.separator).frame(height: 1)
                    }
                }
            }
            action("assistant.capabilities", onCapabilities)
            if !requests.isEmpty { action("requests.clear") { assistant.clearHistory() } }
        }
        .foregroundStyle(DSColor.textPrimary)
        .padding(.horizontal, 20)
        .padding(.vertical, DSSpace.l)
        .frame(maxWidth: 420, maxHeight: .infinity, alignment: .topLeading)
        .background(
            UnevenRoundedRectangle(bottomTrailingRadius: 26, topTrailingRadius: 26, style: .continuous)
                .fill(DSColor.background)
                .ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    private func action(_ title: LocalizedStringKey, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(_ request: Request) -> some View {
        let isOpen = opened == request.id
        return VStack(alignment: .leading, spacing: DSSpace.s) {
            Button { withAnimation(DSMotion.settle) { opened = isOpen ? nil : request.id } } label: {
                HStack(spacing: DSSpace.s) {
                    VStack(alignment: .leading, spacing: DSSpace.xs) {
                        Text(verbatim: request.text).font(DSFont.callout).lineLimit(isOpen ? nil : 2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: DSSpace.xs) {
                            Text(verbatim: day(request.date)).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                            ForEach(request.proposals.flatMap(\.cards).prefix(5)) { card in
                                Drawing(TaskDrawing.guess(card.title), size: 15)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    Drawing("cv", .line, size: 15).rotationEffect(.degrees(isOpen ? 0 : -90))
                        .foregroundStyle(DSColor.textSecondary)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen { detail(request) }
        }
        .padding(.vertical, DSSpace.xs)
    }

    @ViewBuilder
    private func detail(_ request: Request) -> some View {
        ForEach(Array(request.answers.enumerated()), id: \.offset) { _, answer in
            Text(verbatim: answer).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
        }
        ForEach(request.proposals) { proposal in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(proposal.cards) { card in
                    HStack(spacing: DSSpace.s) {
                        Drawing(TaskDrawing.guess(card.title), size: 17)
                        Text(verbatim: card.title).font(DSFont.subheadline)
                            .strikethrough(proposal.state == .undone || proposal.state == .cancelled)
                    }
                    .frame(minHeight: 32)
                }
                HStack(spacing: DSSpace.l) {
                    switch proposal.state {
                    case .pending:
                        word("assistant.page.yes") { assistant.approve(proposal) }
                        word("assistant.page.no") { assistant.cancel(proposal) }
                    case .approved:
                        if assistant.canUndo(proposal) { word("requests.undo") { assistant.undoLast() } }
                    case .cancelled: note("assistant.state.cancelled")
                    case .undone: note("assistant.state.undone")
                    }
                }
            }
        }
        word("requests.again") { onAgain(request.text) }
    }

    private func note(_ key: LocalizedStringKey) -> some View {
        Text(key).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
    }

    private func word(_ title: LocalizedStringKey, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(DSFont.footnote.weight(.semibold)).frame(minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return L10n.string("day.today") }
        if Calendar.current.isDateInYesterday(date) { return L10n.string("day.yesterday") }
        return date.formatted(.dateTime.weekday(.wide).day()).withCapital
    }
}
