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
    /// Video currently open in the editor overlay (nil = home screen).
    var editingID: VideoItem.ID?

    var editingItem: VideoItem? {
        items.first { $0.id == editingID }
    }

    /// Loaded videos and finished tasks merged, newest first.
    var sidebarEntries: [SidebarEntry] {
        (items.map(SidebarEntry.video) + records.map(SidebarEntry.task))
            .sorted { $0.date > $1.date }
    }

    static let allowedExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "webm", "avi", "flv", "wmv", "mpg", "mpeg", "ts", "gif",
    ]

    init() {
        restore()
    }

    /// Reload the Recent list saved on the last quit — completed exports and
    /// any videos that were added but not yet processed. Files that moved or
    /// were deleted since then are silently dropped.
    private func restore() {
        let saved = Persistence.load()

        for entry in saved.items {
            let item = VideoItem(url: entry.url)
            item.addedAt = entry.addedAt
            item.settings = entry.settings
            items.append(item)
            Task {
                let meta = await MetadataLoader.load(url: entry.url)
                item.metadata = meta
                if item.settings.trimEnd <= 0 { item.settings.trimEnd = meta.duration }
                item.state = (meta.duration > 0 || meta.width > 0)
                    ? .idle
                    : .failed(message: "Couldn't read this file — it may be corrupt or not a video.")
                item.poster = await ThumbnailLoader.poster(url: entry.url, duration: meta.duration)
            }
        }

        for entry in saved.records {
            let record = TaskRecord(
                output: entry.output, sizeText: entry.sizeText, date: entry.date, poster: nil,
                resolutionText: entry.resolutionText, fpsText: entry.fpsText,
                sizeChangeText: entry.sizeChangeText)
            records.append(record)
            let id = record.id
            Task {
                guard let poster = await ThumbnailLoader.poster(url: entry.output, duration: 0),
                      let idx = records.firstIndex(where: { $0.id == id })
                else { return }
                let r = records[idx]
                records[idx] = TaskRecord(
                    output: r.output, sizeText: r.sizeText, date: r.date, poster: poster,
                    resolutionText: r.resolutionText, fpsText: r.fpsText, sizeChangeText: r.sizeChangeText)
            }
        }
    }

    private func persist() {
        Persistence.save(items: items, records: records)
    }

    func addVideos(urls: [URL]) {
        for url in urls where Self.allowedExtensions.contains(url.pathExtension.lowercased()) {
            // Already loaded: reopen its editor instead of silently ignoring the drop.
            if let existing = items.first(where: { $0.url == url }) {
                if !existing.isRunning { editingID = existing.id }
                continue
            }
            let item = VideoItem(url: url)
            // Prefill with the real default name (not just a placeholder) so
            // editing it starts from the actual name instead of a blank field.
            item.settings.outputName = url.deletingPathExtension().lastPathComponent + "_processed"
            items.insert(item, at: 0)
            editingID = item.id   // dropping a video opens the editor
            Task {
                let meta = await MetadataLoader.load(url: url)
                item.metadata = meta
                item.settings.trimEnd = meta.duration
                // Neither AVFoundation nor ffprobe could read it — surface that
                // instead of leaving a normal-looking row whose export would fail.
                item.state = (meta.duration > 0 || meta.width > 0)
                    ? .idle
                    : .failed(message: "Couldn't read this file — it may be corrupt or not a video.")
                item.poster = await ThumbnailLoader.poster(url: url, duration: meta.duration)
                self.persist()
            }
        }
        persist()
    }

    func remove(_ item: VideoItem) {
        item.runningProcess?.terminate()
        items.removeAll { $0.id == item.id }
        if editingID == item.id {
            editingID = nil
        }
        persist()
    }

    func removeRecord(_ record: TaskRecord) {
        records.removeAll { $0.id == record.id }
        persist()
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
        // 6a IA: exporting closes the editor; the job runs as a row in the home list.
        if editingID == item.id {
            editingID = nil
        }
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
                // Probe the actual output (not the source) — scale/fps changes mean
                // they can differ from what was requested.
                let outputMeta = await MetadataLoader.load(url: output)
                let sizePct = sizeChangeText(from: item.metadata.fileSizeBytes, to: size)
                records.insert(
                    TaskRecord(
                        output: output, sizeText: sizeText, date: Date(), poster: item.poster,
                        resolutionText: outputMeta.resolutionText, fpsText: outputMeta.fpsText,
                        sizeChangeText: sizePct),
                    at: 0)
                Notifier.shared.jobDone(
                    sourceName: item.displayName, output: output, sizeText: sizeText)
                remove(item)
            } catch FFmpegError.cancelled {
                item.runningProcess = nil
                item.state = .idle
                try? FileManager.default.removeItem(at: output)
                persist()
            } catch {
                item.runningProcess = nil
                item.state = .failed(message: error.localizedDescription)
                try? FileManager.default.removeItem(at: output)
                Notifier.shared.jobFailed(
                    sourceName: item.displayName, message: error.localizedDescription)
                persist()
            }
        }
    }
}
