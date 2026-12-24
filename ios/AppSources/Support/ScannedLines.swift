import CaptureCore
import ShoppingCore
import TaskCore

extension [String] {
    /// Adds the lines read on a paper one by one. A line that cannot be used (empty, too long) is left out instead of
    /// stopping the others. Returns how many were added; throws the refusal when none was.
    func addEach(_ add: (String) throws -> Void) throws -> Int {
        var count = 0
        var refusal: Error?
        for line in self {
            do {
                try add(line)
                count += 1
            } catch {
                guard error is ShoppingError || error is TaskError || error is NoteError else { throw error }
                refusal = error
            }
        }
        if count == 0, let refusal { throw refusal }
        return count
    }
}
