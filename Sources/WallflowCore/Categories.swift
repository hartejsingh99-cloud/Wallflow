import Foundation

public enum Category: String, CaseIterable, Sendable {
    case general, anime, people

    public var title: String { rawValue.capitalized }
}

/// Which Wallhaven categories to fetch. At least one is always on.
public struct CategorySelection: Codable, Equatable, Sendable {
    public var general: Bool
    public var anime: Bool
    public var people: Bool

    public init(general: Bool = true, anime: Bool = true, people: Bool = false) {
        self.general = general
        self.anime = anime
        self.people = people
    }

    /// Wallhaven's `categories` parameter: one bit per category, general/anime/people.
    public var apiValue: String {
        [general, anime, people].map { $0 ? "1" : "0" }.joined()
    }

    public func isOn(_ category: Category) -> Bool {
        switch category {
        case .general: general
        case .anime: anime
        case .people: people
        }
    }

    /// Returns false (and changes nothing) when it would turn the last category off.
    @discardableResult
    public mutating func set(_ category: Category, _ on: Bool) -> Bool {
        var next = self
        switch category {
        case .general: next.general = on
        case .anime: next.anime = on
        case .people: next.people = on
        }
        guard next.general || next.anime || next.people else { return false }
        self = next
        return true
    }
}
