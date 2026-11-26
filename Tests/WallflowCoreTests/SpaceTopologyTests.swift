import XCTest
@testable import WallflowCore

final class SpaceTopologyTests: XCTestCase {
    let uuids: [UInt32: String] = [1: "AAAA-1111", 2: "BBBB-2222"]

    func testParseMatchesDisplayUUID() {
        let groups: [[String: Any]] = [
            ["Display Identifier": "aaaa-1111", "Spaces": [["type": 0, "uuid": ""], ["type": 0, "uuid": "S2"]]],
            ["Display Identifier": "BBBB-2222", "Spaces": [["type": 0, "uuid": "S3"]]],
        ]
        XCTAssertEqual(SpaceTopology.parse(groups: groups, displayUUIDs: uuids),
                       [SpaceRef(displayID: 1, uuid: ""), SpaceRef(displayID: 1, uuid: "S2"),
                        SpaceRef(displayID: 2, uuid: "S3")])
    }

    func testParseMainIdentifier() {
        // "Displays have separate Spaces" off: one "Main" group spans every display.
        let groups: [[String: Any]] = [["Display Identifier": "Main", "Spaces": [["type": 0, "uuid": "S1"]]]]
        XCTAssertEqual(SpaceTopology.parse(groups: groups, displayUUIDs: uuids),
                       [SpaceRef(displayID: 1, uuid: "S1"), SpaceRef(displayID: 2, uuid: "S1")])
    }

    func testParseSkipsFullscreenSpaces() {
        let groups: [[String: Any]] = [
            ["Display Identifier": "AAAA-1111", "Spaces": [["type": 0, "uuid": "S1"], ["type": 4, "uuid": "FS"]]],
        ]
        XCTAssertEqual(SpaceTopology.parse(groups: groups, displayUUIDs: uuids), [SpaceRef(displayID: 1, uuid: "S1")])
    }

    func testTargetsFallBackWhenNoSpaces() {
        let displays = [DisplayInfo(id: 1, pixelWidth: 3024, pixelHeight: 1964),
                        DisplayInfo(id: 2, pixelWidth: 3840, pixelHeight: 2160)]
        let targets = SpaceTopology.targets(displays: displays, spaces: [SpaceRef(displayID: 1, uuid: "S1")])
        XCTAssertEqual(targets, [
            DesktopTarget(displayID: 1, spaceUUID: "S1", pixelWidth: 3024, pixelHeight: 1964),
            DesktopTarget(displayID: 2, spaceUUID: nil, pixelWidth: 3840, pixelHeight: 2160),
        ])
    }

    func testConfigPathAbsoluteOn27() {
        let url = URL(fileURLWithPath: "/Users/me/Pictures/Wallpapers/a.jpg")
        XCTAssertEqual(SystemDesktopSetter.configuration(for: url, absolutePaths: true)["ImageFilePath"] as? String,
                       "/Users/me/Pictures/Wallpapers/a.jpg")
        XCTAssertEqual(SystemDesktopSetter.configuration(for: url, absolutePaths: false)["ImageFilePath"] as? String,
                       "Users/me/Pictures/Wallpapers/a.jpg")
    }
}
