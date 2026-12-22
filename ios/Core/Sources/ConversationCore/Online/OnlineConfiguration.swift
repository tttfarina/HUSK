import Foundation

/// Where the online assistant lives, read from the build configuration (Info.plist, filled from `project.yml`).
/// Nothing secret is stored in the repository: the URL and the public (publishable) key are put in the build settings
/// by the person who builds. When one of them is missing, `OnlineConfiguration` is nil and the online assistant is
/// simply "not configured": the app works locally.
///
/// The publishable key only identifies the project to Supabase Auth; it gives no access to data by itself. The
/// secret key of the model provider never exists in the app.
public struct OnlineConfiguration: Equatable, Sendable {
    /// Info.plist keys.
    public enum InfoKey {
        public static let projectURL = "HUSKSupabaseURL"
        public static let publishableKey = "HUSKSupabasePublishableKey"
        /// Optional: base of the API (default: `<project>/functions/v1/api`).
        public static let apiBaseURL = "HUSKAPIBaseURL"
        /// Optional: version of the privacy policy shown at consent time.
        public static let policyVersion = "HUSKPolicyVersion"
    }

    /// Version of the policy text, sent with the consent (the server keeps it as a proof). Must be one of the versions
    /// the server accepts (`ACCEPTED_POLICY_VERSIONS`).
    public static let defaultPolicyVersion = "2026-12-01"

    public let projectURL: URL
    public let publishableKey: String
    public let apiBaseURL: URL
    public let policyVersion: String

    public init?(projectURL: String?, publishableKey: String?, apiBaseURL: String? = nil, policyVersion: String? = nil) {
        guard let project = Self.url(projectURL), let key = Self.key(publishableKey) else { return nil }
        let api: URL
        if let custom = Self.url(apiBaseURL) {
            api = custom
        } else {
            api = project.appendingPathComponent("functions/v1/api")
        }
        let version = Self.clean(policyVersion) ?? Self.defaultPolicyVersion
        guard version.count <= 32 else { return nil }
        self.projectURL = project
        self.publishableKey = key
        self.apiBaseURL = api
        self.policyVersion = version
    }

    /// From the Info.plist dictionary of the bundle.
    public init?(info: [String: Any]?) {
        self.init(
            projectURL: info?[InfoKey.projectURL] as? String, publishableKey: info?[InfoKey.publishableKey] as? String,
            apiBaseURL: info?[InfoKey.apiBaseURL] as? String, policyVersion: info?[InfoKey.policyVersion] as? String)
    }

    /// `<project>/auth/v1/<path>`
    public func authURL(_ path: String) -> URL {
        projectURL.appendingPathComponent("auth/v1").appendingPathComponent(path)
    }

    /// `<api>/v1/<path>`
    public func apiURL(_ path: String) -> URL {
        apiBaseURL.appendingPathComponent("v1").appendingPathComponent(path)
    }

    // MARK: Reading values

    /// A value of the build settings that was never filled stays empty, or keeps its `$(NAME)` placeholder.
    private static func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
              !trimmed.contains("$(") else { return nil }
        return trimmed
    }

    /// HTTPS (or HTTP to the machine itself), a host, no credentials in the URL, no query.
    private static func url(_ text: String?) -> URL? {
        guard let value = clean(text), let url = URL(string: value), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        let scheme = url.scheme?.lowercased()
        if scheme == "https" { return url }
        if scheme == "http", ["localhost", "127.0.0.1", "::1"].contains(host.lowercased()) { return url }
        return nil
    }

    /// A key has no space and is long enough to be real.
    private static func key(_ text: String?) -> String? {
        guard let value = clean(text), value.count >= 16, value.count <= 600,
              !value.contains(where: { $0.isWhitespace }) else { return nil }
        return value
    }
}
