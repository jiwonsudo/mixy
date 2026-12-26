import AVFoundation

/// Writes what is being heard to an mp3 while it plays.
final class TakeRecorder: @unchecked Sendable {
    private let lock = NSLock(), writer: MP3Writer, temporary: URL
    let url: URL
    private var frames = 0, failed = false, closed = false

    /// The file appears at `url` only once the take is finished.
    init(url: URL) throws {
        self.url = url
        temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp3")
        writer = try MP3Writer(url: temporary, title: url.deletingPathExtension().lastPathComponent)
    }

    var seconds: Double { lock.withLock { Double(frames) / mixSampleRate } }

    /// Called from the audio engine's tap.
    func add(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard !closed, !failed else { return }
            do { try writer.write(buffer); frames += Int(buffer.frameLength) } catch { failed = true }
        }
    }

    /// Returns false, leaving no file, if there was next to nothing to keep.
    func finish() throws -> Bool {
        try lock.withLock {
            closed = true
            defer { try? FileManager.default.removeItem(at: temporary) }
            if failed { throw MixyError.render }
            guard Double(frames) / mixSampleRate >= 1 else { return false }
            try writer.finish()
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: temporary, to: url)
            return true
        }
    }
}
