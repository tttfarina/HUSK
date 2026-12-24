import SwiftUI
import TaskCore
import PlannerCore
import IntentCore

/// A thing named in the sentence of the assistant, with its small drawing.
struct StoryItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let drawing: String
    /// Added or changed by the last request.
    var isMarked = false
    /// Left out of the proposal.
    var isOut = false
}

/// The sentence is made of words and of things that can be touched.
enum StoryPiece: Equatable {
    case text(String)
    case item(StoryItem)
}

/// Turns a day, or a proposal, into one sentence.
@MainActor
enum DayStory {
    /// "En ce moment, ... Ensuite, ... Ce soir, ..."
    static func pieces(tasks: [AgendaTask], now: Int, marked: Set<UUID> = []) -> [StoryPiece] {
        let waiting = tasks.filter { !$0.isDone }
        func items(_ list: [AgendaTask]) -> [StoryItem] {
            list.map { StoryItem(id: $0.id, title: $0.title, drawing: $0.drawing, isMarked: marked.contains($0.id)) }
        }
        let timed = waiting.filter { $0.start != nil }
        let current = timed.filter { ($0.start ?? 0) <= now && now < ($0.start ?? 0) + $0.minutes }
        let morning = timed.filter { ($0.start ?? 0) > now && $0.period == .morning }
        let afternoon = timed.filter { ($0.start ?? 0) > now && $0.period == .afternoon }
        let evening = timed.filter { ($0.start ?? 0) > now && $0.period == .evening }
        // Planned earlier today and not done: said without a word about being late.
        let earlier = timed.filter { ($0.start ?? 0) + $0.minutes <= now }
        var parts: [(String, [StoryItem])] = []
        if !current.isEmpty { parts.append((L10n.string("story.now"), items(current))) }
        if !morning.isEmpty { parts.append((L10n.string(current.isEmpty ? "story.morning" : "story.then"), items(morning))) }
        if !afternoon.isEmpty {
            let follows = !current.isEmpty && morning.isEmpty
            parts.append((L10n.string(follows ? "story.then" : "story.afternoon"), items(afternoon)))
        }
        if !evening.isEmpty { parts.append((L10n.string("story.evening"), items(evening))) }
        let free = waiting.filter { $0.start == nil } + earlier
        if !free.isEmpty { parts.append((L10n.string("story.anytime"), items(free))) }
        if parts.isEmpty {
            return [.text(L10n.string(tasks.isEmpty ? "story.empty" : "story.over"))]
        }
        return sentence(parts)
    }

    /// The proposal as a sentence: "Demain, ... Dans tes courses, ..."
    static func pieces(proposal: Proposal) -> [StoryPiece] {
        var groups: [(String, [StoryItem])] = []
        for card in proposal.cards {
            let title: String
            switch card.kind {
            case .addShoppingItem: title = L10n.string("story.shopping")
            case .createNote: title = L10n.string("story.note")
            case .addSteps: title = String(localized: "story.steps \(card.title)")
            case .createTask, .planTask:
                let moment = when(card)
                if card.kind == .planTask, let moment {
                    title = String(localized: "story.move \(moment)")
                } else {
                    title = moment.map { $0.withCapital + "," } ?? L10n.string("story.list")
                }
            }
            let text = card.kind == .addSteps
                ? card.steps.joined(separator: ", ")
                : [card.quantity, card.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            let drawing = card.kind == .createNote ? "note" : TaskDrawing.guess(card.title)
            let item = StoryItem(
                id: card.id, title: text, drawing: drawing, isMarked: proposal.isIncluded(card.id),
                isOut: !proposal.isIncluded(card.id))
            if groups.last?.0 == title { groups[groups.count - 1].1.append(item) } else { groups.append((title, [item])) }
        }
        return sentence(groups)
    }

    /// What the sentence leaves out and the person approves all the same: the duration, the steps, the reason.
    static func details(of proposal: Proposal) -> [String] {
        proposal.cards.compactMap { card in
            guard proposal.isIncluded(card.id), card.kind == .createTask || card.kind == .planTask else { return nil }
            var parts: [String] = []
            if let minutes = card.minutes { parts.append(PlannerFormat.minutes(minutes)) }
            if !card.steps.isEmpty { parts.append(card.steps.joined(separator: ", ")) }
            if let note = card.note, !note.isEmpty { parts.append(note) }
            guard !parts.isEmpty else { return nil }
            return String(localized: "story.detail \(card.title) \(parts.joined(separator: " · "))")
        }
    }

    /// The day with its month (and its year when it is another one), and the exact time when there is one.
    private static func when(_ card: ActionCard) -> String? {
        guard let exact = card.exactDay else { return card.dayKey.map { L10n.string($0) + moment(card) } }
        let calendar = Calendar.current
        let sameYear = calendar.component(.year, from: exact) == calendar.component(.year, from: Date())
        let style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        let day = exact.formatted(sameYear ? style : style.year())
        guard let start = card.startMinute else { return day }
        return String(localized: "story.day.at \(day) \(PlanFormat.time(start))")
    }

    private static func moment(_ card: ActionCard) -> String {
        guard let start = card.startMinute else { return "" }
        return " " + L10n.string("story.at.\(DayPeriod(startMinute: start).rawValue)")
    }

    private static func sentence(_ parts: [(String, [StoryItem])]) -> [StoryPiece] {
        var pieces: [StoryPiece] = []
        for (lead, items) in parts {
            pieces.append(.text(lead))
            for (index, item) in items.enumerated() {
                if index > 0 { pieces.append(.text(index == items.count - 1 ? L10n.string("story.and") : ",")) }
                pieces.append(.item(item))
            }
            pieces.append(.text("."))
        }
        return pieces
    }
}

/// The sentence on the screen: thin, large, the things in ink on softer words. Words flow like a text.
struct StoryView: View {
    let pieces: [StoryPiece]
    var isCompact = false
    var onTouch: ((UUID) -> Void)?
    var onHold: ((UUID) -> Void)?

