import XCTest
import PlannerCore
@testable import PlanCore

/// Fixed day and builders. No real clock, no random value anywhere in these tests.
enum Fixtures {
    /// A Tuesday. The next Monday is 2026-12-28.
    static let today = CalendarDay(year: 2026, month: 12, day: 22)
    static let nextMonday = CalendarDay(year: 2026, month: 12, day: 28)

    static func bank() throws -> Bank { try BankLoader.loadBundled() }

    static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    static let paris = calendar("Europe/Paris")
    static let utc = calendar("UTC")

    static func input(
        _ bank: Bank,
        family: String = "sport_endurance",
        proposals: [String] = ["p.sport.training"],
        answers: [String: AnswerValue] = [:],
        template: String? = nil,
        adjustments: PlanAdjustments = .none,
        today: CalendarDay = Fixtures.today
    ) -> ProgramInput {
        ProgramInput(
            bank: bank, familyID: family, proposalIDs: proposals,
            answers: PlanAnswers(values: answers), today: today, templateID: template, adjustments: adjustments)
    }

    static func sessions(_ program: Program) -> [PlannedOccurrence] {
        program.occurrences.filter { $0.kind == .session }
    }

    /// Minutes of session per 7-day week.
    static func weeklyLoads(_ program: Program) -> [Int] {
        let loads = Guardrails.weeklyMinutes(program)
        return loads.keys.sorted().map { loads[$0] ?? 0 }
    }

    static func block(start: Int, minutes: Int) -> PlannerBlock {
        PlannerBlock(title: "x", startMinute: start, durationMinutes: minutes)
    }

    /// A small valid bank written inline, for the tests of the checks.
    static func miniQuestions(extra: String = "") -> String {
        """
        {"schema_version":1,"bank_version":1,"questions":[
          {"id":"q.n","type":"number","min":1,"max":5,"step":1,"unit":"count","default":3,"ai_default_allowed":true,
           "label":{"fr":"a","en":"a"},"reason":{"fr":"b","en":"b"}}\(extra)
        ]}
        """
    }

    static func miniFamily(id: String = "fam", proposalQuestion: String = "q.n", proposalCount: Int = 6, extraProposalID: String? = nil) -> String {
        var proposals: [String] = []
        for index in 0..<proposalCount {
            proposals.append("""
            {"id":"p.\(id).p\(index)","label":{"fr":"p","en":"p"},"question_ids":["\(proposalQuestion)"]}
            """)
        }
        if let extraProposalID {
            proposals.append("""
            {"id":"\(extraProposalID)","label":{"fr":"p","en":"p"},"question_ids":["\(proposalQuestion)"]}
            """)
        }
        return """
        {"schema_version":1,"bank_version":1,"family":{"id":"\(id)","label":{"fr":"f","en":"f"}},"health_notice":false,
         "proposals":[\(proposals.joined(separator: ","))],
         "program_templates":[{"id":"t.\(id).one","label":{"fr":"t","en":"t"}}]}
        """
    }

    static func data(_ text: String) -> Data { Data(text.utf8) }
}
