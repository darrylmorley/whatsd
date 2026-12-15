import XCTest
@testable import WhatSDCore

final class UpdateReleaseTests: XCTestCase {
    let asset = "WhatSD.zip"
    let trustedZip = "https://github.com/darrylmorley/whatsd/releases/download/v1.2.0/WhatSD.zip"

    func json(
        tag: Any? = "v1.2.0",
        page: Any? = "https://github.com/darrylmorley/whatsd/releases/tag/v1.2.0",
        body: Any? = "Notes",
        assets: [[String: Any]]? = nil
    ) -> Data {
        var root: [String: Any] = [:]
        if let tag { root["tag_name"] = tag }
        if let page { root["html_url"] = page }
        if let body { root["body"] = body }
        root["assets"] = assets ?? [["name": "WhatSD.zip", "browser_download_url": trustedZip]]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    func testValidRelease() {
        XCTAssertEqual(UpdateRelease.parse(json(), assetName: asset), ReleaseInfo(
            version: "1.2.0",
            pageURL: URL(string: "https://github.com/darrylmorley/whatsd/releases/tag/v1.2.0")!,
            downloadURL: URL(string: trustedZip)!,
            notes: "Notes"))
    }

    func testTagWithoutPrefix() {
        XCTAssertEqual(UpdateRelease.parse(json(tag: "1.2.0"), assetName: asset)?.version, "1.2.0")
    }

    func testMissingAssetGivesNoDownload() {
        let info = UpdateRelease.parse(json(assets: []), assetName: asset)
        XCTAssertNotNil(info)
        XCTAssertNil(info?.downloadURL)
    }

    func testAssetWithAnotherNameIsIgnored() {
        let info = UpdateRelease.parse(
            json(assets: [["name": "WhatSD-arm64.zip", "browser_download_url": trustedZip]]), assetName: asset)
        XCTAssertNil(info?.downloadURL)
    }

    func testUntrustedAssetHostGivesNoDownload() {
        let info = UpdateRelease.parse(
            json(assets: [["name": "WhatSD.zip", "browser_download_url": "https://example.com/WhatSD.zip"]]),
            assetName: asset)
        XCTAssertNotNil(info)
        XCTAssertNil(info?.downloadURL)
    }

    func testHTTPPageURLIsRejected() {
        XCTAssertNil(UpdateRelease.parse(json(page: "http://github.com/darrylmorley/whatsd"), assetName: asset))
    }

    func testMissingTagOrPageIsRejected() {
        XCTAssertNil(UpdateRelease.parse(json(tag: nil), assetName: asset))
        XCTAssertNil(UpdateRelease.parse(json(page: nil), assetName: asset))
    }

    func testInvalidJSONIsRejected() {
        XCTAssertNil(UpdateRelease.parse(Data("not json".utf8), assetName: asset))
        XCTAssertNil(UpdateRelease.parse(Data("[]".utf8), assetName: asset))
    }

    func testMissingNotes() {
        XCTAssertNil(UpdateRelease.parse(json(body: nil), assetName: asset)?.notes)
    }
}
