import AppKit
import IOKit.ps
import os

/// Keeps one LiveWindow per live desktop, pinned to its Space, and plays only the visible ones.
@MainActor
public final class LiveController {
    private let setter: SystemDesktopSetter
    public let source: LiveSource
    private let pinner = SpacePinner()
    private var windows: [String: LiveWindow] = [:] // by Space uuid
    private var observers: [NSObjectProtocol] = []
    private var powerTimer: Timer?
    private let log = Logger(subsystem: "dev.wallflow.Wallflow", category: "live")

    public var pauseOnBattery = true { didSet { updatePlayback() } }
    public private(set) var lastError: String?
    public var canPin: Bool { pinner != nil }

    public init(setter: SystemDesktopSetter, source: LiveSource) {
        self.setter = setter
        self.source = source
        let ws = NSWorkspace.shared.notificationCenter
        let nc = NotificationCenter.default
        let update: @Sendable (Notification) -> Void = { [weak self] _ in Task { @MainActor in self?.updatePlayback() } }
        observers += [
            ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: update),
            ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: update),
            ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: update),
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main, using: update),
            nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main, using: update),
        ]
        // Battery ↔ charger has no simple notification; a 30 s check is cheap.
        powerTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updatePlayback() }
        }
    }

    public var liveItems: [String: LiveItem] { windows.mapValues(\.item) }

    // MARK: Desktops

    /// Creates windows for desktops that turned live, closes ones that stopped being live or
    /// whose desktop/screen is gone. Existing windows keep their item.
    public func reconcile(live: LiveDesktops) async {
        let targets = setter.targets().filter { $0.spaceUUID.map(live.contains) ?? false }
        let wanted = Set(targets.compactMap(\.spaceUUID))
        for (space, window) in windows where !wanted.contains(space) {
            window.close()
            windows[space] = nil
        }
        let missing = targets.filter { windows[$0.spaceUUID!] == nil }
        if !missing.isEmpty { await assign(missing) }
        for target in targets {
            if let window = windows[target.spaceUUID!], let screen = screen(target.displayID) { window.fit(to: screen) }
        }
        Posters.prune(keeping: Set(await posterFiles()))
        updatePlayback()
    }

    /// New items for every live desktop (rotation / Next).
    public func refreshAll(live: LiveDesktops) async {
        let targets = setter.targets().filter { $0.spaceUUID.map(live.contains) ?? false }
        await assign(targets)
        Posters.prune(keeping: Set(await posterFiles()))
        updatePlayback()
    }

    private func assign(_ targets: [DesktopTarget]) async {
        lastError = nil
        let avoiding = Set(windows.values.map(\.item.file))
        let widest = targets.map(\.pixelWidth).max() ?? 1920
        let (items, error) = await source.pick(count: targets.count, minWidth: min(widest, 2560), avoiding: avoiding)
        if let error { lastError = error.localizedDescription }
        for (target, item) in zip(targets, items) {
            guard let space = target.spaceUUID, let managed = target.managedSpaceID,
                  let screen = screen(target.displayID) else { continue }
            if let window = windows[space] {
                window.show(item)
            } else {
                let window = LiveWindow(screen: screen, item: item, spaceUUID: space)
                // Invisible until pinned, so it never flashes on the current desktop.
                window.alphaValue = 0
                window.orderFrontRegardless()
                let pinned = pinner?.pin(window, to: managed) ?? false
                if !pinned { log.error("pin failed for space \(space, privacy: .public)") }
                window.alphaValue = 1
                windows[space] = window
            }
            do {
                try await setter.set(try await Posters.poster(for: item), on: target)
            } catch {
                log.error("poster failed: \(error.localizedDescription, privacy: .public)")
            }
            log.info("live \(target.description, privacy: .public) -> \(item.file.lastPathComponent, privacy: .public)")
        }
        if items.isEmpty, !targets.isEmpty {
            lastError = lastError ?? "No videos or wallpapers yet — add videos to ~/Movies/Wallflow"
        }
    }

    private func posterFiles() async -> [URL] {
        var files: [URL] = []
        for item in windows.values.map(\.item) {
            if case .video = item, let url = try? await Posters.poster(for: item) { files.append(url) }
        }
        return files
    }

    private func screen(_ id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
    }

    // MARK: Playback

    public static var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return false }
        return type == kIOPMBatteryPowerKey
    }

    public func updatePlayback() {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let battery = Self.onBattery
        for window in windows.values {
            let play = PlaybackPolicy.shouldPlay(onActiveSpace: window.isOnActiveSpace,
                                                 visible: window.occlusionState.contains(.visible),
                                                 lowPower: lowPower, onBattery: battery,
                                                 pauseOnBattery: pauseOnBattery)
            if play != window.isPlaying {
                log.info("\(play ? "play" : "pause", privacy: .public) space \(window.spaceUUID.prefix(8), privacy: .public) active=\(window.isOnActiveSpace) visible=\(window.occlusionState.contains(.visible)) lowPower=\(lowPower) battery=\(battery)")
            }
            if play { window.play() } else { window.pause() }
        }
    }

    public var playingCount: Int { windows.values.filter(\.isPlaying).count }
}
