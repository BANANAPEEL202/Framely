import AppKit
import Foundation
import Observation

/// Sidebar entry: an editable loaded video or a completed-export record.
enum SidebarEntry: Identifiable {
    case video(VideoItem)
    case task(TaskRecord)

    var id: String {
        switch self {
        case .video(let item): return "video-\(item.id)"
        case .task(let record): return "task-\(record.id)"
        }
    }

    var date: Date {
        switch self {
        case .video(let item): return item.addedAt
        case .task(let record): return record.date
        }
    }
}

@Observable @MainActor
final class AppModel {
    var items: [VideoItem] = []
    var records: [TaskRecord] = []
    var selectedID: VideoItem.ID?

    var selectedItem: VideoItem? {
        items.first { $0.id == selectedID }
    }

    /// Loaded videos and finished tasks merged, newest first.
    var sidebarEntries: [SidebarEntry] {
        (items.map(SidebarEntry.video) + records.map(SidebarEntry.task))
            .sorted { $0.date > $1.date }
    }

    static let allowedExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "webm", "avi", "flv", "wmv", "mpg", "mpeg", "ts", "gif",
    ]

    func addVideos(urls: [URL]) {
        for url in urls where Self.allowedExtensions.contains(url.pathExtension.lowercased()) {
            guard !items.contains(where: { $0.url == url }) else { continue }
            let item = VideoItem(url: url)
            items.insert(item, at: 0)
            selectedID = item.id
            Task {
                let meta = await MetadataLoader.load(url: url)
                item.metadata = meta
                item.settings.trimEnd = meta.duration
                item.state = .idle
                item.poster = await ThumbnailLoader.poster(url: url, duration: meta.duration)
            }
        }
    }

    func remove(_ item: VideoItem) {
        item.runningProcess?.terminate()
        items.removeAll { $0.id == item.id }
        if selectedID == item.id {
            selectedID = items.first?.id
        }
    }

    func removeRecord(_ record: TaskRecord) {
        records.removeAll { $0.id == record.id }
    }

    func reveal(_ record: TaskRecord) {
        NSWorkspace.shared.activateFileViewerSelecting([record.output])
    }

    func cancel(_ item: VideoItem) {
        item.runningProcess?.terminate()
    }

    func process(_ item: VideoItem) {
        let output = CommandBuilder.outputURL(
            for: item.url, suffix: "processed", ext: item.settings.format.rawValue,
            customName: item.settings.outputName)
        let args = CommandBuilder.videoJob(for: item, output: output)
        runJob(item, arguments: args, output: output)
    }

    func extractAudio(_ item: VideoItem, format: AudioFormat) {
        let output = CommandBuilder.outputURL(
            for: item.url, suffix: "audio", ext: format.rawValue,
            customName: item.settings.outputName.isEmpty
                ? "" : item.settings.outputName + "_audio")
        let args = CommandBuilder.audioJob(for: item, format: format, output: output)
        runJob(item, arguments: args, output: output)
    }

    private func runJob(_ item: VideoItem, arguments: [String], output: URL) {
        if case .running = item.state { return }
        item.state = .running(ExportProgress())
        Task {
            do {
                try await FFmpeg.run(
                    arguments: arguments,
                    expectedDuration: item.trimmedDuration,
                    onStart: { item.runningProcess = $0 },
                    onProgress: { item.state = .running($0) }
                )
                item.runningProcess = nil
                let size = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int64) ?? 0
                let sizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
                records.insert(
                    TaskRecord(output: output, sizeText: sizeText, date: Date(), poster: item.poster),
                    at: 0)
                Notifier.shared.jobDone(
                    sourceName: item.displayName, output: output, sizeText: sizeText)
                remove(item)
            } catch FFmpegError.cancelled {
                item.runningProcess = nil
                item.state = .idle
                try? FileManager.default.removeItem(at: output)
            } catch {
                item.runningProcess = nil
                item.state = .failed(message: error.localizedDescription)
                try? FileManager.default.removeItem(at: output)
                Notifier.shared.jobFailed(
                    sourceName: item.displayName, message: error.localizedDescription)
            }
        }
    }
}
