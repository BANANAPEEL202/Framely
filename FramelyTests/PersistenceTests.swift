import XCTest
@testable import Framely

final class PersistenceTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        // Redirect Persistence at a scratch directory for the duration of the
        // test so the suite never touches the real Application Support file.
        Persistence.directoryOverride = tempDir
    }

    override func tearDown() {
        Persistence.directoryOverride = nil
        try? FileManager.default.removeItem(at: tempDir)
        tempDir = nil
        super.tearDown()
    }

    func test_loadWithNoSavedFileReturnsEmpty() {
        let state = Persistence.load()
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertTrue(state.records.isEmpty)
    }

    func test_saveThenLoadRoundTripsAnItemThatStillExistsOnDisk() throws {
        let sourceDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sourceDir) }
        let sourceURL = sourceDir.appendingPathComponent("clip.mov")
        FileManager.default.createFile(atPath: sourceURL.path, contents: nil)

        let item = VideoItem(url: sourceURL)
        item.settings.outputName = "clip_out"
        item.settings.quality = .medium

        Persistence.save(items: [item], records: [])
        let state = Persistence.load()

        XCTAssertEqual(state.items.count, 1)
        XCTAssertEqual(state.items.first?.url, sourceURL)
        XCTAssertEqual(state.items.first?.settings.outputName, "clip_out")
        XCTAssertEqual(state.items.first?.settings.quality, .medium)
    }

    func test_loadSkipsItemsWhoseFileNoLongerExists() {
        let goneURL = FileManager.default.temporaryDirectory.appendingPathComponent("gone-\(UUID().uuidString).mov")
        let item = VideoItem(url: goneURL)

        Persistence.save(items: [item], records: [])
        let state = Persistence.load()

        XCTAssertTrue(state.items.isEmpty)
    }

    func test_runningItemsAreExcludedFromPersistence() throws {
        let sourceDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sourceDir) }
        let sourceURL = sourceDir.appendingPathComponent("clip.mov")
        FileManager.default.createFile(atPath: sourceURL.path, contents: nil)

        let item = VideoItem(url: sourceURL)
        item.state = .running(ExportProgress())

        Persistence.save(items: [item], records: [])
        let state = Persistence.load()

        XCTAssertTrue(state.items.isEmpty)
    }

    func test_saveThenLoadRoundTripsARecord() throws {
        let outputDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDir) }
        let outputURL = outputDir.appendingPathComponent("clip_processed.mp4")
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)

        let record = TaskRecord(
            output: outputURL, sizeText: "12 MB", date: Date(), poster: nil,
            resolutionText: "1080p", fpsText: "30 fps", sizeChangeText: "-40%")

        Persistence.save(items: [], records: [record])
        let state = Persistence.load()

        XCTAssertEqual(state.records.count, 1)
        XCTAssertEqual(state.records.first?.output, outputURL)
        XCTAssertEqual(state.records.first?.sizeChangeText, "-40%")
    }
}
