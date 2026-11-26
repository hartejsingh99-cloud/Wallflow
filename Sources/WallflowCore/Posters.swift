import AppKit
import AVFoundation

/// Still frames of live items, used as the desktop's real macOS wallpaper so Mission Control
/// thumbnails and the moment before playback starts match what plays.
public enum Posters {
    public static var directory: URL {
        ImageStore.defaultDirectory.appendingPathComponent("Posters")
    }

    /// For pan/zoom the image itself is the poster; for video, a frame 1 s in, cached by file name.
    public static func poster(for item: LiveItem) async throws -> URL {
        guard case .video(let url) = item else { return item.file }
        let out = directory.appendingPathComponent("wallflow-poster-\(url.deletingPathExtension().lastPathComponent).jpg")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        let (image, _) = try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600))
        guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.9])
        else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try jpeg.write(to: out, options: .atomic)
        return out
    }

    /// Deletes posters no live desktop uses any more.
    public static func prune(keeping: Set<URL>) {
        let keep = Set(keeping.map(\.standardizedFileURL.path))
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where !keep.contains(file.standardizedFileURL.path) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
