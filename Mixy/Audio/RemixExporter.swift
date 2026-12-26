import AVFoundation

enum RemixExporter {
    static func export(a: Song, b: Song, settings: RemixSettings, to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let work = Task.detached(priority: .userInitiated) {
            do {
                let mp3 = try MP3Writer(url: url, title: url.deletingPathExtension().lastPathComponent)
                try render(a: a, b: b, settings: settings, progress: progress) { try mp3.write($0) }
                try mp3.finish()
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }
        try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    static func render(a: Song, b: Song, settings: RemixSettings, progress: (Double) -> Void = { _ in },
                       sink: (AVAudioPCMBuffer) throws -> Void) throws {
        let plan = RemixPlan(a: a.analysis, b: b.analysis, settings: settings)
        let graph = RemixGraph(a: a, b: b, plan: plan, settings: settings)
        let engine = graph.engine
        try engine.enableManualRenderingMode(.offline, format: mixFormat, maximumFrameCount: 4096)
        try engine.start()
        defer { engine.stop() }
        let total = AVAudioFramePosition(plan.duration * mixSampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
        while engine.manualRenderingSampleTime < total {
            try Task.checkCancellation()
            graph.updateEffects(at: Double(engine.manualRenderingSampleTime) / mixSampleRate)
            let n = AVAudioFrameCount(min(1024, total - engine.manualRenderingSampleTime))
            guard try engine.renderOffline(n, to: buffer) == .success else { throw MixyError.render }
            try sink(buffer)
            progress(Double(engine.manualRenderingSampleTime) / Double(total))
        }
    }
}
