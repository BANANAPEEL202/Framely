import AVFoundation
import CoreGraphics

enum ThumbnailLoader {
    /// Single early frame for the library row.
    static func poster(url: URL, duration: Double) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 120, height: 80)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        let t = min(max(duration * 0.1, 0), max(duration - 0.1, 0))
        let time = CMTime(seconds: t, preferredTimescale: 600)
        return try? await generator.image(at: time).image
    }
}
