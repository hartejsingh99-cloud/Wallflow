import XCTest
@testable import WallflowCore

final class RoutingFetcher: HTTPFetching, @unchecked Sendable {
    let route: (URL) -> (Data, Int)
    var requested: [URL] = []
    init(_ route: @escaping (URL) -> (Data, Int)) { self.route = route }
    func data(from url: URL) async throws -> (Data, URLResponse) {
        requested.append(url)
        let (d, s) = route(url)
        return (d, HTTPURLResponse(url: url, statusCode: s, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
final class FakeSetter: DesktopSetting {
    var list: [DesktopTarget]
    var applied: [DesktopTarget: URL] = [:]
    var supportsAllSpaces = true
    init(_ list: [DesktopTarget]) { self.list = list }
    func targets() -> [DesktopTarget] { list }
    func currentImage(on target: DesktopTarget) -> URL? { applied[target] }
    func set(_ file: URL, on target: DesktopTarget) async throws { applied[target] = file }
}

func img(_ id: String) -> WallhavenImage {
    WallhavenImage(id: id, path: URL(string: "https://w.wallhaven.cc/full/xx/wallhaven-\(id).jpg")!,
                   dimension_x: 3840, dimension_y: 2160)
}

func searchJSON(_ ids: [String], lastPage: Int = 1) -> Data {
    let items = ids.map {
        #"{"id":"\#($0)","path":"https://w.wallhaven.cc/full/xx/wallhaven-\#($0).jpg","dimension_x":3840,"dimension_y":2160}"#
    }
    return #"{"data":[\#(items.joined(separator: ","))],"meta":{"last_page":\#(lastPage)}}"#.data(using: .utf8)!
}

@MainActor
final class RotatorTests: XCTestCase {
    let a = DesktopTarget(displayID: 1, spaceUUID: "S1", pixelWidth: 3024, pixelHeight: 1964)
    let b = DesktopTarget(displayID: 1, spaceUUID: "S2", pixelWidth: 3024, pixelHeight: 1964)
    let c = DesktopTarget(displayID: 2, spaceUUID: "S3", pixelWidth: 3840, pixelHeight: 2160)

    func testAssignmentDistinct() {
        let r = Rotator.assign(targets: [a, b], candidates: [a.filter: [img("1"), img("2"), img("3")]], used: [])
        XCTAssertEqual(r[a]?.id, "1")
        XCTAssertEqual(r[b]?.id, "2")
    }

    func testAssignmentSkipsUsed() {
        let r = Rotator.assign(targets: [a, b], candidates: [a.filter: [img("1"), img("2"), img("3")]], used: ["1"])
        XCTAssertEqual(Set([r[a]!.id, r[b]!.id]), ["2", "3"])
    }

    func testAssignmentReusesWhenShort() {
        // Only one fresh image for two desktops: the second reuses a used one, never stays unset.
        let r = Rotator.assign(targets: [a, b], candidates: [a.filter: [img("1"), img("2")]], used: ["1"])
        XCTAssertEqual(r[a]?.id, "2")
        XCTAssertEqual(r[b]?.id, "1")
        // A single candidate still covers every target.
        let one = Rotator.assign(targets: [a, b], candidates: [a.filter: [img("9")]], used: [])
        XCTAssertEqual(one.count, 2)
        // No candidates for a filter: that target is skipped, not crashed.
        XCTAssertNil(Rotator.assign(targets: [c], candidates: [:], used: [])[c])
    }

    func testRotateSetsEveryTarget() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fetcher = RoutingFetcher { url in
            if url.host == "wallhaven.cc" {
                return url.absoluteString.contains("16x9") && !url.absoluteString.contains("16x10")
                    ? (searchJSON(["c1"]), 200) : (searchJSON(["a1", "a2", "a3"]), 200)
            }
            return (Data("jpeg".utf8), 200)
        }
        let setter = FakeSetter([a, b, c])
        let rotator = Rotator(client: WallhavenClient(session: fetcher),
                              store: ImageStore(directory: dir, fetcher: fetcher),
                              setter: setter, categories: { CategorySelection() })
        let count = try await rotator.rotate()
        XCTAssertEqual(count, 3)
        XCTAssertEqual(Set(setter.applied.values.map(\.lastPathComponent)).count, 3, "each desktop gets its own image")
        XCTAssertEqual(setter.applied[c]?.lastPathComponent, "wallhaven-c1.jpg")
    }

    func testFillMissingOnlyTouchesNewDesktops() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fetcher = RoutingFetcher { url in
            url.host == "wallhaven.cc" ? (searchJSON(["n1", "n2", "n3"]), 200) : (Data("jpeg".utf8), 200)
        }
        let store = ImageStore(directory: dir, fetcher: fetcher)
        let setter = FakeSetter([a, b])
        let mine = store.directory.appendingPathComponent("wallhaven-old.jpg")
        setter.applied[a] = mine                                            // already a Wallflow image
        setter.applied[b] = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Sonoma.heic") // new desktop
        let rotator = Rotator(client: WallhavenClient(session: fetcher), store: store,
                              setter: setter, categories: { CategorySelection() })
        let changed = try await rotator.fillMissing()
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(setter.applied[a], mine, "desktops already showing a Wallflow image are left alone")
        XCTAssertTrue(setter.applied[b]!.lastPathComponent.hasPrefix("wallhaven-n"))
        // Nothing missing → no network at all.
        let before = fetcher.requested.count
        let second = try await rotator.fillMissing()
        XCTAssertEqual(second, 0)
        XCTAssertEqual(fetcher.requested.count, before)
    }

    func testFillMissingReplacesCopiedWallpaper() async throws {
        // macOS seeds a new Space with the wallpaper of the Space it was created from.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fetcher = RoutingFetcher { url in
            url.host == "wallhaven.cc" ? (searchJSON(["n1", "n2"]), 200) : (Data("jpeg".utf8), 200)
        }
        let store = ImageStore(directory: dir, fetcher: fetcher)
        let shared = store.directory.appendingPathComponent("wallhaven-old.jpg")
        let setter = FakeSetter([a, b])
        setter.applied[a] = shared
        setter.applied[b] = shared
        let rotator = Rotator(client: WallhavenClient(session: fetcher), store: store,
                              setter: setter, categories: { CategorySelection() })
        let changed = try await rotator.fillMissing()
        XCTAssertEqual(changed, 1)
        XCTAssertEqual(setter.applied[a], shared, "first desktop keeps its image")
        XCTAssertNotEqual(setter.applied[b], shared, "the copy gets its own")
    }

    func testRotateSurfacesFetchError() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fetcher = RoutingFetcher { _ in (Data(), 429) }
        let setter = FakeSetter([a])
        let rotator = Rotator(client: WallhavenClient(session: fetcher),
                              store: ImageStore(directory: dir, fetcher: fetcher),
                              setter: setter, categories: { CategorySelection() })
        do {
            _ = try await rotator.rotate()
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? WallhavenError, .http(429))
        }
        XCTAssertTrue(setter.applied.isEmpty)
    }
}
