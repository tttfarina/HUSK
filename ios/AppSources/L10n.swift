import SwiftUI

/// Reads a String Catalog entry by a key known only at run time (assistant sentences, card titles).
/// Static texts in views use `Text("key")` instead.
enum L10n {
    /// The language the app is shown in, for the words that come from the code (products, units).
    static let isFrench = Bundle.main.preferredLocalizations.first?.hasPrefix("fr") ?? true

    static func string(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    /// The key of a `Text` when part of it is only known at run time. An interpolated literal would look for "a.%@".
    static func key(_ key: String) -> LocalizedStringKey { LocalizedStringKey(key) }

    /// For entries with one `%@` argument.
    static func string(_ key: String, _ argument: String?) -> String {
        let format = string(key)
        guard let argument else { return format.replacingOccurrences(of: "%@", with: "") }
        return String(format: format, argument)
    }
}
