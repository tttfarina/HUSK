import Foundation

/// Minimal seam towards the future "daily planning" feature.
/// The implementation (`TaskCreatorAdapter`) lives in TaskCore. It only creates the task:
/// archiving the source note is done by `NoteStore.convertToTask`, never by the creator.
public protocol TaskCreating {
    func createTask(title: String) throws
}
