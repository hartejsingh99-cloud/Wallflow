import Foundation

/// Which desktops (by Space uuid) show a live wallpaper.
public struct LiveDesktops: Codable, Equatable, Sendable {
    public private(set) var spaces: Set<String> = []

    public init() {}

    public func contains(_ space: String) -> Bool { spaces.contains(space) }

    public mutating func toggle(_ space: String) {
        if spaces.contains(space) { spaces.remove(space) } else { spaces.insert(space) }
    }
}

/// What a live desktop plays.
public enum LiveItem: Hashable, Sendable {
    /// A looping, muted video file.
    case video(URL)
    /// A still image with a slow pan and zoom.
    case panZoom(URL)

    public var file: URL {
        switch self {
        case .video(let url), .panZoom(let url): url
        }
    }
}

public enum PlaybackPolicy {
    /// A live wallpaper plays only when someone can see it and power allows.
    public static func shouldPlay(onActiveSpace: Bool, visible: Bool, lowPower: Bool,
                                  onBattery: Bool, pauseOnBattery: Bool) -> Bool {
        onActiveSpace && visible && !lowPower && !(onBattery && pauseOnBattery)
    }
}
