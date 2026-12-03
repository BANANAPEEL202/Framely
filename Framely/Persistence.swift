import Foundation

/// On-disk snapshot of the Recent list, so it survives an app quit. A
/// running export can't be resumed, so in-flight items are simply excluded
/// (matching prior behavior, where quitting mid-export already lost the job).
private struct PersistedItem: Codable {
    var url: URL
    var addedAt: Date
    var settings: OperationSettings
}

private struct PersistedRecord: Codable {
    var output: URL
    var sizeText: String
    var date: Date
    var resolutionText: String
    var fpsText: String
    var sizeChangeText: String?
}

private struct PersistedState: Codable {
    var items: [PersistedItem] = []
    var records: [PersistedRecord] = []
}

enum Persistence {
    /// Set only by tests, to redirect reads/writes away from the real
    /// Application Support directory so running the test suite can't
    /// clobber a developer's actual saved Recent list.
    static var directoryOverride: URL?

    private static var fileURL: URL {
        let dir = directoryOverride ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Framely", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("recent.json")
    }

    /// True inside the unit-test host. Async work a test started (metadata
    /// loads that persist when they finish) can outlive the test's override,
    /// so saving to the real file is refused outright while tests run.
    private static let isRunningTests = NSClassFromString("XCTestCase") != nil

    static func save(items: [VideoItem], records: [TaskRecord]) {
        if directoryOverride == nil, isRunningTests { return }
        let state = PersistedState(
            items: items
                .filter { !$0.isRunning }
                .map { PersistedItem(url: $0.url, addedAt: $0.addedAt, settings: $0.settings) },
            records: records.map {
                PersistedRecord(
                    output: $0.output, sizeText: $0.sizeText, date: $0.date,
                    resolutionText: $0.resolutionText, fpsText: $0.fpsText,
                    sizeChangeText: $0.sizeChangeText)
            })
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    /// Restored videos/tasks, skipping any whose backing file no longer
    /// exists on disk (moved/deleted since the last launch).
    static func load() -> (items: [(url: URL, addedAt: Date, settings: OperationSettings)],
                           records: [(output: URL, sizeText: String, date: Date,
                                      resolutionText: String, fpsText: String, sizeChangeText: String?)]) {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data)
        else { return ([], []) }

        let items = state.items
            .filter { FileManager.default.fileExists(atPath: $0.url.path) }
            .map { (url: $0.url, addedAt: $0.addedAt, settings: $0.settings) }
        let records = state.records
            .filter { FileManager.default.fileExists(atPath: $0.output.path) }
            .map {
                (output: $0.output, sizeText: $0.sizeText, date: $0.date,
                 resolutionText: $0.resolutionText, fpsText: $0.fpsText, sizeChangeText: $0.sizeChangeText)
            }
        return (items, records)
    }
}
