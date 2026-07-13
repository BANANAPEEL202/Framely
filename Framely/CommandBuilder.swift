import Foundation

enum CommandBuilder {
    /// Arguments for the main processing job (everything after ffmpeg's global flags).
    static func videoJob(for item: VideoItem, output: URL) -> [String] {
        let s = item.settings
        var args: [String] = []

        // -ss before -i: fast, and frame-accurate when re-encoding. -t is relative to the seek point.
        if s.trimStart > 0.05 {
            args += ["-ss", String(format: "%.3f", s.trimStart)]
        }
        args += ["-i", item.url.path]
        if s.trimEnd < item.metadata.duration - 0.05 {
            args += ["-t", String(format: "%.3f", item.trimmedDuration)]
        }

        var filters: [String] = []
        if let maxH = s.scale.maxHeight, item.metadata.height > maxH {
            // -2 keeps aspect ratio with an even width (encoders require even dimensions).
            filters.append("scale=-2:\(maxH)")
        }
        if let fps = s.fps.value {
            filters.append("fps=\(fps)")
        }
        if !filters.isEmpty {
            args += ["-vf", filters.joined(separator: ",")]
        }

        switch s.format {
        case .gif:
            return args + [output.path]
        case .webm:
            args += ["-c:v", "libvpx-vp9", "-row-mt", "1", "-cpu-used", "3"]
            if case .targetSize = s.quality {
                args += ["-b:v", targetVideoBitrate(for: item)]
            } else {
                // VP9's CRF scale runs higher than x264's.
                args += ["-crf", String((s.quality.crf ?? 23) + 12), "-b:v", "0"]
            }
            args += s.removeAudio ? ["-an"] : ["-c:a", "libopus", "-b:a", "128k"]
        case .mp4, .mov, .mkv:
            // Remux fast path: container change only (no trim/filters/re-quality)
            // with an already-compatible codec — stream copy, no re-encode at all.
            if canRemux(item) {
                args += ["-c:v", "copy"]
                // MKV/WebM sources tag HEVC as hev1, which QuickTime/mp4 players
                // reject — retag to hvc1 when copying into an Apple container.
                if item.metadata.videoCodec == "H.265", s.format != .mkv {
                    args += ["-tag:v", "hvc1"]
                }
            } else {
                // Hardware encoder (VideoToolbox) — several times faster than libx264.
                args += ["-c:v", "h264_videotoolbox", "-pix_fmt", "yuv420p"]
                if case .targetSize = s.quality {
                    args += ["-b:v", targetVideoBitrate(for: item)]
                } else {
                    // Constant-quality mode (1–100, Apple Silicon).
                    args += ["-q:v", String(s.quality.vtQuality)]
                }
            }
            args += s.removeAudio ? ["-an"] : ["-c:a", "aac", "-b:a", "128k"]
            if s.format == .mp4 {
                args += ["-movflags", "+faststart"]
            }
        }
        return args + [output.path]
    }

    /// True when the job is a pure container change: original quality, no trim,
    /// no scale/fps filters, and a codec (H.264/H.265) every target container accepts.
    static func canRemux(_ item: VideoItem) -> Bool {
        let s = item.settings
        return s.quality == .original
            && s.scale == .original
            && s.fps == .original
            && !item.isTrimmed
            && ["H.264", "H.265"].contains(item.metadata.videoCodec)
    }

    /// Arguments for an audio-extraction job.
    static func audioJob(for item: VideoItem, format: AudioFormat, output: URL) -> [String] {
        let s = item.settings
        var args: [String] = []
        if s.trimStart > 0.05 {
            args += ["-ss", String(format: "%.3f", s.trimStart)]
        }
        args += ["-i", item.url.path]
        if s.trimEnd < item.metadata.duration - 0.05 {
            args += ["-t", String(format: "%.3f", item.trimmedDuration)]
        }
        args += ["-vn"]
        switch format {
        case .mp3: args += ["-c:a", "libmp3lame", "-q:a", "2"]
        case .m4a: args += ["-c:a", "aac", "-b:a", "192k"]
        case .wav: args += ["-c:a", "pcm_s16le"]
        }
        return args + [output.path]
    }

    /// kbps string for target-size mode: total budget minus audio, floored at 100k.
    private static func targetVideoBitrate(for item: VideoItem) -> String {
        let dur = max(item.trimmedDuration, 0.1)
        let totalKbps = item.settings.targetSizeMB * 8_000 / dur
        let audioKbps: Double = item.settings.removeAudio ? 0 : 128
        let videoKbps = max(totalKbps - audioKbps, 100)
        return "\(Int(videoKbps))k"
    }

    /// Output URL next to the source. Uses `customName` when given (sans extension),
    /// else name_suffix.ext; appends " 2", " 3", … to avoid overwriting.
    static func outputURL(for source: URL, suffix: String, ext: String, customName: String = "") -> URL {
        let dir = source.deletingLastPathComponent()
        let trimmed = customName.trimmingCharacters(in: .whitespaces)
        let base = trimmed.isEmpty
            ? source.deletingPathExtension().lastPathComponent + "_" + suffix
            : trimmed
        var candidate = dir.appendingPathComponent(base).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return candidate
    }
}
