import XCTest
@testable import WallflowCore

final class ImageStoreTests: XCTestCase {
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testDownloadWritesFileOnce() async throws {
        let fetcher = StubFetcher(responses: [Data("jpeg".utf8)])
        let store = ImageStore(directory: dir, fetcher: fetcher)
        let first = try await store.download(img("x1"))
        XCTAssertEqual(first.lastPathComponent, "wallhaven-x1.jpg")
        XCTAssertEqual(try Data(contentsOf: first), Data("jpeg".utf8))
        _ = try await store.download(img("x1"))
        XCTAssertEqual(fetcher.requested.count, 1, "second download is served from disk")
    }

    func testDownloadRejectsHTTPError() async {
        let store = ImageStore(directory: dir, fetcher: StubFetcher(responses: [Data("nope".utf8)], status: 404))
        do { _ = try await store.download(img("x2")); XCTFail("expected throw") } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("wallhaven-x2.jpg").path))
    }

    func testPruneKeepsNewest() throws {
        let store = ImageStore(directory: dir, limit: 3, fetcher: StubFetcher())
        try makeFiles(5)
        try store.prune(protecting: [])
        XCTAssertEqual(ourFiles(), ["wallhaven-2.jpg", "wallhaven-3.jpg", "wallhaven-4.jpg"])
    }

    func testPruneSkipsProtectedAndUserFiles() throws {
        // Protected files count toward the cap: limit 2 = protected #0 + newest other (#2).
        let store = ImageStore(directory: dir, limit: 2, fetcher: StubFetcher())
        try makeFiles(3)
        try Data().write(to: dir.appendingPathComponent("my-own-photo.jpg"))
        try store.prune(protecting: [dir.appendingPathComponent("wallhaven-0.jpg")])
        XCTAssertEqual(ourFiles(), ["wallhaven-0.jpg", "wallhaven-2.jpg"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("my-own-photo.jpg").path))
    }

    func testUsedPersists() throws {
        let store = ImageStore(directory: dir, fetcher: StubFetcher())
        try store.markUsed(["a", "b"])
        XCTAssertEqual(ImageStore(directory: dir, fetcher: StubFetcher()).used, ["a", "b"])
    }

    private func makeFiles(_ n: Int) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for i in 0..<n {
            let url = dir.appendingPathComponent("wallhaven-\(i).jpg")
            try Data().write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1000 + i))],
                                                  ofItemAtPath: url.path)
        }
    }

    private func ourFiles() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix("wallhaven-") }.sorted()
    }
}
