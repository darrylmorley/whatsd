import XCTest
@testable import WhatSDDarwinBackend
import WhatSDCore

final class VolumeTests: XCTestCase {
    func testWholeDiskName() {
        XCTAssertEqual(wholeDiskName(forBSDDevice: "disk12s1"), "disk12")
        XCTAssertEqual(wholeDiskName(forBSDDevice: "/dev/disk12s1"), "disk12")
        XCTAssertEqual(wholeDiskName(forBSDDevice: "disk5"), "disk5")
        XCTAssertEqual(wholeDiskName(forBSDDevice: "disk3s1s1"), "disk3")
        XCTAssertEqual(wholeDiskName(forBSDDevice: "disk100s2"), "disk100")
    }

    func testVolumesFilterByWholeDisk() {
        let mounts = [
            mount(device: "disk12s1", whole: "disk12", name: "Untitled"),
            mount(device: "disk12s2", whole: "disk12", name: "Second"),
            mount(device: "disk1s1", whole: "disk1", name: "Macintosh HD"),
        ]
        let cardVolumes = volumes(forWholeDisk: "disk12", in: mounts)
        XCTAssertEqual(cardVolumes.count, 2)
        XCTAssertEqual(cardVolumes.map(\.name), ["Untitled", "Second"])
    }

    func testLooksLikeCardReader() {
        XCTAssertTrue(looksLikeCardReader(vendor: "Generic", model: "USB SD Reader"))
        XCTAssertTrue(looksLikeCardReader(vendor: "Realtek", model: "USB Card Reader"))
        XCTAssertTrue(looksLikeCardReader(vendor: nil, model: "SD/MMC"))
        XCTAssertFalse(looksLikeCardReader(vendor: "SanDisk", model: "Cruzer Blade"))
        XCTAssertFalse(looksLikeCardReader(vendor: "Samsung", model: "T7 SSD"))
        // Must not match a bare "reader" device.
        XCTAssertFalse(looksLikeCardReader(vendor: "Plustek", model: "Barcode Reader"))
    }

    func testWholeDiskNamePathologicalInput() {
        XCTAssertEqual(wholeDiskName(forBSDDevice: ""), "")
        XCTAssertEqual(wholeDiskName(forBSDDevice: "notadisk"), "notadisk")
        XCTAssertEqual(wholeDiskName(forBSDDevice: "disk"), "disk")
    }

    private func mount(device: String, whole: String, name: String) -> MountedVolume {
        MountedVolume(
            device: device,
            wholeDisk: whole,
            volume: SDCardVolume(name: name, fileSystem: "exfat")
        )
    }
}
