import Foundation

extension String {
    /// The first letter in capital, for a date used as a title ("Mercredi").
    var withCapital: String { prefix(1).localizedUppercase + dropFirst() }
}
