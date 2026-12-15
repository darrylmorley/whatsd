import Foundation

/// App identity and version helpers for the self-updater, ported from What
/// Permission (itself from WhatBattery's AppInfo). The single source of truth
/// for the running version, the GitHub repo the updater polls, and the version
/// comparison.
public enum AppIdentity {
    public static let name = "WhatSD"
    /// owner/repo on GitHub: the public mirror that hosts the releases the updater downloads.
    public static let repo = "darrylmorley/whatsd"
    /// Must match BUNDLE_ID in scripts/smoke-test.sh.
    public static let bundleID = "uk.whatsd.whatsd"
    /// The bundle inside the release zip, and the zip's asset name on the release.
    public static let appBundleName = "WhatSD.app"
    public static let zipAssetName = "WhatSD.zip"

    /// From the .app's Info.plist (written by smoke-test.sh). A dev string under `swift run`.
    public static let version: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0-dev"

    /// A build with no matching GitHub tag (any version with a "-" suffix).
    public static var isDevBuild: Bool { version.contains("-") }

    public static var githubURL: URL { URL(string: "https://github.com/\(repo)")! }

    /// The release page for this version, or the releases list for a dev build.
    public static var releaseURL: URL {
        isDevBuild ? URL(string: "https://github.com/\(repo)/releases")!
                   : URL(string: "https://github.com/\(repo)/releases/tag/v\(version)")!
    }

    /// The GitHub API endpoint the updater polls for the latest release.
    public static var latestReleaseAPI: URL {
        URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    }

    /// Compare dot-separated numeric versions. Non-numeric segments compare as 0,
    /// so "0.1.0-dev" reads as [0,1,0]: equal to 0.1.0 and older than any later
    /// release. Release tags are plain x.y.z (release.sh enforces it).
    public static func isNewer(remote: String, current: String) -> Bool {
        let r = parts(remote), c = parts(current)
        for i in 0..<max(r.count, c.count) {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv != cv { return rv > cv }
        }
        return false
    }

    private static func parts(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0) ?? 0 }
    }
}
