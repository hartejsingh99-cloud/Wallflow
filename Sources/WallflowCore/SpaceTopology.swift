import CoreGraphics
import Foundation

/// One wallpaper slot: a desktop (Space) on a display. `spaceUUID == nil` means the private
/// per-Space API is unavailable, so only the display's current Space can be set.
public struct DesktopTarget: Hashable, Sendable, CustomStringConvertible {
    public let displayID: CGDirectDisplayID
    public let spaceUUID: String?
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(displayID: CGDirectDisplayID, spaceUUID: String?, pixelWidth: Int, pixelHeight: Int) {
        self.displayID = displayID
        self.spaceUUID = spaceUUID
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    public var filter: ScreenFilter { .forPixels(width: pixelWidth, height: pixelHeight) }

    public var description: String {
        let space = spaceUUID.map { $0.isEmpty ? "primary" : String($0.prefix(8)) } ?? "current"
        return "display \(displayID) / space \(space) (\(pixelWidth)x\(pixelHeight))"
    }
}

public struct SpaceRef: Hashable, Sendable {
    public let displayID: CGDirectDisplayID
    public let uuid: String
}

public struct DisplayInfo: Hashable, Sendable {
    public let id: CGDirectDisplayID
    public let pixelWidth: Int
    public let pixelHeight: Int
}

public enum SpaceTopology {
    /// Decodes `CGSCopyManagedDisplaySpaces` output. Each group is a display ("Display Identifier"
    /// = its UUID) or, when "Displays have separate Spaces" is off, "Main" for all displays.
    /// Only ordinary desktops (type 0) are kept; fullscreen-app Spaces have no wallpaper.
    /// The primary desktop's uuid is the empty string, and is kept.
    public static func parse(groups: [[String: Any]], displayUUIDs: [CGDirectDisplayID: String]) -> [SpaceRef] {
        var result: [SpaceRef] = []
        for group in groups {
            guard let identifier = group["Display Identifier"] as? String,
                  let spaces = group["Spaces"] as? [[String: Any]] else { continue }
            let displays = displayUUIDs
                .filter { identifier == "Main" || $0.value.caseInsensitiveCompare(identifier) == .orderedSame }
                .keys.sorted()
            for space in spaces {
                guard (space["type"] as? NSNumber)?.intValue == 0, let uuid = space["uuid"] as? String else { continue }
                for display in displays {
                    let ref = SpaceRef(displayID: display, uuid: uuid)
                    if !result.contains(ref) { result.append(ref) }
                }
            }
        }
        return result
    }

    /// Every Space found becomes a target; a display with none gets one current-Space target.
    public static func targets(displays: [DisplayInfo], spaces: [SpaceRef]) -> [DesktopTarget] {
        displays.flatMap { display -> [DesktopTarget] in
            let own = spaces.filter { $0.displayID == display.id }
            if own.isEmpty {
                return [DesktopTarget(displayID: display.id, spaceUUID: nil,
                                      pixelWidth: display.pixelWidth, pixelHeight: display.pixelHeight)]
            }
            return own.map {
                DesktopTarget(displayID: display.id, spaceUUID: $0.uuid,
                              pixelWidth: display.pixelWidth, pixelHeight: display.pixelHeight)
            }
        }
    }
}
