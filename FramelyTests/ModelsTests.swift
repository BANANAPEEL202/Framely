import XCTest
@testable import Framely

final class ModelsTests: XCTestCase {
    // MARK: sizeChangeText

    func test_sizeChangeText_reduction() {
        XCTAssertEqual(sizeChangeText(from: 100, to: 50), "-50%")
    }

    func test_sizeChangeText_increase() {
        XCTAssertEqual(sizeChangeText(from: 100, to: 150), "+50%")
    }

    func test_sizeChangeText_noChangeUsesPlusMinusZero() {
        XCTAssertEqual(sizeChangeText(from: 100, to: 100), "±0%")
    }

    func test_sizeChangeText_nilWhenNoOriginal() {
        XCTAssertNil(sizeChangeText(from: 0, to: 100))
    }

    // MARK: VideoMetadata

    func test_resolutionText_usesShorterSide() {
        var m = VideoMetadata()
        m.width = 1080
        m.height = 1920
        XCTAssertEqual(m.resolutionText, "1080p")
    }

    func test_resolutionText_placeholderWhenUnknown() {
        XCTAssertEqual(VideoMetadata().resolutionText, "—")
    }

    func test_timecode_underAnHourOmitsHours() {
        XCTAssertEqual(VideoMetadata.timecode(65.3), "1:05.3")
    }

    func test_timecode_overAnHourIncludesHours() {
        XCTAssertEqual(VideoMetadata.timecode(3661.0), "1:01:01.0")
    }

    // MARK: VideoItem

    func test_trimmedDuration_matchesStartAndEnd() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.settings.trimStart = 2
        item.settings.trimEnd = 7
        XCTAssertEqual(item.trimmedDuration, 5, accuracy: 0.001)
    }

    func test_trimmedDuration_neverNegative() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.settings.trimStart = 7
        item.settings.trimEnd = 2
        XCTAssertEqual(item.trimmedDuration, 0)
    }

    func test_isTrimmed_falseForFullRange() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.metadata.duration = 10
        item.settings.trimStart = 0
        item.settings.trimEnd = 10
        XCTAssertFalse(item.isTrimmed)
    }

    func test_isTrimmed_trueWhenStartTrimmed() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.metadata.duration = 10
        item.settings.trimStart = 1
        item.settings.trimEnd = 10
        XCTAssertTrue(item.isTrimmed)
    }

    func test_isFailed_trueOnlyInFailedState() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.state = .failed(message: "boom")
        XCTAssertTrue(item.isFailed)
        item.state = .idle
        XCTAssertFalse(item.isFailed)
    }

    func test_estimatedOutputBytes_targetSizeIgnoresEverythingElse() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.metadata = VideoMetadata(
            fileType: "MOV", fileSizeBytes: 999, duration: 10, fps: 30, width: 1920, height: 1080,
            videoCodec: "H.264", bitrate: 0)
        item.settings.trimEnd = 10
        item.settings.quality = .targetSize
        item.settings.targetSizeMB = 25
        XCTAssertEqual(item.estimatedOutputBytes, 25_000_000)
    }

    func test_estimatedOutputBytes_originalScalesWithHalvedResolution() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.metadata = VideoMetadata(
            fileType: "MOV", fileSizeBytes: 100_000_000, duration: 10, fps: 30,
            width: 1920, height: 1080, videoCodec: "H.264", bitrate: 0)
        item.settings.trimEnd = 10
        item.settings.quality = .original
        item.settings.scale = .original
        let fullRes = item.estimatedOutputBytes!

        item.settings.scale = .p480
        let scaledDown = item.estimatedOutputBytes!
        XCTAssertLessThan(scaledDown, fullRes)
    }

    func test_estimatedOutputBytes_nilWhenNoDuration() {
        let item = VideoItem(url: URL(fileURLWithPath: "/tmp/a.mov"))
        item.metadata.width = 1920
        item.metadata.height = 1080
        item.settings.trimStart = 0
        item.settings.trimEnd = 0
        XCTAssertNil(item.estimatedOutputBytes)
    }

    // MARK: OperationSettings Codable round-trip (persistence relies on this)

    func test_operationSettings_codableRoundTrip() throws {
        var settings = OperationSettings()
        settings.format = .webm
        settings.quality = .high
        settings.scale = .p720
        settings.fps = .f30
        settings.removeAudio = true
        settings.trimStart = 1.5
        settings.trimEnd = 9.5
        settings.outputName = "clip"

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(OperationSettings.self, from: data)

        XCTAssertEqual(decoded.format, .webm)
        XCTAssertEqual(decoded.quality, .high)
        XCTAssertEqual(decoded.scale, .p720)
        XCTAssertEqual(decoded.fps, .f30)
        XCTAssertTrue(decoded.removeAudio)
        XCTAssertEqual(decoded.trimStart, 1.5)
        XCTAssertEqual(decoded.trimEnd, 9.5)
        XCTAssertEqual(decoded.outputName, "clip")
    }
}
