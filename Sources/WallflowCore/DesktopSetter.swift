import AppKit
import CoreGraphics
import Darwin

public protocol DesktopSetting: AnyObject {
    @MainActor func targets() -> [DesktopTarget]
    @MainActor func set(_ file: URL, on target: DesktopTarget) async throws
    /// True when wallpapers can be set on Spaces that are not on screen.
    @MainActor var supportsAllSpaces: Bool { get }
    /// The image file a target currently shows, if it is a plain image file.
    @MainActor func currentImage(on target: DesktopTarget) -> URL?
}

public enum SetterError: Error, LocalizedError {
    case unconfirmed(DesktopTarget)
    case displayGone(DesktopTarget)

    public var errorDescription: String? {
        switch self {
        case .unconfirmed(let t): "macOS did not accept the wallpaper for \(t)"
        case .displayGone(let t): "Display disconnected: \(t)"
        }
    }
}

/// Sets wallpapers per display and per Space.
///
/// macOS has no public API for a Space that is not on screen. These private functions,
/// looked up at runtime, read and write any Space's wallpaper without switching to it:
/// `CGSCopyManagedDisplaySpaces` (CoreGraphics) lists Spaces per display;
/// `DesktopPictureSetDisplayForSpace` / `DesktopPictureCopyDisplayForSpace` (HIServices)
/// write and read one Space's picture. If any symbol is missing, every display falls back
/// to the public `NSWorkspace.setDesktopImageURL`, which only affects its current Space.
@MainActor
public final class SystemDesktopSetter: DesktopSetting {
    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopyPicture = @convention(c) (UInt32, Int32, CFString) -> Unmanaged<CFDictionary>?
    private typealias SetPicture = @convention(c) (UInt32, CFDictionary, Int32, Int32, CFString) -> Void

    private struct Private {
        let connection: DefaultConnection
        let copySpaces: CopySpaces
        let copyPicture: CopyPicture
        let setPicture: SetPicture
    }

    private let api: Private?

    public init() {
        api = Self.loadPrivateAPI()
    }

    public var supportsAllSpaces: Bool { api != nil }

    private static func loadPrivateAPI() -> Private? {
        guard let cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let hi = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY),
              let conn = dlsym(cg, "_CGSDefaultConnection"),
              let spaces = dlsym(cg, "CGSCopyManagedDisplaySpaces"),
              let copy = dlsym(hi, "DesktopPictureCopyDisplayForSpace"),
              let set = dlsym(hi, "DesktopPictureSetDisplayForSpace") else { return nil }
        // The handles stay open for the life of the process; the function pointers depend on them.
        return Private(connection: unsafeBitCast(conn, to: DefaultConnection.self),
                       copySpaces: unsafeBitCast(spaces, to: CopySpaces.self),
                       copyPicture: unsafeBitCast(copy, to: CopyPicture.self),
                       setPicture: unsafeBitCast(set, to: SetPicture.self))
    }

    public static func displays() -> [DisplayInfo] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let scale = screen.backingScaleFactor
            return DisplayInfo(id: number.uint32Value,
                               pixelWidth: Int(screen.frame.width * scale),
                               pixelHeight: Int(screen.frame.height * scale))
        }
    }

    private func spaceGroups() -> [[String: Any]]? {
        guard let api else { return nil }
        return api.copySpaces(api.connection())?.takeRetainedValue() as? [[String: Any]]
    }

    private static func displayUUIDs(_ displays: [DisplayInfo]) -> [CGDirectDisplayID: String] {
        var uuids: [CGDirectDisplayID: String] = [:]
        for d in displays {
            if let uuid = CGDisplayCreateUUIDFromDisplayID(d.id)?.takeRetainedValue() {
                uuids[d.id] = CFUUIDCreateString(nil, uuid) as String
            }
        }
        return uuids
    }

    public func targets() -> [DesktopTarget] {
        let displays = Self.displays()
        var spaces: [SpaceRef] = []
        if let groups = spaceGroups() {
            spaces = SpaceTopology.parse(groups: groups, displayUUIDs: Self.displayUUIDs(displays))
        }
        return SpaceTopology.targets(displays: displays, spaces: spaces)
    }

    /// The uuid of the Space a display is showing now (nil without the private API).
    public func currentSpaceUUID(displayID: CGDirectDisplayID) -> String? {
        guard let groups = spaceGroups() else { return nil }
        return SpaceTopology.currentSpaces(groups: groups, displayUUIDs: Self.displayUUIDs(Self.displays()))[displayID]
    }

    public func currentImage(on target: DesktopTarget) -> URL? {
        if let space = target.spaceUUID, let api {
            guard let config = api.copyPicture(target.displayID, 0, space as CFString)?.takeRetainedValue() as? [String: Any],
                  let path = config["ImageFilePath"] as? String, !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path.hasPrefix("/") ? path : "/" + path).standardizedFileURL
        }
        guard let screen = screen(for: target) else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL
    }

    private func screen(for target: DesktopTarget) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == target.displayID
        }
    }

    public func set(_ file: URL, on target: DesktopTarget) async throws {
        guard let space = target.spaceUUID, let api else {
            guard let screen = screen(for: target) else { throw SetterError.displayGone(target) }
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen,
                                                      options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                                                                .allowClipping: true])
            return
        }
        let config = Self.configuration(for: file)
        api.setPicture(target.displayID, config as CFDictionary, 0, 0, space as CFString)
        // The write is asynchronous inside WallpaperAgent; poll the read-back for up to ~1s.
        for _ in 0..<20 {
            if let actual = api.copyPicture(target.displayID, 0, space as CFString)?.takeRetainedValue() as? [String: Any],
               let path = actual["ImageFilePath"] as? String,
               URL(fileURLWithPath: path.hasPrefix("/") ? path : "/" + path).standardizedFileURL == file.standardizedFileURL {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw SetterError.unconfirmed(target)
    }

    /// macOS 27's sandboxed WallpaperAgent resolves relative paths inside its own container,
    /// so it needs absolute paths; through macOS 26 the setter mangled absolute home paths and
    /// wanted them root-relative (leading "/" dropped).
    nonisolated static let usesAbsolutePaths = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))

    nonisolated static func configuration(for file: URL, absolutePaths: Bool = usesAbsolutePaths) -> [String: Any] {
        let path = file.standardizedFileURL.path
        return ["ImageFilePath": absolutePaths ? path : String(path.dropFirst()),
                "Placement": "Crop",
                "BackgroundColor": [0.0, 0.0, 0.0]]
    }
}
