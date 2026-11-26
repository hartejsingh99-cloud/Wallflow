import Foundation

/// Finds things to play: your own videos first, then a slow pan/zoom over downloaded stills.
public final class LiveSource: @unchecked Sendable {
    public let videoDirectory: URL
    public let stillsDirectory: URL

    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    public static var defaultVideoDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Wallflow")
    }

    public init(videoDirectory: URL = LiveSource.defaultVideoDirectory,
                stillsDirectory: URL = ImageStore.defaultDirectory) {
        self.videoDirectory = videoDirectory
        self.stillsDirectory = stillsDirectory
    }

    private func files(in dir: URL, where keep: (URL) -> Bool) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                 options: .skipsHiddenFiles)) ?? []
        return urls.filter(keep).map(\.standardizedFileURL)
    }

    /// Videos you put in ~/Movies/Wallflow (top level only).
    public func ownVideos() -> [URL] {
        files(in: videoDirectory) { Self.videoExtensions.contains($0.pathExtension.lowercased()) }
    }

    public func stills() -> [URL] {
        files(in: stillsDirectory) { $0.lastPathComponent.hasPrefix("wallhaven-") }
    }

    /// Picks `count` distinct items, videos before stills, avoiding what is playing now;
    /// falls back to reusing avoided items so no live desktop is left empty.
    public static func choose(count: Int, own: [URL], stills: [URL], avoiding: Set<URL>) -> [LiveItem] {
        let ordered = own.map(LiveItem.video) + stills.map(LiveItem.panZoom)
        var picked = ordered.filter { !avoiding.contains($0.file) }.prefix(count).map { $0 }
        if picked.count < count {
            let reuse = ordered.filter { item in !picked.contains(item) }
            picked += reuse.prefix(count - picked.count)
        }
        return Array(picked)
    }

    public func pick(count: Int, avoiding: Set<URL>) -> [LiveItem] {
        Self.choose(count: count, own: ownVideos().shuffled(), stills: stills().shuffled(), avoiding: avoiding)
    }
}
