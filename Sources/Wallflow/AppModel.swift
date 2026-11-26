import AppKit
import ServiceManagement
import WallflowCore

@MainActor
final class AppModel: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published private(set) var categories: CategorySelection
    @Published var intervalHours: Int { didSet { defaults.set(intervalHours, forKey: "intervalHours") } }
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "enabled") } }
    @Published private(set) var lastRotation: Date? { didSet { defaults.set(lastRotation, forKey: "lastRotation") } }
    @Published private(set) var lastResult = "Not run yet"
    @Published private(set) var lastError: String?
    @Published private(set) var isRotating = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var live: LiveDesktops
    @Published private(set) var currentSpace: String?
    @Published private(set) var hasPexelsKey = false
    @Published var pauseOnBattery: Bool {
        didSet { defaults.set(pauseOnBattery, forKey: "pauseOnBattery"); liveController.pauseOnBattery = pauseOnBattery }
    }

    static let intervals = [1, 3, 6, 12, 24]

    private let setter = SystemDesktopSetter()
    private lazy var rotator = Rotator(client: WallhavenClient(), store: ImageStore(), setter: setter,
                                       categories: { [unowned self] in self.categories },
                                       isLive: { [unowned self] in $0.spaceUUID.map(self.live.contains) ?? false })
    private lazy var liveController = LiveController(setter: setter, source: LiveSource(pexels: Keychain.pexelsKey().map {
        PexelsClient(apiKey: $0)
    }))
    private var timer: Timer?

    init() {
        defaults.register(defaults: ["intervalHours": 3, "enabled": true, "pauseOnBattery": true])
        live = (defaults.data(forKey: "liveDesktops")).flatMap { try? JSONDecoder().decode(LiveDesktops.self, from: $0) }
            ?? LiveDesktops()
        pauseOnBattery = defaults.bool(forKey: "pauseOnBattery")
        if let data = defaults.data(forKey: "categories"),
           let saved = try? JSONDecoder().decode(CategorySelection.self, from: data) {
            categories = saved
        } else {
            categories = CategorySelection(general: true, anime: true, people: false)
        }
        intervalHours = defaults.integer(forKey: "intervalHours")
        enabled = defaults.bool(forKey: "enabled")
        lastRotation = defaults.object(forKey: "lastRotation") as? Date
        if !setter.supportsAllSpaces {
            lastError = "Per-desktop API unavailable — only the visible desktop of each screen changes"
        }
        setUpLoginItemOnFirstRun()
        hasPexelsKey = Keychain.pexelsKey() != nil
        liveController.pauseOnBattery = pauseOnBattery
        refreshCurrentSpace()
        // A one-minute check (instead of one long timer) survives sleep and interval changes.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.rotateIfDue(); self?.fillMissing() }
        }
        // New desktop or screen plugged in → give it its own image straight away.
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshCurrentSpace(); self?.fillMissing() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                await self.liveController.reconcile(live: self.live)
                self.fillMissing()
            }
        })
        Task {
            await liveController.reconcile(live: live)
            rotateIfDue()
        }
    }

    private var observers: [NSObjectProtocol] = []

    func fillMissing() {
        guard enabled, !isRotating, lastRotation != nil else { return }
        isRotating = true
        Task {
            defer { isRotating = false }
            // Let a just-created Space / just-attached display settle before reading topology.
            try? await Task.sleep(for: .seconds(2))
            if let count = try? await rotator.fillMissing(), count > 0 {
                lastResult = count == 1 ? "1 new desktop filled" : "\(count) new desktops filled"
            }
        }
    }

    func isOn(_ category: WallflowCore.Category) -> Bool { categories.isOn(category) }

    func toggle(_ category: WallflowCore.Category) {
        var next = categories
        if next.set(category, !next.isOn(category)) {
            categories = next
            defaults.set(try? JSONEncoder().encode(next), forKey: "categories")
        } else {
            NSSound.beep() // the last category can't be switched off
        }
    }

    var statusLine: String {
        if isRotating { return "Fetching new wallpapers…" }
        if let lastError { return "⚠︎ \(lastError)" }
        guard let lastRotation else { return lastResult }
        return "\(lastResult) · \(lastRotation.formatted(date: .omitted, time: .shortened))"
    }

    func rotateIfDue() {
        guard enabled, !isRotating else { return }
        if let lastRotation, Date().timeIntervalSince(lastRotation) < Double(intervalHours) * 3600 { return }
        rotateNow()
    }

    func rotateNow() {
        guard !isRotating else { return }
        isRotating = true
        Task {
            defer { isRotating = false }
            do {
                let count = try await rotator.rotate()
                lastResult = count == 1 ? "1 desktop changed" : "\(count) desktops changed"
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            if !live.spaces.isEmpty {
                await liveController.refreshAll(live: live)
                lastError = lastError ?? liveController.lastError
            }
            // Count failed attempts too, so a network outage retries next interval, not every minute.
            lastRotation = Date()
        }
    }

    // MARK: Live wallpapers

    /// The desktop the user is looking at, on the screen with the menu bar they clicked.
    private func refreshCurrentSpace() {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let id = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        currentSpace = id.flatMap { setter.currentSpaceUUID(displayID: $0) }
    }

    var canGoLive: Bool { currentSpace != nil && liveController.canPin }
    var isCurrentDesktopLive: Bool { currentSpace.map(live.contains) ?? false }

    func toggleCurrentDesktopLive() {
        refreshCurrentSpace()
        guard let space = currentSpace else { return }
        var next = live
        next.toggle(space)
        live = next
        defaults.set(try? JSONEncoder().encode(next), forKey: "liveDesktops")
        isRotating = true
        Task {
            defer { isRotating = false }
            await liveController.reconcile(live: next)
            lastError = liveController.lastError
            lastResult = next.spaces.isEmpty ? "No live desktops" : "\(next.spaces.count) live desktop\(next.spaces.count == 1 ? "" : "s")"
            // A desktop that stopped being live still shows its poster: give it a real wallpaper.
            if !next.contains(space) { _ = try? await rotator.fillMissing() }
        }
    }

    func setPexelsKey() {
        let alert = NSAlert()
        alert.messageText = "Pexels API Key"
        alert.informativeText = "Get a free key at pexels.com/api. Leave empty to stop using Pexels. "
            + "Stored in your Keychain."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = Keychain.pexelsKey() ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.setPexelsKey(key.isEmpty ? nil : key)
        hasPexelsKey = !key.isEmpty
        liveController.source.pexels = key.isEmpty ? nil : PexelsClient(apiKey: key)
    }

    func openVideosFolder() {
        let dir = LiveSource.defaultVideoDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    // MARK: Launch at login

    private func setUpLoginItemOnFirstRun() {
        if !defaults.bool(forKey: "loginItemConfigured") {
            defaults.set(true, forKey: "loginItemConfigured")
            try? SMAppService.mainApp.register()
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            lastError = "Login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openFolder() {
        let dir = ImageStore.defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }
}
