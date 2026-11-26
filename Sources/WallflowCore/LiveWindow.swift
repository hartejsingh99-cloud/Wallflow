import AppKit
import AVFoundation
import QuartzCore

/// A borderless window drawn at desktop level (above the desktop picture, below icons and
/// every app window) that plays one live item. It never takes clicks or keyboard focus.
@MainActor
public final class LiveWindow: NSWindow {
    public private(set) var item: LiveItem
    public let spaceUUID: String
    public private(set) var isPlaying = false

    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private let host = CALayer()

    public init(screen: NSScreen, item: LiveItem, spaceUUID: String) {
        self.item = item
        self.spaceUUID = spaceUUID
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        // Not canJoinAllSpaces: SpacePinner puts it on its one Space.
        collectionBehavior = [.stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hasShadow = false
        backgroundColor = .black
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer = host
        host.backgroundColor = NSColor.black.cgColor
        contentView = view
        load(item)
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func fit(to screen: NSScreen) {
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        host.sublayers?.forEach { $0.frame = host.bounds }
    }

    public func show(_ next: LiveItem) {
        guard next != item else { return }
        item = next
        let wasPlaying = isPlaying
        load(next)
        if wasPlaying { play() }
    }

    private func load(_ item: LiveItem) {
        player?.pause()
        looper = nil
        player = nil
        host.sublayers?.forEach { $0.removeFromSuperlayer() }
        isPlaying = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch item {
        case .video(let url):
            let queue = AVQueuePlayer()
            queue.isMuted = true
            // A wallpaper must never keep the display awake.
            queue.preventsDisplaySleepDuringVideoPlayback = false
            queue.allowsExternalPlayback = false
            looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
            let layer = AVPlayerLayer(player: queue)
            layer.videoGravity = .resizeAspectFill
            layer.frame = host.bounds
            host.addSublayer(layer)
            player = queue
        case .panZoom(let url):
            let layer = CALayer()
            layer.frame = host.bounds
            layer.contentsGravity = .resizeAspectFill
            layer.contents = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            layer.speed = 0 // paused until play()
            layer.add(Self.panZoomAnimation(), forKey: "panZoom")
            host.addSublayer(layer)
        }
        CATransaction.commit()
    }

    /// 60 s drift: zoom 1.0→1.12 while sliding diagonally, then back. Subtle enough to work behind.
    static func panZoomAnimation() -> CAAnimation {
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1.0
        scale.toValue = 1.12
        let move = CABasicAnimation(keyPath: "transform.translation")
        move.fromValue = NSValue(size: .zero)
        move.toValue = NSValue(size: NSSize(width: -40, height: 25))
        let group = CAAnimationGroup()
        group.animations = [scale, move]
        group.duration = 60
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.isRemovedOnCompletion = false
        return group
    }

    /// Seconds into the current loop (video only) — lets a probe confirm playback moves.
    public var playbackSeconds: Double? { player.map { $0.currentTime().seconds } }

    public func play() {
        guard !isPlaying else { return }
        isPlaying = true
        if let player {
            player.play()
        } else if let layer = host.sublayers?.first {
            // Resume a Core Animation layer from where it was paused.
            let paused = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - paused
        }
    }

    public func pause() {
        guard isPlaying else { return }
        isPlaying = false
        if let player {
            player.pause()
        } else if let layer = host.sublayers?.first {
            layer.timeOffset = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
        }
    }

    public override func close() {
        player?.pause()
        looper = nil
        player = nil
        super.close()
    }
}