    private struct Word: Identifiable {
        let id: Int
        var text: String
        var tail = ""
        var drawing: String?
        var item: StoryItem?
    }

    private var words: [Word] {
        var words: [Word] = []
        for piece in pieces {
            switch piece {
            case .text(let text):
                for (index, part) in text.split(separator: " ").enumerated() {
                    let part = String(part)
                    if index == 0, let mark = part.first, ",.".contains(mark), !words.isEmpty {
                        words[words.count - 1].tail += part
                    } else {
                        words.append(Word(id: words.count, text: part))
                    }
                }
            case .item(let item):
                let shown = Self.inSentence(item.title).split(separator: " ")
                for (index, part) in shown.enumerated() {
                    words.append(Word(
                        id: words.count, text: String(part), drawing: index == 0 ? item.drawing : nil, item: item))
                }
            }
        }
        return words
    }

    /// Inside a sentence the first letter is small, unless the word is an acronym or a name written in capitals.
    static func inSentence(_ title: String) -> String {
        let second = title.dropFirst().first
        guard second?.isLowercase == true || second == " " || second == "’" || second == "'" else { return title }
        return title.prefix(1).localizedLowercase + title.dropFirst()
    }

    private var font: Font { isCompact ? .system(.title3, weight: .light) : DSFont.voice }

    var body: some View {
        FlowLayout(spacing: 7) {
            ForEach(words) { word in view(word) }
        }
        .font(font)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityActions {
            if let onTouch {
                ForEach(items) { item in
                    Button { onTouch(item.id) } label: { Text(verbatim: item.title) }
                }
            }
        }
    }

    @ViewBuilder
    private func view(_ word: Word) -> some View {
        if let item = word.item {
            HStack(spacing: 6) {
                if let drawing = word.drawing { Drawing(drawing, size: isCompact ? 18 : 22) }
                (Text(verbatim: word.text)
                    .fontWeight(.regular)
                    .foregroundColor(DSColor.textPrimary)
                    .strikethrough(item.isOut)
                    + Text(verbatim: word.tail).foregroundColor(DSColor.textSecondary))
                    .background(alignment: .bottom) {
                        if item.isMarked { DSColor.flame.opacity(0.32).frame(height: 9).padding(.bottom, 3) }
                    }
            }
            .opacity(item.isOut ? 0.45 : 1)
            .contentShape(Rectangle())
            .onTapGesture { onTouch?(item.id) }
            .onLongPressGesture { onHold?(item.id) }
        } else {
            Text(verbatim: word.text + word.tail).foregroundStyle(DSColor.textSecondary)
        }
    }

    private var items: [StoryItem] {
        pieces.compactMap { if case .item(let item) = $0 { return item } else { return nil } }
    }

    private var spoken: String { words.map { $0.text + $0.tail }.joined(separator: " ") }
}
