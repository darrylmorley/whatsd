import XCTest
@testable import WhatSDCore

final class AppIdentityTests: XCTestCase {
    func testRemoteNewerByMajor() {
        XCTAssertTrue(AppIdentity.isNewer(remote: "2.0.0", current: "1.9.9"))
    }

    func testRemoteNewerByMinor() {
        XCTAssertTrue(AppIdentity.isNewer(remote: "1.2.0", current: "1.1.5"))
    }

    func testRemoteNewerByPatch() {
        XCTAssertTrue(AppIdentity.isNewer(remote: "1.0.1", current: "1.0.0"))
    }

    func testEqualIsNotNewer() {
        XCTAssertFalse(AppIdentity.isNewer(remote: "1.2.3", current: "1.2.3"))
    }

    func testOlderIsNotNewer() {
        XCTAssertFalse(AppIdentity.isNewer(remote: "1.0.0", current: "1.0.1"))
    }

    func testDifferentSegmentCounts() {
        // "1.2" reads as "1.2.0", so "1.2.1" is newer and "1.2" is not newer
        // than "1.2.0".
        XCTAssertTrue(AppIdentity.isNewer(remote: "1.2.1", current: "1.2"))
        XCTAssertFalse(AppIdentity.isNewer(remote: "1.2", current: "1.2.0"))
    }

    func testLongerRemoteWithTrailingZerosNotNewer() {
        XCTAssertFalse(AppIdentity.isNewer(remote: "1.0.0.0", current: "1.0.0"))
    }

    func testNonNumericSegmentsCompareAsZero() {
        // "0.1.0-dev" reads as [0,1,0], so it is older than any later release.
        XCTAssertTrue(AppIdentity.isNewer(remote: "1.0.0", current: "0.1.0-dev"))
        XCTAssertFalse(AppIdentity.isNewer(remote: "0.1.0-dev", current: "1.0.0"))
    }

    /// Pins a known quirk: a dev build compares equal to 0.1.0, so it only sees
    /// later releases as newer. Harmless, since a dev build can't install.
    func testDevBuildEqualsItsBaseRelease() {
        XCTAssertFalse(AppIdentity.isNewer(remote: "0.1.0", current: "0.1.0-dev"))
        XCTAssertTrue(AppIdentity.isNewer(remote: "0.1.1", current: "0.1.0-dev"))
    }

    func testIdentityMatchesBuildScript() {
        XCTAssertEqual(AppIdentity.bundleID, "uk.whatsd.whatsd")
        XCTAssertEqual(AppIdentity.zipAssetName, "WhatSD.zip")
        XCTAssertEqual(AppIdentity.appBundleName, "WhatSD.app")
    }

    func testGithubURL() {
        XCTAssertEqual(AppIdentity.githubURL.absoluteString, "https://github.com/darrylmorley/whatsd")
    }

    func testLatestReleaseAPIEndpoint() {
        XCTAssertEqual(
            AppIdentity.latestReleaseAPI.absoluteString,
            "https://api.github.com/repos/darrylmorley/whatsd/releases/latest"
        )
    }
}
