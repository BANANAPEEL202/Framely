import Foundation

enum FFmpegError: LocalizedError, Equatable {
    case notFound
    case failed(exitCode: Int32, stderrTail: String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .notFound:
            return "ffmpeg not found. Bundle it in the app or `brew install ffmpeg`."
        case .failed(let code, let tail):
            return "ffmpeg exited with code \(code).\n\(tail)"
        case .cancelled:
            return "Cancelled"
        }
    }
}

enum FFmpeg {
    /// Bundled binary wins; falls back to Homebrew / MacPorts locations.
    static let path: String? = locate("ffmpeg")
    static let probePath: String? = locate("ffprobe")

    private static func locate(_ name: String) -> String? {
        if let bundled = Bundle.main.url(forAuxiliaryExecutable: name)?.path,
           FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        if let bundled = Bundle.main.path(forResource: name, ofType: nil),
           FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        for candidate in ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/opt/local/bin/\(name)"]
        where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return nil
    }

    /// Run a tool and return its stdout (used for ffprobe).
    static func capture(tool: String, arguments: [String]) async throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Blocking reads/waits go to a dispatch queue so they can't tie up
        // a thread in Swift concurrency's cooperative pool.
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let data = stdout.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                cont.resume(returning: data)
            }
        }
    }

    /// Run ffmpeg, reporting progress against `expectedDuration` seconds.
    /// The created Process is handed to `onStart` so the caller can cancel it.
    static func run(
        arguments: [String],
        expectedDuration: Double,
        onStart: @escaping @MainActor (Process) -> Void,
        onProgress: @escaping @MainActor (ExportProgress) -> Void
    ) async throws {
        guard let ffmpeg = path else { throw FFmpegError.notFound }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        // -progress pipe:1 emits key=value progress lines on stdout.
        process.arguments = ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats"] + arguments

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        let stderrTail = TailBuffer()
        stderr.fileHandleForReading.readabilityHandler = { handle in
            stderrTail.append(handle.availableData)
        }

        // ffmpeg emits blocks of key=value lines ending in "progress=continue".
        // Accumulate a block, then publish one ExportProgress from it.
        let progressState = ProgressAccumulator()
        stdout.fileHandleForReading.readabilityHandler = { handle in
            guard let text = String(data: handle.availableData, encoding: .utf8) else { return }
            for line in text.split(separator: "\n") {
                // out_time_us=1234567 (older builds emit out_time_ms with the same µs value)
                if line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms=") {
                    progressState.outTime = (Double(line.split(separator: "=").last ?? "") ?? 0) / 1_000_000
                } else if line.hasPrefix("speed=") {
                    progressState.speed = Double(
                        line.dropFirst("speed=".count).trimmingCharacters(in: .whitespaces)
                            .replacingOccurrences(of: "x", with: ""))
                } else if line.hasPrefix("progress="), expectedDuration > 0 {
                    let outTime = progressState.outTime
                    let speed = progressState.speed
                    var eta: Double?
                    if let speed, speed > 0 {
                        eta = max(expectedDuration - outTime, 0) / speed
                    }
                    let progress = ExportProgress(
                        fraction: min(max(outTime / expectedDuration, 0), 1),
                        speed: speed, etaSeconds: eta)
                    Task { @MainActor in onProgress(progress) }
                }
            }
        }

        try process.run()
        await onStart(process)

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            process.terminationHandler = { _ in cont.resume() }
        }
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        // Drain whatever stderr was still buffered when the process exited —
        // the readability handler may not have fired for the final chunk,
        // and that chunk usually holds the actual error message.
        stderrTail.append(stderr.fileHandleForReading.readDataToEndOfFile())

        if process.terminationReason == .uncaughtSignal {
            throw FFmpegError.cancelled
        }
        if process.terminationStatus != 0 {
            let tail = String(data: stderrTail.contents(), encoding: .utf8)?
                .split(separator: "\n").suffix(6).joined(separator: "\n") ?? ""
            throw FFmpegError.failed(exitCode: process.terminationStatus, stderrTail: tail)
        }
    }
}

/// Latest out_time/speed seen in the current progress block. Only touched from the
/// stdout readability handler's serial callback queue.
private final class ProgressAccumulator: @unchecked Sendable {
    var outTime: Double = 0
    var speed: Double?
}

/// Thread-safe rolling buffer for ffmpeg's stderr (readability handlers run off-main).
private final class TailBuffer: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
        if data.count > 16_384 {
            data = data.suffix(8_192)
        }
    }

    func contents() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}
