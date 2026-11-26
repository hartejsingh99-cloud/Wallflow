import XCTest
@testable import WallflowCore

final class QueryTests: XCTestCase {
    func testCategoryApiValue() {
        XCTAssertEqual(CategorySelection(general: true, anime: true, people: false).apiValue, "110")
        XCTAssertEqual(CategorySelection(general: false, anime: true, people: false).apiValue, "010")
        XCTAssertEqual(CategorySelection(general: true, anime: true, people: true).apiValue, "111")
    }

    func testCannotDisableLastCategory() {
        var s = CategorySelection(general: false, anime: true, people: false)
        XCTAssertFalse(s.set(.anime, false))
        XCTAssertTrue(s.anime)
        XCTAssertTrue(s.set(.people, true))
        XCTAssertTrue(s.set(.anime, false))
        XCTAssertEqual(s.apiValue, "001")
    }

    func testFilterForBuiltIn() {
        let f = ScreenFilter.forPixels(width: 3024, height: 1964)
        XCTAssertEqual(f.atleast, "2560x1663")
        XCTAssertEqual(f.ratios, "16x10,16x9")
    }

    func testFilterForPortraitAndUltrawide() {
        XCTAssertEqual(ScreenFilter.forPixels(width: 1440, height: 2560).ratios, "9x16,10x16")
        XCTAssertEqual(ScreenFilter.forPixels(width: 1440, height: 2560).atleast, "1440x2560")
        XCTAssertEqual(ScreenFilter.forPixels(width: 3440, height: 1440).ratios, "21x9,32x9")
        XCTAssertEqual(ScreenFilter.forPixels(width: 3840, height: 2160).ratios, "16x9")
        XCTAssertEqual(ScreenFilter.forPixels(width: 3840, height: 2160).atleast, "2560x1440")
    }

    func testSearchURL() {
        let client = WallhavenClient(session: StubFetcher())
        let url = client.searchURL(categories: CategorySelection(general: true, anime: true, people: false),
                                   filter: ScreenFilter(atleast: "2560x1663", ratios: "16x10,16x9"), page: 2)
        let s = url.absoluteString
        XCTAssertTrue(s.hasPrefix("https://wallhaven.cc/api/v1/search?"))
        for part in ["categories=110", "purity=100", "sorting=toplist", "topRange=1M",
                     "atleast=2560x1663", "ratios=16x10,16x9", "page=2"] {
            XCTAssertTrue(s.contains(part), "missing \(part) in \(s)")
        }
    }

    func testDecodesSearchResponse() async throws {
        let data = try Data(contentsOf: Bundle.module.url(forResource: "search", withExtension: "json",
                                                          subdirectory: "Fixtures")!)
        let client = WallhavenClient(session: StubFetcher(responses: [data]))
        let page = try await client.search(categories: CategorySelection(), filter: ScreenFilter(atleast: "1x1", ratios: "16x9"), page: 1)
        XCTAssertEqual(page.images.count, 2)
        XCTAssertEqual(page.images[0].id, "pomr6m")
        XCTAssertEqual(page.images[0].path.absoluteString, "https://w.wallhaven.cc/full/po/wallhaven-pomr6m.jpg")
        XCTAssertEqual(page.lastPage, 6)
    }

    func testSearchThrowsOnHTTPError() async {
        let client = WallhavenClient(session: StubFetcher(responses: [Data()], status: 429))
        do {
            _ = try await client.search(categories: CategorySelection(), filter: ScreenFilter(atleast: "1x1", ratios: "16x9"), page: 1)
            XCTFail("expected throw")
        } catch let WallhavenError.http(code) {
            XCTAssertEqual(code, 429)
        } catch { XCTFail("wrong error \(error)") }
    }
}

final class StubFetcher: HTTPFetching, @unchecked Sendable {
    var responses: [Data]
    var status: Int
    var requested: [URL] = []
    init(responses: [Data] = [], status: Int = 200) { self.responses = responses; self.status = status }
    func data(from url: URL) async throws -> (Data, URLResponse) {
        requested.append(url)
        let body = responses.isEmpty ? Data() : responses.removeFirst()
        return (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
