import Foundation

/// Finds things to play: your own videos, then Pexels downloads, then pan/zoom over stills.
public final class LiveSource: @unchecked Sendable {
    public let videoDirectory: URL
    public let stillsDirectory: URL
    public var pexels: PexelsClient?
    let fetcher: HTTPFetching
    /// Pexels downloads kept on disk (videos are 10–50 MB each).
    let pexelsLimit = 15

    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    public static var defaultVideoDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Wallflow")
    }

    public init(videoDirectory: URL = LiveSource.defaultVideoDirectory,
                stillsDirectory: URL = ImageStore.defaultDirectory,
                pexels: PexelsClient?, fetcher: HTTPFetching = URLSession.shared) {
        self.videoDirectory = videoDirectory
        self.stillsDirectory = stillsDirectory
        self.pexels = pexels
        self.fetcher = fetcher
    }

    var pexelsDirectory: URL { videoDirectory.appendingPathComponent("Pexels") }

    private func files(in dir: URL, where keep: (URL) -> Bool) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                 options: .skipsHiddenFiles)) ?? []
        return urls.filter(keep).map(\.standardizedFileURL)
    }

    /// Videos you put in ~/Movies/Wallflow (top level only).
    public func ownVideos() -> [URL] {
        files(in: videoDirectory) { Self.videoExtensions.contains($0.pathExtension.lowercased()) }
    }

    public func pexelsVideos() -> [URL] {
        files(in: pexelsDirectory) { $0.pathExtension.lowercased() == "mp4" }
    }

    public func stills() -> [URL] {
        files(in: stillsDirectory) { $0.lastPathComponent.hasPrefix("wallhaven-") }
    }

    /// Picks `count` distinct items in priority order, avoiding what is playing now;
    /// falls back to reusing avoided items so no live desktop is left empty.
    public static func choose(count: Int, own: [URL], pexels: [URL], stills: [URL],
                              avoiding: Set<URL>) -> [LiveItem] {
        let ordered = own.map(LiveItem.video) + pexels.map(LiveItem.video) + stills.map(LiveItem.panZoom)
        var picked = ordered.filter { !avoiding.contains($0.file) }.prefix(count).map { $0 }
        if picked.count < count {
            let reuse = ordered.filter { item in !picked.contains(item) }
            picked += reuse.prefix(count - picked.count)
        }
        return Array(picked)
    }

    /// Picks items for `count` live desktops on a screen `minWidth` pixels wide.
    /// Downloads Pexels videos only when your own videos don't cover every desktop.
    public func pick(count: Int, minWidth: Int, avoiding: Set<URL>) async -> (items: [LiveItem], error: Error?) {
        var error: Error?
        let own = ownVideos().shuffled()
        var downloaded = pexelsVideos().shuffled()
        let freshOwn = own.filter { !avoiding.contains($0) }.count
        let freshPexels = downloaded.filter { !avoiding.contains($0) }.count
        if let pexels, freshOwn + freshPexels < count {
            do {
                let new = try await downloadPexels(count - freshOwn, client: pexels, minWidth: minWidth)
                downloaded = new + downloaded
            } catch let e {
                error = e
            }
        }
        let items = Self.choose(count: count, own: own,
                                pexels: downloaded, stills: stills().shuffled(), avoiding: avoiding)
        return (items, error)
    }

    private func downloadPexels(_ needed: Int, client: PexelsClient, minWidth: Int) async throws -> [URL] {
        let query = PexelsClient.queries.randomElement()!
        let videos = try await client.search(query: query, page: Int.random(in: 1...5))
        try FileManager.default.createDirectory(at: pexelsDirectory, withIntermediateDirectories: true)
        var result: [URL] = []
        for video in videos.shuffled() where result.count < needed {
            let target = pexelsDirectory.appendingPathComponent("pexels-\(video.id).mp4")
            if FileManager.default.fileExists(atPath: target.path) { continue }
            guard let file = video.bestFile(minWidth: minWidth) else { continue }
            let (data, response) = try await fetcher.data(from: file.link)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw PexelsError.http(http.statusCode) }
            try data.write(to: target, options: .atomic)
            result.append(target.standardizedFileURL)
        }
        prunePexels(keeping: Set(result))
        return result
    }

    private func prunePexels(keeping: Set<URL>) {
        let fm = FileManager.default
        let dated = pexelsVideos().map { url in
            (url, (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }
        for (url, _) in dated.dropFirst(pexelsLimit) where !keeping.contains(url) {
            try? fm.removeItem(at: url)
        }
    }
}
