import Foundation

public protocol HTTPFetching: Sendable {
    func data(from url: URL) async throws -> (Data, URLResponse)
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension HTTPFetching {
    /// Test doubles route by URL; headers don't matter to them.
    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(from: request.url!)
    }
}

extension URLSession: HTTPFetching {
    public func data(from url: URL) async throws -> (Data, URLResponse) {
        try await data(from: url, delegate: nil)
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request, delegate: nil)
    }
}

public struct WallhavenImage: Decodable, Hashable, Sendable {
    public let id: String
    public let path: URL
    public let dimension_x: Int
    public let dimension_y: Int

    public init(id: String, path: URL, dimension_x: Int, dimension_y: Int) {
        self.id = id
        self.path = path
        self.dimension_x = dimension_x
        self.dimension_y = dimension_y
    }
}

public struct SearchPage: Sendable {
    public let images: [WallhavenImage]
    public let lastPage: Int
}

public enum WallhavenError: Error, Equatable, LocalizedError {
    case http(Int)

    public var errorDescription: String? {
        switch self {
        case .http(429): "Wallhaven rate limit hit — will retry next rotation"
        case .http(let code): "Wallhaven returned HTTP \(code)"
        }
    }
}

/// Keyless Wallhaven search: SFW only, this month's toplist.
public struct WallhavenClient: Sendable {
    let session: HTTPFetching

    public init(session: HTTPFetching = URLSession.shared) {
        self.session = session
    }

    public func searchURL(categories: CategorySelection, filter: ScreenFilter, page: Int) -> URL {
        var c = URLComponents(string: "https://wallhaven.cc/api/v1/search")!
        c.queryItems = [
            URLQueryItem(name: "categories", value: categories.apiValue),
            URLQueryItem(name: "purity", value: "100"),
            URLQueryItem(name: "sorting", value: "toplist"),
            URLQueryItem(name: "topRange", value: "1M"),
            URLQueryItem(name: "atleast", value: filter.atleast),
            URLQueryItem(name: "ratios", value: filter.ratios),
            URLQueryItem(name: "page", value: String(page)),
        ]
        return c.url!
    }

    public func search(categories: CategorySelection, filter: ScreenFilter, page: Int) async throws -> SearchPage {
        let (data, response) = try await session.data(from: searchURL(categories: categories, filter: filter, page: page))
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw WallhavenError.http(http.statusCode)
        }
        struct Meta: Decodable { let last_page: Int }
        struct Body: Decodable { let data: [WallhavenImage]; let meta: Meta }
        let body = try JSONDecoder().decode(Body.self, from: data)
        return SearchPage(images: body.data, lastPage: max(body.meta.last_page, 1))
    }
}
