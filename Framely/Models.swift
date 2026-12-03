import CoreGraphics
import Foundation

/// "-84%"/"+12%" style label comparing a new byte count to the original.
/// Rounds to the nearest whole percent; nil when there's no original to compare against.
func sizeChangeText(from originalBytes: Int64, to newBytes: Int64) -> String? {
    guard originalBytes > 0 else { return nil }
    let delta = (Double(newBytes) - Double(originalBytes)) / Double(originalBytes) * 100
    let rounded = Int(delta.rounded())
    if rounded == 0 { return "±0%" }
    return rounded > 0 ? "+\(rounded)%" : "\(rounded)%"
}

struct VideoMetadata: Sendable {
    var fileType: String = "—"
    var fileSizeBytes: Int64 = 0
    var duration: Double = 0
    var fps: Double = 0
    var width: Int = 0
    var height: Int = 0
    var videoCodec: String = "—"
    var bitrate: Int64 = 0

    var fileSizeText: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
    /// "1080p" style label (common video-profile convention) instead of raw
    /// width×height. Uses the shorter side so portrait clips label the same
    /// way landscape ones do (e.g. a 1080×1920 phone video reads "1080p").
    var resolutionText: String {
        guard width > 0, height > 0 else { return "—" }
        return "\(min(width, height))p"
    }
    var durationText: String {
        Self.timecode(duration)
    }
    var fpsText: String {
        fps > 0 ? String(format: "%.6g fps", fps) : "—"
    }
    var bitrateText: String {
        bitrate > 0 ? String(format: "%.2f Mbps", Double(bitrate) / 1_000_000) : "—"
    }

    static func timecode(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let frac = Int(((seconds - Double(total)) * 10).rounded())
        return h > 0
            ? String(format: "%d:%02d:%02d.%d", h, m, s, frac)
            : String(format: "%d:%02d.%d", m, s, frac)
    }
}

enum OutputFormat: String, CaseIterable, Identifiable, Codable {
    case mp4, mov, mkv, webm, gif
    var id: String { rawValue }

    /// Rough size multiplier vs. H.264 (mp4/mov/mkv) at the same settings —
    /// used only for the size estimate, not the actual encode.
    var sizeMultiplier: Double {
        switch self {
        case .mp4, .mov, .mkv: return 1.0
        case .webm: return 0.85   // VP9 is modestly more efficient than H.264
        case .gif: return 3.0     // palette-based, no real inter-frame compression
        }
    }
}

enum QualityPreset: String, CaseIterable, Identifiable, Codable {
    case original = "Original"
    case high = "High"
    case medium = "Medium"
    case low = "Low"
    case targetSize = "Target size"
    var id: String { rawValue }

    /// Short pill label.
    var display: String {
        switch self {
        case .original: return "Orig"
        case .high: return "High"
        case .medium: return "Med"
        case .low: return "Low"
        case .targetSize: return "Size"
        }
    }

    /// CRF for libx264; CommandBuilder shifts it for VP9.
    var crf: Int? {
        switch self {
        case .original: return nil
        case .high: return 18
        case .medium: return 23
        case .low: return 30
        case .targetSize: return nil
        }
    }
    /// VideoToolbox constant-quality value (1–100).
    var vtQuality: Int {
        switch self {
        case .original: return 80
        case .high: return 68
        case .medium: return 52
        case .low: return 36
        case .targetSize: return 52
        }
    }

    /// Rough bits-per-pixel-per-frame used for the size estimate.
    var bitsPerPixel: Double? {
        switch self {
        case .original: return nil
        case .high: return 0.12
        case .medium: return 0.06
        case .low: return 0.025
        case .targetSize: return nil
        }
    }
}

enum ScalePreset: String, CaseIterable, Identifiable, Codable {
    case original = "Original"
    case p1080 = "1080p"
    case p720 = "720p"
    case p480 = "480p"
    var id: String { rawValue }

    var maxHeight: Int? {
        switch self {
        case .original: return nil
        case .p1080: return 1080
        case .p720: return 720
        case .p480: return 480
        }
    }
}

enum FPSPreset: String, CaseIterable, Identifiable, Codable {
    case original = "Original"
    case f24 = "24"
    case f30 = "30"
    case f60 = "60"
    var id: String { rawValue }
    var value: Double? { Double(rawValue) }
}

enum AudioFormat: String, CaseIterable, Identifiable, Codable {
    case mp3, m4a, wav
    var id: String { rawValue }
}

struct OperationSettings: Codable, Equatable {
    var format: OutputFormat = .mp4
    var quality: QualityPreset = .original
    var targetSizeMB: Double = 25
    var scale: ScalePreset = .original
    var fps: FPSPreset = .original
    var removeAudio: Bool = false
    var trimStart: Double = 0
    var trimEnd: Double = 0   // set to duration when metadata loads
    var outputName: String = ""   // without extension; empty = "<source>_compressed"

