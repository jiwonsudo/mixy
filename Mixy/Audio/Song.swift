import AVFoundation

/// A song that has been decoded, split and analysed, ready to remix.
final class Song: Identifiable, @unchecked Sendable {
    enum Step { case reading, splitting(Double), listening }

    let id = UUID()
    let title: String
    let stems: [StemFile]           // in `Stem` order
    let analysis: SongAnalysis
    let waves: [Waveform]
    let full: Double                // loudness of its loud parts, all stems together
    let source: URL?                // the file it came from, copied so that it can go into a saved mix
    private let folder: URL

    init(title: String, stems: [StemFile], analysis: SongAnalysis, folder: URL, source: URL? = nil) {
        (self.title, self.stems, self.analysis, self.folder, self.source) = (title, stems, analysis, folder, source)
        waves = stems.map(Waveform.init)
        let waves = waves
        let loud = stride(from: 0, to: analysis.duration, by: 0.2).map { t in waves.reduce(0) { $0 + $1.power(from: t, to: t + 0.2) }.squareRoot() }.sorted()
        full = max(1e-4, loud.isEmpty ? 0 : loud[loud.count * 95 / 100])
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// `saved`: what was found before, for a song out of a saved mix.
    static func prepare(_ url: URL, partsAt known: [Int]? = nil, as saved: SavedMix.Source? = nil, onStep: @escaping @Sendable (Step) -> Void) async throws -> Song {
        let work = Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let folder = FileManager.default.temporaryDirectory.appending(path: "songs/\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do {
                onStep(.reading)
                let originalURL = folder.appending(path: "song.pcm")
                try decode(url, to: originalURL)
                let source = folder.appending(path: "source." + (url.pathExtension.isEmpty ? "audio" : url.pathExtension))
                try FileManager.default.copyItem(at: url, to: source)
                var original = try StemFile(url: originalURL)
                let steadyURL = folder.appending(path: "steady.pcm")
                if try BeatStraightener.straighten(original, to: steadyURL) { original = try StemFile(url: steadyURL) }
                onStep(.splitting(0))
                let voiceURL = folder.appending(path: "voice.pcm"), backingURL = folder.appending(path: "backing.pcm")
                try VoiceSeparator.separate(original, voiceURL: voiceURL, backingURL: backingURL) { onStep(.splitting($0 * 0.7)) }
                let parts = ["instruments", "bass", "drums"].map { folder.appending(path: $0 + ".pcm") }
                try BackingSplitter.split(StemFile(url: backingURL), instruments: parts[0], bass: parts[1], drums: parts[2]) { onStep(.splitting(0.7 + $0 * 0.3)) }
                onStep(.listening)
                let stems = try ([voiceURL] + parts).map(StemFile.init(url:))
                let analysis = saved?.analysis ?? SongAnalyzer.analyze(song: original, stems: stems, partsAt: known)
                try? FileManager.default.removeItem(at: originalURL)
                try? FileManager.default.removeItem(at: steadyURL)
                try? FileManager.default.removeItem(at: backingURL)
                var name = saved?.title
                if name == nil { name = await title(of: url) }
                return Song(title: name!, stems: stems, analysis: analysis, folder: folder, source: source)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private static func title(of url: URL) async -> String {
        let items = (try? await AVURLAsset(url: url).load(.commonMetadata)) ?? []
        for item in items where item.commonKey == .commonKeyTitle {
            if let t = try? await item.load(.stringValue), !t.trimmingCharacters(in: .whitespaces).isEmpty { return t }
        }
        return url.deletingPathExtension().lastPathComponent
    }

    static func decode(_ url: URL, to output: URL) throws {
        guard let file = try? AVAudioFile(forReading: url) else { throw MixyError.unreadable }
        let input = file.processingFormat, seconds = Double(file.length) / input.sampleRate
        guard seconds >= 15 else { throw MixyError.tooShort }
        guard seconds <= 600 else { throw MixyError.tooLong }
        guard let converter = AVAudioConverter(from: input, to: mixFormat),
              let inBuffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: 16_384),
              let outBuffer = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: 16_384) else { throw MixyError.unreadable }
        let writer = try StemWriter(url: output)
        while true {
            try Task.checkCancellation()
            var failure: NSError?
            let status = converter.convert(to: outBuffer, error: &failure) { _, state in
                guard file.framePosition < file.length, (try? file.read(into: inBuffer)) != nil, inBuffer.frameLength > 0 else {
                    state.pointee = .endOfStream
                    return nil
                }
                state.pointee = .haveData
                return inBuffer
            }
            if status == .error { throw MixyError.unreadable }
            let l = outBuffer.floatChannelData![0], r = outBuffer.floatChannelData![1]
            try writer.write(count: Int(outBuffer.frameLength)) { (l[$0], r[$0]) }
            if status == .endOfStream || outBuffer.frameLength == 0 { break }
        }
        try writer.close()
    }
}

/// Level of a stem, 100 values per second, for drawing.
struct Waveform: Sendable {
    static let perSecond = 100.0
    private let peaks: [Float]
    private let energy: [Double]        // running total, so that any stretch is one subtraction

    init(_ stem: StemFile) {
        let step = Int(mixSampleRate / Self.perSecond)
        peaks = (0..<(stem.frames / step)).map { i in
            var p: Float = 0
            for k in stride(from: i * step, to: (i + 1) * step, by: 4) { p = max(p, abs(stem.left(k)), abs(stem.right(k))) }
            return min(p, 1)
        }
        var total = 0.0, sums = [0.0]
        for i in 0..<(stem.frames / step) {
            var e: Float = 0
            for k in stride(from: i * step, to: (i + 1) * step, by: 4) { e += stem.left(k) * stem.left(k) + stem.right(k) * stem.right(k) }
            total += Double(e) / Double(step / 2)
            sums.append(total)
        }
        energy = sums
    }

    /// Mean square between two moments. Unlike the peak it tells a quiet part from a full one.
    func power(from: Double, to: Double) -> Double {
        let a = max(0, Int(from * Self.perSecond)), b = min(energy.count - 1, max(a + 1, Int(to * Self.perSecond)))
        return a < b && to > 0 ? (energy[b] - energy[a]) / Double(b - a) : 0
    }

    func peak(from: Double, to: Double) -> Double {
        let a = max(0, Int(from * Self.perSecond)), b = min(peaks.count, max(a + 1, Int(to * Self.perSecond)))
        guard a < b, to > 0 else { return 0 }
        return Double(peaks[a..<b].max()!)
    }
}
