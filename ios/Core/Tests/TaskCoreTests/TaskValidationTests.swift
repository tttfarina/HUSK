import XCTest
@testable import TaskCore

final class TaskValidationTests: XCTestCase {
    func testTitleTrimmed() throws {
        XCTAssertEqual(try TaskValidation.validatedTitle("  Appeler Léa \n"), "Appeler Léa")
    }

    func testEmptyAndBlankTitlesRejected() {
        for text in ["", "   ", "\n\t "] {
            XCTAssertThrowsError(try TaskValidation.validatedTitle(text)) {
                XCTAssertEqual($0 as? TaskError, .emptyTitle)
            }
        }
    }

    func testTitleLengthBoundary() throws {
        let ok = String(repeating: "a", count: TaskLimits.titleMaxLength)
        XCTAssertEqual(try TaskValidation.validatedTitle(ok), ok)
        XCTAssertThrowsError(try TaskValidation.validatedTitle(ok + "a")) {
            XCTAssertEqual($0 as? TaskError, .titleTooLong)
        }
    }

    func testEmojiCountsAsOneCharacter() throws {
        let title = String(repeating: "😀", count: TaskLimits.titleMaxLength)
        XCTAssertNoThrow(try TaskValidation.validatedTitle(title))
    }

    func testDurationBounds() {
        XCTAssertFalse(TaskValidation.isValidDuration(0))
        XCTAssertTrue(TaskValidation.isValidDuration(1))
        XCTAssertTrue(TaskValidation.isValidDuration(600))
        XCTAssertFalse(TaskValidation.isValidDuration(601))
        XCTAssertFalse(TaskValidation.isValidDuration(-1))
        XCTAssertThrowsError(try TaskValidation.validatedMinutes(0)) {
            XCTAssertEqual($0 as? TaskError, .invalidDuration)
        }
    }

    func testBlankStepsAreDropped() throws {
        let steps = try TaskValidation.validatedSteps([
            StepDraft(title: " a "), StepDraft(title: "  "), StepDraft(title: "b", isDone: true)
        ])
        XCTAssertEqual(steps.map(\.title), ["a", "b"])
        XCTAssertEqual(steps.map(\.isDone), [false, true])
    }

    func testStepTooLong() {
        let long = String(repeating: "x", count: TaskLimits.stepTitleMaxLength + 1)
        XCTAssertThrowsError(try TaskValidation.validatedSteps([StepDraft(title: long)])) {
            XCTAssertEqual($0 as? TaskError, .stepTooLong)
        }
    }

    func testStepCountBoundary() throws {
        let fifty = (0..<TaskLimits.maxSteps).map { StepDraft(title: "s\($0)") }
        XCTAssertEqual(try TaskValidation.validatedSteps(fifty).count, 50)
        XCTAssertThrowsError(try TaskValidation.validatedSteps(fifty + [StepDraft(title: "one more")])) {
            XCTAssertEqual($0 as? TaskError, .tooManySteps)
        }
    }

    func testBlankStepsDoNotCountTowardLimit() throws {
        let drafts = (0..<TaskLimits.maxSteps).map { StepDraft(title: "s\($0)") }
            + [StepDraft(title: "  ")]
        XCTAssertEqual(try TaskValidation.validatedSteps(drafts).count, 50)
    }

    func testCollapsingWhitespace() {
        XCTAssertEqual(TaskValidation.collapsingWhitespace("a\n\nb   c\t d"), "a b c d")
        XCTAssertEqual(TaskValidation.collapsingWhitespace("  \n "), "")
    }

    func testIsSavable() {
        XCTAssertTrue(TaskValidation.isSavable(title: "x", minutes: 15, steps: []))
        XCTAssertFalse(TaskValidation.isSavable(title: " ", minutes: 15, steps: []))
        XCTAssertFalse(TaskValidation.isSavable(title: "x", minutes: 0, steps: []))
        XCTAssertFalse(TaskValidation.isSavable(
            title: "x", minutes: 15,
            steps: [StepDraft(title: String(repeating: "y", count: 201))]))
    }
}