    /// Copies the settings a batch shares across all its clips (format,
    /// quality, resolution, frame rate, audio) — leaving trim and output
    /// name alone, since those belong to each clip.
    mutating func adoptShared(from other: OperationSettings) {
        format = other.format
        quality = other.quality
        targetSizeMB = other.targetSizeMB
        scale = other.scale
        fps = other.fps
        removeAudio = other.removeAudio
    }
}

struct ExportProgress: Equatable, Sendable {
    var fraction: Double = 0
    /// Encoding speed as a multiple of realtime (ffmpeg's `speed=`).
    var speed: Double?
    var etaSeconds: Double?

    var detailText: String? {
        var parts: [String] = []
        if let speed { parts.append(String(format: "%.1f× realtime", speed)) }
        if let etaSeconds, etaSeconds.isFinite {
            let s = Int(etaSeconds.rounded())
            parts.append(s >= 60 ? "~\(s / 60)m \(s % 60)s left" : "~\(s)s left")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum JobState: Equatable {
    case idle
    case loadingMetadata
    /// Part of a batch export, waiting for the clip ahead of it to finish.
    case queued
    /// The user stopped the export (or took it out of the queue). Editable
    /// and exportable again, like idle — just labelled so it's clear why.
    case cancelled
    case running(ExportProgress)
    case failed(message: String)
}

/// A completed export, kept in the sidebar as history.
struct TaskRecord: Identifiable {
    let id = UUID()
    let output: URL
    let sizeText: String
    let date: Date
    let poster: CGImage?
    /// Resolution/fps of the actual output file (probed after encode; may
    /// differ from the source when resolution/fps were changed).
    let resolutionText: String
    let fpsText: String
    /// "-84%"/"+12%" vs. the original file size, nil when there's nothing to compare.
    let sizeChangeText: String?
}

@Observable
final class VideoItem: Identifiable {
    let id = UUID()
    let url: URL
    var addedAt = Date()
    var metadata = VideoMetadata()
    var settings = OperationSettings()
    var state: JobState = .loadingMetadata
    var runningProcess: Process?
    var poster: CGImage?

    init(url: URL) {
        self.url = url
    }

    var displayName: String { url.lastPathComponent }

    /// Added to the source name for exports (single and batch alike).
    static let defaultSuffix = "_compressed"

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    var isQueued: Bool { state == .queued }

    /// Set when the user cancels a running export. ffmpeg traps the stop
    /// signal and exits with an ordinary error code, so the exit alone
    /// can't tell a cancel from a real failure.
    var cancelRequested = false

    /// Loaded and not busy: can be exported.
    var isReady: Bool { state == .idle || state == .cancelled }

    /// Running or waiting its turn — either way it can't be edited.
    var isBusy: Bool { isRunning || isQueued }

    var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    var trimmedDuration: Double {
        max(0, settings.trimEnd - settings.trimStart)
    }

    var isTrimmed: Bool {
        settings.trimStart > 0.05 || settings.trimEnd < metadata.duration - 0.05
    }

    /// Estimated output size in bytes for the current settings, nil when unknowable.
    var estimatedOutputBytes: Int64? {
        let dur = trimmedDuration
        guard dur > 0, metadata.width > 0 else { return nil }
        let formatMultiplier = settings.format.sizeMultiplier

        switch settings.quality {
        case .targetSize:
            return Int64(settings.targetSizeMB * 1_000_000)
        case .original:
            guard metadata.duration > 0 else { return nil }
            // Same per-pixel, per-frame bitrate as the source, scaled by how
            // much smaller/slower the output actually is — otherwise
            // changing Resolution/Frame rate had no visible effect here.
            var w = metadata.width, h = metadata.height
            if let maxH = settings.scale.maxHeight, h > maxH {
                w = w * maxH / h
                h = maxH
            }
            let pixelRatio = Double(w * h) / Double(metadata.width * metadata.height)
            let sourceFps = max(metadata.fps, 1)
            let outputFps = settings.fps.value ?? sourceFps
            let fpsRatio = outputFps / sourceFps
            let durationRatio = dur / metadata.duration
            return Int64(
                Double(metadata.fileSizeBytes) * durationRatio * pixelRatio * fpsRatio * formatMultiplier)
        default:
            guard let bpp = settings.quality.bitsPerPixel else { return nil }
            var w = metadata.width, h = metadata.height
            if let maxH = settings.scale.maxHeight, h > maxH {
                w = w * maxH / h
                h = maxH
            }
            let fps = settings.fps.value ?? max(metadata.fps, 1)
            let videoBits = Double(w * h) * fps * bpp * dur * formatMultiplier
            let audioBits = settings.removeAudio ? 0 : 128_000.0 * dur
            return Int64((videoBits + audioBits) / 8)
        }
    }
}
