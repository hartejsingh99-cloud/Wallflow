import AppKit
import Darwin

/// Puts a window on exactly one Space. AppKit can only show a window on the current Space or on
/// all of them; these private CoreGraphics calls (looked up at runtime) move it to a chosen one.
@MainActor
public final class SpacePinner {
    private typealias Connection = @convention(c) () -> Int32
    private typealias AddRemove = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias SpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private let connection: Connection
    private let add: AddRemove
    private let remove: AddRemove
    private let spacesForWindows: SpacesForWindows

    public init?() {
        guard let cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let conn = dlsym(cg, "_CGSDefaultConnection"),
              let add = dlsym(cg, "CGSAddWindowsToSpaces"),
              let remove = dlsym(cg, "CGSRemoveWindowsFromSpaces"),
              let spaces = dlsym(cg, "CGSCopySpacesForWindows") else { return nil }
        connection = unsafeBitCast(conn, to: Connection.self)
        self.add = unsafeBitCast(add, to: AddRemove.self)
        self.remove = unsafeBitCast(remove, to: AddRemove.self)
        spacesForWindows = unsafeBitCast(spaces, to: SpacesForWindows.self)
    }

    /// Space ids the window is on (mask 7 = current, other and user Spaces).
    public func spaces(of window: NSWindow) -> [UInt64] {
        let ids = [NSNumber(value: window.windowNumber)] as CFArray
        let result = spacesForWindows(connection(), 7, ids)?.takeRetainedValue() as? [NSNumber] ?? []
        return result.map(\.uint64Value)
    }

    /// Moves the window off every Space it is on and onto `space`. Returns whether it stuck.
    @discardableResult
    public func pin(_ window: NSWindow, to space: UInt64) -> Bool {
        let ids = [NSNumber(value: window.windowNumber)] as CFArray
        let current = spaces(of: window)
        if !current.isEmpty { remove(connection(), ids, current.map { NSNumber(value: $0) } as CFArray) }
        add(connection(), ids, [NSNumber(value: space)] as CFArray)
        return spaces(of: window) == [space]
    }
}
