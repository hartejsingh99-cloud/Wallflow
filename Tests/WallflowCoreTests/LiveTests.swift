import XCTest
@testable import WallflowCore

final class LiveTests: XCTestCase {
    // MARK: Live desktop set

    func testLiveDesktopsToggleAndPersist() throws {
        var live = LiveDesktops()
        XCTAssertFalse(live.contains("S1"))
        live.toggle("S1")
        live.toggle("S2")
        live.toggle("S2")
        XCTAssertEqual(live.spaces, ["S1"])
        let decoded = try JSONDecoder().decode(LiveDesktops.self, from: JSONEncoder().encode(live))
        XCTAssertEqual(decoded, live)
    }

    // MARK: Playback policy

    func testPlaysOnlyWhenEverythingAllows() {
        XCTAssertTrue(PlaybackPolicy.shouldPlay(onActiveSpace: true, visible: true, lowPower: false,
                                                onBattery: false, pauseOnBattery: true))
        XCTAssertFalse(PlaybackPolicy.shouldPlay(onActiveSpace: false, visible: true, lowPower: false,
                                                 onBattery: false, pauseOnBattery: true), "other desktop")
        XCTAssertFalse(PlaybackPolicy.shouldPlay(onActiveSpace: true, visible: false, lowPower: false,
                                                 onBattery: false, pauseOnBattery: true), "covered")
        XCTAssertFalse(PlaybackPolicy.shouldPlay(onActiveSpace: true, visible: true, lowPower: true,
                                                 onBattery: false, pauseOnBattery: false), "Low Power Mode")
        XCTAssertFalse(PlaybackPolicy.shouldPlay(onActiveSpace: true, visible: true, lowPower: false,
                                                 onBattery: true, pauseOnBattery: true), "battery")
        XCTAssertTrue(PlaybackPolicy.shouldPlay(onActiveSpace: true, visible: true, lowPower: false,
                                                onBattery: true, pauseOnBattery: false), "battery allowed")
    }

    // MARK: Choosing live items

    func testChoosePrefersOwnVideosThenStills() {
        let own = [URL(fileURLWithPath: "/m/own1.mp4")]
        let stills = [URL(fileURLWithPath: "/p/wallhaven-a.jpg")]
        let items = LiveSource.choose(count: 2, own: own, stills: stills, avoiding: [])
        XCTAssertEqual(items, [.video(own[0]), .panZoom(stills[0])])
    }

    func testChooseAvoidsCurrentButReusesWhenShort() {
        let own = [URL(fileURLWithPath: "/m/a.mp4"), URL(fileURLWithPath: "/m/b.mp4")]
        XCTAssertEqual(LiveSource.choose(count: 1, own: own, stills: [], avoiding: [own[0]]),
                       [.video(own[1])])
        // Only the avoided one exists: reuse it rather than leave the desktop empty.
        XCTAssertEqual(LiveSource.choose(count: 1, own: [own[0]], stills: [], avoiding: [own[0]]),
                       [.video(own[0])])
        XCTAssertEqual(LiveSource.choose(count: 2, own: [], stills: [], avoiding: []), [])
    }

    func testOwnVideosListsOnlyVideoFilesAtTopLevel() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Sub"), withIntermediateDirectories: true)
        for name in ["a.mp4", "b.MOV", "c.m4v", "notes.txt", "Sub/nested.mp4"] {
            try Data().write(to: dir.appendingPathComponent(name))
        }
        let source = LiveSource(videoDirectory: dir, stillsDirectory: dir)
        XCTAssertEqual(source.ownVideos().map(\.lastPathComponent).sorted(), ["a.mp4", "b.MOV", "c.m4v"],
                       "only top-level video files")
    }

    // MARK: Topology for pinning

    func testTopologyCarriesManagedIDAndCurrentSpace() {
        let groups: [[String: Any]] = [[
            "Display Identifier": "AAAA-1111",
            "Current Space": ["uuid": "S2", "ManagedSpaceID": 20],
            "Spaces": [["type": 0, "uuid": "S1", "ManagedSpaceID": 10], ["type": 0, "uuid": "S2", "ManagedSpaceID": 20]],
        ]]
        let refs = SpaceTopology.parse(groups: groups, displayUUIDs: [1: "AAAA-1111"])
        XCTAssertEqual(refs.map(\.managedID), [10, 20])
        XCTAssertEqual(SpaceTopology.currentSpaces(groups: groups, displayUUIDs: [1: "AAAA-1111"]), [1: "S2"])
        let targets = SpaceTopology.targets(displays: [DisplayInfo(id: 1, pixelWidth: 100, pixelHeight: 100)], spaces: refs)
        XCTAssertEqual(targets.map(\.managedSpaceID), [10, 20])
    }
}

@MainActor
final class RotatorLiveTests: XCTestCase {
    func testRotateAndFillSkipLiveDesktops() async throws {
        let a = DesktopTarget(displayID: 1, spaceUUID: "S1", pixelWidth: 3024, pixelHeight: 1964)
        let live = DesktopTarget(displayID: 1, spaceUUID: "LIVE", pixelWidth: 3024, pixelHeight: 1964)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fetcher = RoutingFetcher { url in
            url.host == "wallhaven.cc" ? (searchJSON(["s1", "s2"]), 200) : (Data("jpeg".utf8), 200)
        }
        let setter = FakeSetter([a, live])
        let rotator = Rotator(client: WallhavenClient(session: fetcher), store: ImageStore(directory: dir, fetcher: fetcher),
                              setter: setter, categories: { CategorySelection() },
                              isLive: { $0.spaceUUID == "LIVE" })
        let rotated = try await rotator.rotate()
        XCTAssertEqual(rotated, 1)
        XCTAssertNil(setter.applied[live], "rotation leaves the live desktop's poster alone")
        let filled = try await rotator.fillMissing()
        XCTAssertEqual(filled, 0, "a live desktop's poster is not 'missing'")
    }
}
