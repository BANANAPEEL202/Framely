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

    /// Clips open together in the editor, in clip-strip order. Empty means
    /// the plain one-video editor; with two or more, the export settings
    /// apply to all of them and Export runs them as a batch.
    var batchIDs: [VideoItem.ID] = []
    /// Added to each clip's own name when a batch exports. Empty keeps the
    /// original names (outputURL numbers any clash instead of overwriting).
    var batchSuffix = VideoItem.defaultSuffix

    var batchItems: [VideoItem] {
        batchIDs.compactMap { id in items.first { $0.id == id } }
    }

    var isBatch: Bool { batchItems.count > 1 }

    /// Batch clips waiting to export, in order.
    private var exportQueue: [(id: VideoItem.ID, job: QueuedJob)] = []

    private enum QueuedJob {
        case video
        case audio(AudioFormat)
    }
    private var queueActiveIDs: Set<VideoItem.ID> = []

    /// How many batch exports run at once. Even a base M2 (one hardware
    /// encoder) measured ~1.5× faster with 3 parallel VideoToolbox encodes
    /// than one at a time, since decode/scale/mux on the CPU otherwise
    /// leaves the encoder idle; past 3 the gain flattens out. Halving the
    /// core count keeps small machines from oversubscribing the CPU.
    static let maxParallelExports = min(3, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))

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

    func openEditor(_ item: VideoItem) {
        batchIDs = []
        editingID = item.id
    }

    /// Opens several existing videos together as a batch (home-list
    /// multi-select). Busy or unreadable ones are skipped.
    func openBatch(_ clips: [VideoItem]) {
        closeEditor()
        open(clips.filter { !$0.isBusy && !$0.isFailed })
    }

    func closeEditor() {
        editingID = nil
        batchIDs = []
    }

    func addVideos(urls: [URL]) {
        var opened: [VideoItem] = []
        for url in urls where Self.allowedExtensions.contains(url.pathExtension.lowercased()) {
            // Already loaded: reopen its editor instead of silently ignoring the drop.
            if let existing = items.first(where: { $0.url == url }) {
                if !existing.isBusy { opened.append(existing) }
                continue
            }
            let item = VideoItem(url: url)
            // Prefill with the real default name (not just a placeholder) so
            // editing it starts from the actual name instead of a blank field.
            item.settings.outputName = url.deletingPathExtension().lastPathComponent + VideoItem.defaultSuffix
            items.insert(item, at: 0)
            opened.append(item)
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
        open(opened)
        persist()
    }

    /// Dropping videos opens the editor. Several at once open it as a batch;
    /// with the editor already open, the new clips join whatever it shows.
    private func open(_ clips: [VideoItem]) {
        guard let first = clips.first else { return }
        var ids = batchIDs
        if ids.isEmpty, let editingID { ids = [editingID] }
        for clip in clips where !ids.contains(clip.id) {
            ids.append(clip.id)
        }
        let template = editingItem?.settings ?? first.settings
        // A fresh editor (not clips joining an open one) starts from the
        // default suffix rather than whatever the last batch used.
        if editingID == nil { batchSuffix = VideoItem.defaultSuffix }
        batchIDs = ids.count > 1 ? ids : []
        if editingID == nil { editingID = first.id }
        for item in batchItems {
            item.settings.adoptShared(from: template)
        }
    }

    /// Push the shared batch settings from the clip being edited to the
    /// rest of the batch (trim and output name stay per-clip).
    func shareSettings(from item: VideoItem) {
        guard isBatch, batchIDs.contains(item.id) else { return }
        for other in batchItems where other.id != item.id {
            other.settings.adoptShared(from: item.settings)
        }
    }

    /// Queue every ready clip in the batch and close the editor; they export
    /// one after another as rows in the home list.
    func exportBatch() {
        enqueueBatch(.video)
    }

    /// Same as exportBatch, but saves each clip's audio track as its own file.
    func extractAudioBatch(format: AudioFormat) {
        enqueueBatch(.audio(format))
    }

    private func enqueueBatch(_ job: QueuedJob) {
        let clips = batchItems.filter(\.isReady)
        let suffix = batchSuffix.trimmingCharacters(in: .whitespaces)
        closeEditor()
        for clip in clips {
            clip.settings.outputName = clip.url.deletingPathExtension().lastPathComponent + suffix
            clip.state = .queued
            exportQueue.append((clip.id, job))
        }
        persist()
        startNextQueued()
    }

    private func startNextQueued() {
        while queueActiveIDs.count < Self.maxParallelExports, !exportQueue.isEmpty {
            let next = exportQueue.removeFirst()
            guard let item = items.first(where: { $0.id == next.id }), item.isQueued else { continue }
            queueActiveIDs.insert(next.id)
            item.state = .idle
            switch next.job {
            case .video: process(item)
            case .audio(let format): extractAudio(item, format: format)
            }
        }
    }

    private func jobEnded(_ item: VideoItem) {
        guard queueActiveIDs.remove(item.id) != nil else { return }
        startNextQueued()
    }

    func remove(_ item: VideoItem) {
        item.runningProcess?.terminate()
        items.removeAll { $0.id == item.id }
        exportQueue.removeAll { $0.id == item.id }
        batchIDs.removeAll { $0 == item.id }
        if editingID == item.id {
            // Removing the clip on screen from a batch shows the next one.
            editingID = batchItems.first?.id
        }
        if batchIDs.count < 2 { batchIDs = [] }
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
        if item.isQueued {
            exportQueue.removeAll { $0.id == item.id }
            item.state = .cancelled
            persist()
            return
        }
        item.cancelRequested = true
        item.runningProcess?.terminate()
    }

    func process(_ item: VideoItem) {
        let output = CommandBuilder.outputURL(
            for: item.url, suffix: "compressed", ext: item.settings.format.rawValue,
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

    #if DEBUG
    /// Lets tests drive the real job runner with their own ffmpeg arguments.
    func runTestJob(_ item: VideoItem, arguments: [String], output: URL) {
        runJob(item, arguments: arguments, output: output)
    }
    #endif

    private func runJob(_ item: VideoItem, arguments: [String], output: URL) {
        if case .running = item.state { return }
        item.cancelRequested = false
        item.state = .running(ExportProgress())
        // 6a IA: exporting closes the editor; the job runs as a row in the home list.
        if editingID == item.id {
            closeEditor()
        }
        Task {
            defer { jobEnded(item) }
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
            } catch let error where item.cancelRequested || error as? FFmpegError == .cancelled {
                item.runningProcess = nil
                item.cancelRequested = false
                item.state = .cancelled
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
