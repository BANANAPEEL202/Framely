import AVFoundation
import Foundation

enum MetadataLoader {
    static func load(url: URL) async -> VideoMetadata {
        var meta = VideoMetadata()
        meta.fileType = url.pathExtension.uppercased()
        if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64 {
            meta.fileSizeBytes = size
        }

        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            meta.duration = duration.seconds
            if let track = try await asset.loadTracks(withMediaType: .video).first {
                let (size, fps, descriptions) = try await track.load(.naturalSize, .nominalFrameRate, .formatDescriptions)
                let transform = try await track.load(.preferredTransform)
                let rect = CGRect(origin: .zero, size: size).applying(transform)
                meta.width = Int(abs(rect.width).rounded())
                meta.height = Int(abs(rect.height).rounded())
                meta.fps = Double(fps)
                if let desc = descriptions.first {
                    let codec = CMFormatDescriptionGetMediaSubType(desc)
                    meta.videoCodec = fourCCString(codec)
                }
            }
            if meta.duration > 0 {
                meta.bitrate = Int64(Double(meta.fileSizeBytes) * 8 / meta.duration)
            }
        } catch {
            // AVFoundation can't read some containers (mkv, webm) — fall back to ffprobe.
            if let probed = await probeWithFFprobe(url: url) {
                meta = probed
                meta.fileType = url.pathExtension.uppercased()
                if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64 {
                    meta.fileSizeBytes = size
                    if meta.duration > 0 { meta.bitrate = Int64(Double(size) * 8 / meta.duration) }
                }
            }
        }
        return meta
    }

    private static func fourCCString(_ code: FourCharCode) -> String {
        let bytes = [
            UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF),
        ]
        let raw = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "?"
        switch raw {
        case "avc1", "h264": return "H.264"
        case "hvc1", "hev1": return "H.265"
        case "ap4h", "apch", "apcn", "apcs", "apco": return "ProRes"
        default: return raw
        }
    }

    private static func probeWithFFprobe(url: URL) async -> VideoMetadata? {
        guard let ffprobe = FFmpeg.probePath else { return nil }
        let args = [
            "-v", "quiet", "-print_format", "json",
            "-show_format", "-show_streams", url.path,
        ]
        guard let data = try? await FFmpeg.capture(tool: ffprobe, arguments: args),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        var meta = VideoMetadata()
        if let format = json["format"] as? [String: Any],
           let durStr = format["duration"] as? String, let dur = Double(durStr) {
            meta.duration = dur
        }
        let streams = json["streams"] as? [[String: Any]] ?? []
        if let video = streams.first(where: { $0["codec_type"] as? String == "video" }) {
            meta.width = video["width"] as? Int ?? 0
            meta.height = video["height"] as? Int ?? 0
            meta.videoCodec = (video["codec_name"] as? String ?? "?").uppercased()
            if let rate = video["avg_frame_rate"] as? String ?? video["r_frame_rate"] as? String {
                let parts = rate.split(separator: "/").compactMap { Double($0) }
                if parts.count == 2, parts[1] != 0 { meta.fps = parts[0] / parts[1] }
                else if parts.count == 1 { meta.fps = parts[0] }
            }
        }
        return meta.width > 0 || meta.duration > 0 ? meta : nil
    }
}
