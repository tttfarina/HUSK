import Foundation

/// Reads a day said in free words: "samedi", "le 15 janvier", "15/01", "dans 3 semaines", "next weekend".
/// Deterministic: the clock and the calendar are given. Never a day in the past.
enum GuidedDate {
    private static let months: [String: Int] = [
        "janvier": 1, "january": 1, "jan": 1, "fevrier": 2, "february": 2, "feb": 2, "mars": 3, "march": 3,
        "avril": 4, "april": 4, "mai": 5, "may": 5, "juin": 6, "june": 6, "juillet": 7, "july": 7, "aout": 8,
        "august": 8, "septembre": 9, "september": 9, "octobre": 10, "october": 10, "novembre": 11, "november": 11,
        "decembre": 12, "december": 12, "dec": 12
    ]
    private static let weekdays: [String: Int] = [
        "dimanche": 1, "sunday": 1, "lundi": 2, "monday": 2, "mardi": 3, "tuesday": 3, "mercredi": 4,
        "wednesday": 4, "jeudi": 5, "thursday": 5, "vendredi": 6, "friday": 6, "samedi": 7, "saturday": 7
    ]

    /// `isAnswer`: the text answers "when?", so a month alone ("in March") is enough. In a first sentence it is not.
    static func parse(_ text: String, now: Date, calendar: Calendar, isAnswer: Bool) -> Date? {
        let today = calendar.startOfDay(for: now)
        func adding(_ component: Calendar.Component, _ value: Int) -> Date? {
            calendar.date(byAdding: component, value: value, to: today)
        }
        if let date = numericDate(in: text, today: today, calendar: calendar) { return date }

        let words = GuidedWords(text)
        let list = words.words

        // "dans 3 semaines", "in two weeks".
        for index in list.indices where list[index] == "dans" || list[index] == "in" {
            let isArticle = index + 1 < list.count && (list[index + 1] == "a" || list[index + 1] == "an")
            guard let count = isArticle ? 1 : words.number(at: index + 1), count <= 366, index + 2 < list.count else {
                continue
            }
            switch list[index + 2] {
            case "jour", "jours", "day", "days": return adding(.day, count)
            case "semaine", "semaines", "week", "weeks": return adding(.day, count * 7)
            case "mois", "month", "months": return adding(.month, count)
            default: break
            }
        }

        // "15 janvier", "1er mars", "January 15th", with the year if it is said.
        for index in list.indices {
            guard let month = months[list[index]] else { continue }
            let before = index > 0 ? dayNumber(list[index - 1]) : nil
            let after = index + 1 < list.count ? dayNumber(list[index + 1]) : nil
            guard let day = before ?? after else { continue }
            let year = [index + 1, index + 2].compactMap { words.number(at: $0) }.first { (2_000...2_200).contains($0) }
            return next(day: day, month: month, year: year, today: today, calendar: calendar)
        }

        if words.containsAny(["apres demain", "day after tomorrow"]) { return adding(.day, 2) }
        if words.containsAny(["demain", "tomorrow"]) { return adding(.day, 1) }
        if words.containsAny(["aujourd hui", "ce soir", "today", "tonight"]) { return today }

        let weekday = calendar.component(.weekday, from: today)
        if words.containsAny(["week end", "weekend"]) {
            let toSaturday = (7 - weekday + 7) % 7
            let isNext = words.containsAny(["week end prochain", "weekend prochain", "next weekend", "next week end"])
            // On a Sunday, "this weekend" is today.
            if weekday == 1, !isNext { return today }
            return adding(.day, toSaturday + (isNext && weekday != 1 ? 7 : 0))
        }
        for word in list {
            guard let target = weekdays[word] else { continue }
            let delta = (target - weekday + 7) % 7
            return adding(.day, delta == 0 ? 7 : delta)
        }
        if words.containsAny(["semaine prochaine", "next week"]) { return adding(.day, 7) }
        if words.containsAny(["mois prochain", "next month"]) { return adding(.month, 1) }
        if words.containsAny(["noel", "christmas"]) {
            return next(day: 25, month: 12, year: nil, today: today, calendar: calendar)
        }
        if words.containsAny(["nouvel an", "reveillon", "saint sylvestre", "new year"]) {
            return next(day: 31, month: 12, year: nil, today: today, calendar: calendar)
        }

        // "le 15", "the 15th": the next 15th.
        for index in list.indices.dropLast() where list[index] == "le" || list[index] == "the" {
            if let day = dayNumber(list[index + 1]) {
                return next(dayOfMonth: day, today: today, calendar: calendar)
            }
        }
        // "En mars": the middle of the month, to be adjusted on the cards.
        if isAnswer, list.count <= 4, let month = list.compactMap({ months[$0] }).first {
            return next(day: 15, month: month, year: nil, today: today, calendar: calendar)
        }
        return nil
    }

    /// "1er", "15", "15th".
    private static func dayNumber(_ word: String) -> Int? {
        let digits = word.prefix { $0.isNumber }
        let suffix = String(word.dropFirst(digits.count))
        guard let value = Int(digits), (1...31).contains(value), ["", "er", "st", "nd", "rd", "th"].contains(suffix) else {
            return nil
        }
        return value
    }

    /// "15/01", "15/01/2027": the day first; swapped when the second number cannot be a month.
    private static func numericDate(in text: String, today: Date, calendar: Calendar) -> Date? {
        guard let range = text.range(
            of: #"\b[0-9]{1,2}/[0-9]{1,2}(/[0-9]{2,4})?\b"#, options: .regularExpression) else { return nil }
        let parts = text[range].split(separator: "/").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        var (day, month) = (parts[0], parts[1])
        if month > 12 { swap(&day, &month) }
        var year: Int?
        if parts.count > 2 { year = parts[2] < 100 ? 2_000 + parts[2] : parts[2] }
        return next(day: day, month: month, year: year, today: today, calendar: calendar)
    }

    /// The date, this year or the next one when it is past. Nil when it does not exist, or is past with its year said.
    private static func next(day: Int, month: Int, year: Int?, today: Date, calendar: Calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let current = calendar.component(.year, from: today)
        for candidate in year.map({ [$0] }) ?? [current, current + 1] {
            let components = DateComponents(year: candidate, month: month, day: day)
            guard let date = calendar.date(from: components), calendar.component(.day, from: date) == day else { continue }
            if date >= today { return date }
        }
        return nil
    }

    private static func next(dayOfMonth day: Int, today: Date, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: today)
        let month = calendar.component(.month, from: today)
        for offset in 0...2 {
            let index = month - 1 + offset
            let components = DateComponents(year: year + index / 12, month: index % 12 + 1, day: day)
            guard let date = calendar.date(from: components), calendar.component(.day, from: date) == day else { continue }
            if date >= today { return date }
        }
        return nil
    }
}
