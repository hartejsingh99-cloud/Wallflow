import Foundation

public struct PexelsVideo: Decodable, Hashable, Sendable {
    public struct File: Decodable, Hashable, Sendable {
        public let link: URL
        public let file_type: String
        public let width: Int?
        public let height: Int?

        public init(link: URL, file_type: String, width: Int?, height: Int?) {
            self.link = link
            self.file_type = file_type
            self.width = width
            self.height = height
        }
    }

    public let id: Int
    public let video_files: [File]

    public init(id: Int, video_files: [File]) {
        self.id = id
        self.video_files = video_files
    }

    /// The smallest MP4 at least `minWidth` wide (less to download and decode), else the largest MP4.
    public func bestFile(minWidth: Int) -> File? {
        let mp4 = video_files.filter { $0.file_type == "video/mp4" && $0.width != nil }
        return mp4.filter { $0.width! >= minWidth }.min { $0.width! < $1.width! }
            ?? mp4.max { $0.width! < $1.width! }
    }
}

public enum PexelsError: Error, Equatable, LocalizedError {
    case http(Int)

    public var errorDescription: String? {
        switch self {
        case .http(401), .http(403): "Pexels rejected the API key"
        case .http(429): "Pexels rate limit hit"
        case .http(let code): "Pexels returned HTTP \(code)"
        }
    }
}

/// Pexels video search (free key from pexels.com/api; videos are free to use).
public struct PexelsClient: Sendable {
    public let apiKey: String
    let session: HTTPFetching

    /// Themes that loop well as a background.
    public static let queries = ["nature", "ocean waves", "forest", "mountains", "city night",
                                 "rain", "clouds", "aurora", "abstract", "space"]

    public init(apiKey: String, session: HTTPFetching = URLSession.shared) {
        self.apiKey = apiKey
        self.session = session
    }

    public func searchRequest(query: String, page: Int) -> URLRequest {
        var c = URLComponents(string: "https://api.pexels.com/videos/search")!
        c.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "orientation", value: "landscape"),
            URLQueryItem(name: "size", value: "large"),
            URLQueryItem(name: "per_page", value: "15"),
            URLQueryItem(name: "page", value: String(page)),
        ]
        var request = URLRequest(url: c.url!)
        request.setValue(apiKey, forHTTPHeaderField: "Authorization")
        return request
    }

    public func search(query: String, page: Int) async throws -> [PexelsVideo] {
        let (data, response) = try await session.data(for: searchRequest(query: query, page: page))
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw PexelsError.http(http.statusCode)
        }
        struct Body: Decodable { let videos: [PexelsVideo] }
        return try JSONDecoder().decode(Body.self, from: data).videos
    }
}
