import Foundation

/// Downloaded wallpapers on disk plus the ids already shown.
/// Only files named `wallhaven-*` are ever pruned, so images you drop in the folder are safe.
public final class ImageStore: @unchecked Sendable {
    public let directory: URL
    public let limit: Int
    private let fetcher: HTTPFetching
    private var usedFile: URL { directory.appendingPathComponent(".wallflow-used.json") }
    /// Remembered ids are capped so the file stays small; older ones can come back.
    private let usedCap = 2000
    public private(set) var used: Set<String> = []
    private var usedOrder: [String] = []

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/Wallpapers")
    }

    public init(directory: URL = ImageStore.defaultDirectory, limit: Int = 200, fetcher: HTTPFetching = URLSession.shared) {
        self.directory = directory
        self.limit = limit
        self.fetcher = fetcher
        if let data = try? Data(contentsOf: usedFile), let ids = try? JSONDecoder().decode([String].self, from: data) {
            usedOrder = ids
            used = Set(ids)
        }
    }

    public func localURL(for image: WallhavenImage) -> URL {
        let ext = image.path.pathExtension.isEmpty ? "jpg" : image.path.pathExtension
        return directory.appendingPathComponent("wallhaven-\(image.id).\(ext)")
    }

    public func download(_ image: WallhavenImage) async throws -> URL {
        let target = localURL(for: image)
        if FileManager.default.fileExists(atPath: target.path) { return target }
        let (data, response) = try await fetcher.data(from: image.path)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw WallhavenError.http(http.statusCode)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return target
    }

    public func markUsed(_ ids: [String]) throws {
        for id in ids where !used.contains(id) {
            used.insert(id)
            usedOrder.append(id)
        }
        if usedOrder.count > usedCap {
            usedOrder.removeFirst(usedOrder.count - usedCap)
            used = Set(usedOrder)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(usedOrder).write(to: usedFile, options: .atomic)
    }

    /// Deletes the oldest `wallhaven-*` files beyond `limit`, never one in `protecting`.
    public func prune(protecting: Set<URL>) throws {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        let keep = Set(protecting.map(\.standardizedFileURL.path))
        let files: [(URL, Date)] = names.filter { $0.hasPrefix("wallhaven-") }.map { name in
            let url = directory.appendingPathComponent(name)
            let date = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
            return (url, date)
        }.sorted { $0.1 > $1.1 }
        var kept = 0
        for (url, _) in files {
            if keep.contains(url.standardizedFileURL.path) { continue }
            if kept + keep.count < limit { kept += 1; continue }
            try fm.removeItem(at: url)
        }
    }
}
