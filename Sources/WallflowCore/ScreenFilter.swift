import Foundation

/// Wallhaven size filter matched to one screen, so images are never upscaled or badly cropped.
public struct ScreenFilter: Hashable, Sendable {
    public let atleast: String
    public let ratios: String

    public init(atleast: String, ratios: String) {
        self.atleast = atleast
        self.ratios = ratios
    }

    /// Minimum size: the screen's pixel size, scaled down (keeping aspect) so neither side
    /// exceeds 2560 — demanding full 5K/6K would leave almost nothing to choose from.
    public static func forPixels(width: Int, height: Int) -> ScreenFilter {
        let w = Double(max(width, 1)), h = Double(max(height, 1))
        let scale = min(1, 2560 / max(w, h))
        let minW = Int((w * scale).rounded()), minH = Int((h * scale).rounded())
        let aspect = w / h
        let ratios: String
        switch aspect {
        case ..<1.0: ratios = "9x16,10x16"
        case ..<1.7: ratios = "16x10,16x9"
        case ..<2.0: ratios = "16x9"
        default: ratios = "21x9,32x9"
        }
        return ScreenFilter(atleast: "\(minW)x\(minH)", ratios: ratios)
    }
}
