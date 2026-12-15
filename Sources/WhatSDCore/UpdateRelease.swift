import Foundation

/// What the updater needs from a GitHub release.
public struct ReleaseInfo: Equatable, Sendable {
    /// The tag without a leading "v".
    public var version: String
    /// The release page. Always https.
    public var pageURL: URL
    /// The release zip, or nil when the asset is missing or on an untrusted host.
    public var downloadURL: URL?
    public var notes: String?

    public init(version: String, pageURL: URL, downloadURL: URL?, notes: String?) {
        self.version = version
        self.pageURL = pageURL
        self.downloadURL = downloadURL
        self.notes = notes
    }
}

/// Parses the GitHub "latest release" response. Lives in Core so it can be
/// tested: the app target has no test target.
public enum UpdateRelease {
    /// Nil when the JSON is invalid, or the tag or an https page URL is missing.
    public static func parse(_ data: Data, assetName: String) -> ReleaseInfo? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let urlString = json["html_url"] as? String,
              let pageURL = URL(string: urlString),
              pageURL.scheme == "https" else { return nil }

        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let downloadURL = (json["assets"] as? [[String: Any]])?
            .first(where: { ($0["name"] as? String) == assetName })
            .flatMap { $0["browser_download_url"] as? String }
            .flatMap { URL(string: $0) }
            .flatMap { GitHubReleaseHost.isTrusted($0) ? $0 : nil }
        return ReleaseInfo(
            version: version,
            pageURL: pageURL,
            downloadURL: downloadURL,
            notes: json["body"] as? String
        )
    }
}
