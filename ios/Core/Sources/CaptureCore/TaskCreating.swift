import Foundation

/// Minimal seam towards the future "daily planning" feature.
/// The real implementation will come with that feature's spec.
public protocol TaskCreating {
    func createTask(title: String) throws
}
