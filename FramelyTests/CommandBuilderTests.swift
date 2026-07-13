import XCTest
@testable import Framely

final class CommandBuilderTests: XCTestCase {
    private func makeItem(
        codec: String = "H.264",
        quality: QualityPreset = .original,
        scale: ScalePreset = .original,
        fps: FPSPreset = .original,
        trimStart: Double = 0,
        trimEnd: Double = 10,
        duration: Double = 10,
        removeAudio: Bool = false,
        format: OutputFormat = .mp4
    ) -> VideoItem {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/source.mov"))
        item.metadata = VideoMetadata(
            fileType: "MOV", fileSizeBytes: 10_000_000, duration: duration, fps: 30,
            width: 1920, height: 1080, videoCodec: codec, bitrate: 8_000_000)
        item.settings.quality = quality
        item.settings.scale = scale
        item.settings.fps = fps
        item.settings.trimStart = trimStart
        item.settings.trimEnd = trimEnd
        item.settings.removeAudio = removeAudio
        item.settings.format = format
        return item
    }

    // MARK: canRemux

    func test_canRemux_trueForUntouchedCompatibleCodec() {
        let item = makeItem(codec: "H.264")
        XCTAssertTrue(CommandBuilder.canRemux(item))
    }

    func test_canRemux_falseWhenQualityChanged() {
        let item = makeItem(codec: "H.264", quality: .medium)
        XCTAssertFalse(CommandBuilder.canRemux(item))
    }

    func test_canRemux_falseWhenTrimmed() {
        let item = makeItem(codec: "H.264", trimStart: 1, trimEnd: 9, duration: 10)
        XCTAssertFalse(CommandBuilder.canRemux(item))
    }

    func test_canRemux_falseForIncompatibleCodec() {
        let item = makeItem(codec: "VP9")
        XCTAssertFalse(CommandBuilder.canRemux(item))
    }

    func test_canRemux_falseWhenScaleChanged() {
        let item = makeItem(codec: "H.264", scale: .p720)
        XCTAssertFalse(CommandBuilder.canRemux(item))
    }

    // MARK: videoJob — mp4/mov/mkv

    func test_videoJob_remuxUsesStreamCopy() {
        let item = makeItem(codec: "H.264")
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(["-c:v", "copy"].joinedPairIn(args))
    }

    func test_videoJob_nonRemuxUsesVideoToolbox() {
        let item = makeItem(codec: "H.264", quality: .medium)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(args.contains("h264_videotoolbox"))
        XCTAssertTrue(args.contains("-q:v"))
    }

    func test_videoJob_removeAudioAddsNoAudioFlag() {
        let item = makeItem(codec: "H.264", quality: .medium, removeAudio: true)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(args.contains("-an"))
        XCTAssertFalse(args.contains("-c:a"))
    }

    func test_videoJob_keepAudioAddsAAC() {
        let item = makeItem(codec: "H.264", quality: .medium, removeAudio: false)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(args.contains("aac"))
    }

    func test_videoJob_mp4GetsFaststart() {
        let item = makeItem(codec: "H.264", quality: .medium, format: .mp4)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(args.contains("+faststart"))
    }

    func test_videoJob_movDoesNotGetFaststart() {
        let item = makeItem(codec: "H.264", quality: .medium, format: .mov)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mov"))
        XCTAssertFalse(args.contains("+faststart"))
    }

    func test_videoJob_h265RetagsToHvc1ForMp4() {
        let item = makeItem(codec: "H.265", format: .mp4)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(args.contains("hvc1"))
    }

    func test_videoJob_h265DoesNotRetagForMkv() {
        let item = makeItem(codec: "H.265", format: .mkv)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mkv"))
        XCTAssertFalse(args.contains("hvc1"))
    }

    func test_videoJob_trimAddsSeekAndDuration() {
        let item = makeItem(codec: "H.264", quality: .medium, trimStart: 2, trimEnd: 8, duration: 10)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(args.contains("-ss"))
        XCTAssertTrue(args.contains("-t"))
    }

    func test_videoJob_scaleAddsVideoFilter() {
        let item = makeItem(codec: "H.264", quality: .medium, scale: .p720)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertTrue(args.contains("-vf"))
        let vfIndex = args.firstIndex(of: "-vf")!
        XCTAssertTrue(args[vfIndex + 1].contains("scale=-2:720"))
    }

    // MARK: videoJob — webm/gif

    func test_videoJob_webmUsesVP9() {
        let item = makeItem(codec: "H.264", format: .webm)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.webm"))
        XCTAssertTrue(args.contains("libvpx-vp9"))
    }

    func test_videoJob_gifSkipsCodecArgs() {
        let item = makeItem(codec: "H.264", format: .gif)
        let args = CommandBuilder.videoJob(for: item, output: URL(fileURLWithPath: "/tmp/out.gif"))
        XCTAssertFalse(args.contains("-c:v"))
        XCTAssertEqual(args.last, "/tmp/out.gif")
    }

    // MARK: audioJob

    func test_audioJob_mp3() {
        let item = makeItem()
        let args = CommandBuilder.audioJob(for: item, format: .mp3, output: URL(fileURLWithPath: "/tmp/out.mp3"))
        XCTAssertTrue(args.contains("libmp3lame"))
        XCTAssertTrue(args.contains("-vn"))
    }

    func test_audioJob_wavUsesPCM() {
        let item = makeItem()
        let args = CommandBuilder.audioJob(for: item, format: .wav, output: URL(fileURLWithPath: "/tmp/out.wav"))
        XCTAssertTrue(args.contains("pcm_s16le"))
    }

    // MARK: outputURL

    func test_outputURL_defaultNameUsesSourceNameAndSuffix() {
        let url = CommandBuilder.outputURL(
            for: URL(fileURLWithPath: "/tmp/clip.mov"), suffix: "processed", ext: "mp4")
        XCTAssertEqual(url.lastPathComponent, "clip_processed.mp4")
    }

    func test_outputURL_customNameOverridesDefault() {
        let url = CommandBuilder.outputURL(
            for: URL(fileURLWithPath: "/tmp/clip.mov"), suffix: "processed", ext: "mp4",
            customName: "my export")
        XCTAssertEqual(url.lastPathComponent, "my export.mp4")
    }

    func test_outputURL_avoidsCollidingWithExistingFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("clip.mov")
        let existing = dir.appendingPathComponent("clip_processed.mp4")
        FileManager.default.createFile(atPath: existing.path, contents: nil)

        let url = CommandBuilder.outputURL(for: source, suffix: "processed", ext: "mp4")
        XCTAssertEqual(url.lastPathComponent, "clip_processed 2.mp4")
    }
}

private extension Array where Element == String {
    /// True when `pair` appears as two consecutive elements in `self`.
    func joinedPairIn(_ haystack: [String]) -> Bool {
        guard count == 2 else { return false }
        return zip(haystack, haystack.dropFirst()).contains { $0 == self[0] && $1 == self[1] }
    }
}
