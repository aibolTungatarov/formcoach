import Foundation

/// Where the coach server is. Comes from the app's Info.plist, which Xcode fills from
/// `Config/Coach.xcconfig` (not in the repository, see `Config/Coach.example.xcconfig`).
public struct CloudCoachConfiguration: Sendable, Equatable {
    public static let baseURLKey = "CoachBaseURL"
    public static let appTokenKey = "CoachAppToken"

    let baseURL: URL
    /// Keeps strangers from casually using the server. It ships inside the app and can be extracted,
    /// so it is not a real secret; the Anthropic key is one and exists only on the server.
    let appToken: String

    /// `nil` unless both values are set and the connection would be encrypted.
    /// Plain HTTP is accepted only for a server on this machine.
    public init?(baseURL: String?, appToken: String?) {
        let token = (appToken ?? "").trimmed
        guard !token.isEmpty,
              let url = URL(string: (baseURL ?? "").trimmed),
              let host = url.host(), !host.isEmpty,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
        else { return nil }
        self.baseURL = url
        self.appToken = token
    }

    public init?(bundle: Bundle) {
        self.init(
            baseURL: bundle.object(forInfoDictionaryKey: Self.baseURLKey) as? String,
            appToken: bundle.object(forInfoDictionaryKey: Self.appTokenKey) as? String
        )
    }
}
