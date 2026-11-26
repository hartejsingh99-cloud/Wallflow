import AppKit
import WallflowCore

// Manual probe: lists every wallpaper target and, with an image path argument,
// sets it on the LAST target (usually a Space that is not on screen).
//   swift run wallflow-probe [image.jpg] [--all]
@MainActor
func probe() async {
    _ = NSApplication.shared
    let setter = SystemDesktopSetter()
    print("private per-Space API:", setter.supportsAllSpaces ? "available" : "UNAVAILABLE (fallback)")
    let targets = setter.targets()
    for (i, t) in targets.enumerated() { print("  [\(i)] \(t)  filter=\(t.filter.atleast) \(t.filter.ratios)") }
    let args = CommandLine.arguments.dropFirst()
    if let i = args.firstIndex(of: "--live-test"), let video = args.dropFirst(i - args.startIndex + 1).first {
        // Plays a video in a desktop-level window on the current Space for 2 s, then pauses.
        let window = LiveWindow(screen: NSScreen.main!, item: .video(URL(fileURLWithPath: video)), spaceUUID: "probe")
        window.orderFrontRegardless()
        window.play()
        try? await Task.sleep(for: .seconds(2))
        let t1 = window.playbackSeconds ?? -1
        window.pause()
        try? await Task.sleep(for: .seconds(1))
        let t2 = window.playbackSeconds ?? -1
        print(String(format: "after 2s playing: %.2fs  after 1s paused: %.2fs  → %@", t1, t2,
                     (t1 > 1 && abs(t2 - t1) < 0.05) ? "PLAY/PAUSE OK" : "FAILED"))
        window.close()
        return
    }
    guard let path = args.first(where: { !$0.hasPrefix("--") }) else { return }
    let file = URL(fileURLWithPath: path).standardizedFileURL
    let chosen = args.contains("--all") ? targets : Array(targets.suffix(1))
    for t in chosen {
        do { try await setter.set(file, on: t); print("set OK:", t) }
        catch { print("set FAILED:", t, error.localizedDescription) }
    }
}

await probe()
