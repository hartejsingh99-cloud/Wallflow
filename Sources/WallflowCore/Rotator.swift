import Foundation

/// One rotation: fetch candidates per screen size, give every desktop its own image, set them.
@MainActor
public final class Rotator {
    let client: WallhavenClient
    let store: ImageStore
    let setter: DesktopSetting
    let categories: () -> CategorySelection
    /// Live desktops are owned by the live-wallpaper engine; still rotation never touches them.
    let isLive: (DesktopTarget) -> Bool
    /// Extra random pages fetched when page 1 lacks enough unseen images (≤45 req/min allowed).
    let maxPagesPerFilter = 3

    public init(client: WallhavenClient, store: ImageStore, setter: DesktopSetting,
                categories: @escaping () -> CategorySelection,
                isLive: @escaping (DesktopTarget) -> Bool = { _ in false }) {
        self.isLive = isLive
        self.client = client
        self.store = store
        self.setter = setter
        self.categories = categories
    }

    /// Each target gets an image no other target got this round, preferring ones never shown.
    /// When fresh images run out it reuses shown ones, then duplicates, so no desktop is left
    /// unchanged while its screen size has any candidate at all.
    public static func assign(targets: [DesktopTarget], candidates: [ScreenFilter: [WallhavenImage]],
                              used: Set<String>) -> [DesktopTarget: WallhavenImage] {
        var taken: Set<String> = []
        var result: [DesktopTarget: WallhavenImage] = [:]
        for target in targets {
            let pool = candidates[target.filter] ?? []
            guard let pick = pool.first(where: { !used.contains($0.id) && !taken.contains($0.id) })
                ?? pool.first(where: { !taken.contains($0.id) })
                ?? pool.first else { continue }
            taken.insert(pick.id)
            result[target] = pick
        }
        return result
    }

    /// Returns how many desktops changed. Throws only when none did.
    @discardableResult
    public func rotate() async throws -> Int {
        try await rotate(setter.targets().filter { !isLive($0) })
    }

    /// Gives an image to desktops not showing one of their own — new Spaces, a newly connected
    /// screen. A desktop counts as missing when it shows a non-Wallflow image, or the same image
    /// as an earlier desktop (macOS seeds a new Space with its parent's wallpaper).
    /// Cheap to call often: no network when nothing is missing.
    @discardableResult
    public func fillMissing() async throws -> Int {
        let prefix = store.directory.standardizedFileURL.path + "/wallhaven-"
        var seen: Set<String> = []
        let missing = setter.targets().filter { target in
            if isLive(target) { return false }
            guard let path = setter.currentImage(on: target)?.standardizedFileURL.path,
                  path.hasPrefix(prefix) else { return true }
            return !seen.insert(path).inserted
        }
        return try await rotate(missing)
    }

    private func rotate(_ targets: [DesktopTarget]) async throws -> Int {
        guard !targets.isEmpty else { return 0 }
        let selection = categories()
        var candidates: [ScreenFilter: [WallhavenImage]] = [:]
        var firstError: Error?

        let needed = Dictionary(grouping: targets, by: \.filter).mapValues(\.count)
        for (filter, count) in needed {
            do {
                var pool: [WallhavenImage] = []
                let first = try await client.search(categories: selection, filter: filter, page: 1)
                pool += first.images
                var pages = Array(2...max(first.lastPage, 2)).shuffled().prefix(maxPagesPerFilter - 1)
                while pool.filter({ !store.used.contains($0.id) }).count < count, let page = pages.popFirst(),
                      page <= first.lastPage {
                    pool += try await client.search(categories: selection, filter: filter, page: page).images
                }
                // Shuffle so repeated rotations don't always start from the toplist's #1.
                candidates[filter] = pool.shuffled()
            } catch {
                firstError = firstError ?? error
            }
        }

        let plan = Self.assign(targets: targets, candidates: candidates, used: store.used)
        var changed = 0
        var files: Set<URL> = []
        var shown: [String] = []
        for target in targets {
            guard let image = plan[target] else { continue }
            do {
                let file = try await store.download(image)
                try await setter.set(file, on: target)
                files.insert(file)
                shown.append(image.id)
                changed += 1
            } catch {
                firstError = firstError ?? error
            }
        }
        try? store.markUsed(shown)
        try? store.prune(protecting: files)
        if changed == 0, let firstError { throw firstError }
        return changed
    }
}
