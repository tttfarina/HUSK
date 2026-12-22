import Foundation

/// Reads a String Catalog entry by a key known only at run time (assistant sentences, card titles).
/// Static texts in views use `Text("key")` instead.
enum L10n {
    static func string(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    /// For entries with one `%@` argument.
    static func string(_ key: String, _ argument: String?) -> String {
        let format = string(key)
        guard let argument else { return format.replacingOccurrences(of: "%@", with: "") }
        return String(format: format, argument)
    }
}
