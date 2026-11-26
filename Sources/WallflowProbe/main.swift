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
    guard let path = args.first(where: { !$0.hasPrefix("--") }) else { return }
    let file = URL(fileURLWithPath: path).standardizedFileURL
    let chosen = args.contains("--all") ? targets : Array(targets.suffix(1))
    for t in chosen {
        do { try await setter.set(file, on: t); print("set OK:", t) }
        catch { print("set FAILED:", t, error.localizedDescription) }
    }
}

await probe()
