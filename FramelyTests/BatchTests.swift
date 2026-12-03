import XCTest
@testable import Framely

@MainActor
final class BatchTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        Persistence.directoryOverride = tempDir
    }

    override func tearDown() async throws {
        Persistence.directoryOverride = nil
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func url(_ name: String) -> URL {
        URL(fileURLWithPath: "/tmp/framely-batch-test/\(name)")
    }

    // MARK: OperationSettings.adoptShared

    func test_adoptShared_copiesSharedSettingsButKeepsTrimAndName() {
        var source = OperationSettings()
        source.format = .webm
        source.quality = .low
        source.scale = .p720
        source.fps = .f30
        source.removeAudio = true
        source.targetSizeMB = 10
        source.trimStart = 5
        source.trimEnd = 9
        source.outputName = "source"

        var target = OperationSettings()
        target.trimStart = 1
        target.trimEnd = 2
        target.outputName = "target"
        target.adoptShared(from: source)

        XCTAssertEqual(target.format, .webm)
        XCTAssertEqual(target.quality, .low)
        XCTAssertEqual(target.scale, .p720)
        XCTAssertEqual(target.fps, .f30)
        XCTAssertTrue(target.removeAudio)
        XCTAssertEqual(target.targetSizeMB, 10)
        XCTAssertEqual(target.trimStart, 1)
        XCTAssertEqual(target.trimEnd, 2)
        XCTAssertEqual(target.outputName, "target")
    }

    // MARK: Opening the editor

    func test_addingOneVideoOpensThePlainEditor() {
        let model = AppModel()
        model.addVideos(urls: [url("a.mp4")])
        XCTAssertNotNil(model.editingID)
        XCTAssertFalse(model.isBatch)
    }

    func test_addingSeveralVideosOpensOneBatchInDropOrder() {
        let model = AppModel()
        model.addVideos(urls: [url("a.mp4"), url("b.mov"), url("c.mkv")])
        XCTAssertTrue(model.isBatch)
        XCTAssertEqual(model.batchItems.map(\.displayName), ["a.mp4", "b.mov", "c.mkv"])
        XCTAssertEqual(model.editingItem?.displayName, "a.mp4")
    }

    func test_addingWhileEditorOpenJoinsTheBatch() {
        let model = AppModel()
        model.addVideos(urls: [url("a.mp4")])
        model.editingItem?.settings.quality = .low
        model.addVideos(urls: [url("b.mp4")])
        XCTAssertEqual(model.batchItems.map(\.displayName), ["a.mp4", "b.mp4"])
        // The newcomer picks up what was already chosen in the editor.
        XCTAssertEqual(model.batchItems[1].settings.quality, .low)
    }

    func test_shareSettingsPushesToTheRestOfTheBatch() {
        let model = AppModel()
        model.addVideos(urls: [url("a.mp4"), url("b.mp4")])
        let current = model.editingItem!
        current.settings.scale = .p480
        model.shareSettings(from: current)
        XCTAssertTrue(model.batchItems.allSatisfy { $0.settings.scale == .p480 })
    }

    func test_removingDownToOneClipLeavesBatchMode() {
        let model = AppModel()
        model.addVideos(urls: [url("a.mp4"), url("b.mp4")])
        model.remove(model.batchItems[0])
        XCTAssertFalse(model.isBatch)
        XCTAssertEqual(model.editingItem?.displayName, "b.mp4")
    }

    func test_closeEditorClearsTheBatch() {
        let model = AppModel()
        model.addVideos(urls: [url("a.mp4"), url("b.mp4")])
        model.closeEditor()
        XCTAssertNil(model.editingID)
        XCTAssertTrue(model.batchIDs.isEmpty)
    }

    // MARK: Exporting

    func test_exportBatchQueuesReadyClipsWithSuffixedNames() {
        let model = AppModel()
        let limit = AppModel.maxParallelExports
        // One more ready clip than can run at once, plus an unreadable one.
        let names = (0...limit).map { "clip\($0).mp4" } + ["bad.mp4"]
        model.addVideos(urls: names.map(url))
        let clips = model.batchItems
        clips.forEach { $0.state = .idle }
        clips.last!.state = .failed(message: "unreadable")
        model.batchSuffix = "_small"
        model.exportBatch()

        XCTAssertNil(model.editingID)
        XCTAssertEqual(clips[0].settings.outputName, "clip0_small")
        // Up to the limit start right away; the rest wait their turn.
        XCTAssertTrue(clips[0..<limit].allSatisfy(\.isRunning))
        XCTAssertEqual(clips[limit].state, .queued)
        // The unreadable clip is left out of the export.
        XCTAssertTrue(clips.last!.isFailed)
    }

    func test_extractAudioBatchQueuesEveryReadyClip() {
        let model = AppModel()
        let limit = AppModel.maxParallelExports
        model.addVideos(urls: (0...limit).map { url("clip\($0).mov") })
        let clips = model.batchItems
        clips.forEach { $0.state = .idle }
        model.batchSuffix = "_compressed"
        model.extractAudioBatch(format: .mp3)

        XCTAssertNil(model.editingID)
        XCTAssertEqual(clips[0].settings.outputName, "clip0_compressed")
        XCTAssertTrue(clips[0..<limit].allSatisfy(\.isRunning))
        XCTAssertEqual(clips[limit].state, .queued)
    }

    func test_openBatchOpensSelectedVideosSkippingBusyAndFailed() {
        let model = AppModel()
        model.addVideos(urls: [url("a.mp4")])
        model.addVideos(urls: [url("b.mp4")])
        model.addVideos(urls: [url("c.mp4")])
        model.addVideos(urls: [url("d.mp4")])
        model.closeEditor()
        let byName = Dictionary(uniqueKeysWithValues: model.items.map { ($0.displayName, $0) })
        byName["c.mp4"]!.state = .queued
        byName["d.mp4"]!.state = .failed(message: "unreadable")

        model.openBatch(["a.mp4", "b.mp4", "c.mp4", "d.mp4"].map { byName[$0]! })

        XCTAssertEqual(model.batchItems.map(\.displayName), ["a.mp4", "b.mp4"])
        XCTAssertEqual(model.editingItem?.displayName, "a.mp4")
    }

    func test_cancellingAQueuedClipMarksItCancelled() {
        let item = VideoItem(url: url("a.mp4"))
        item.state = .queued
        let model = AppModel()
        model.items.append(item)
        model.cancel(item)
        XCTAssertEqual(item.state, .cancelled)
        XCTAssertTrue(item.isReady)
    }

    func test_cancellingARunningExportShowsCancelledNotFailed() async throws {
        // A real ffmpeg run on a long synthetic input, stopped mid-way.
        // ffmpeg traps the stop signal and exits with an error code, which
        // must still read as a cancel.
        let model = AppModel()
        let item = VideoItem(url: url("a.mp4"))
        model.items.append(item)
        item.metadata.duration = 60
        item.settings.trimEnd = 60
        item.state = .idle
        let output = tempDir.appendingPathComponent("out.mp4")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        model.runTestJob(item, arguments: [
            "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30", "-t", "60",
            "-c:v", "h264_videotoolbox", output.path,
        ], output: output)

        // Wait until ffmpeg has actually started, then cancel.
        for _ in 0..<100 where item.runningProcess == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(300))
        model.cancel(item)
        for _ in 0..<250 where item.isRunning {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertEqual(item.state, .cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }
}
