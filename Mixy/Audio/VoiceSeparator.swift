import AVFoundation

/// Splits a song into voice and backing with the system's AUSoundIsolation unit.
/// The backing is the original minus the (latency-aligned) voice.
enum VoiceSeparator {
    static func separate(_ song: StemFile, voiceURL: URL, backingURL: URL, progress: (Double) -> Void) throws {
        let engine = AVAudioEngine()
        var cursor = 0
        let source = AVAudioSourceNode(format: mixFormat) { _, _, count, list in
            let out = UnsafeMutableAudioBufferListPointer(list)
            let l = out[0].mData!.assumingMemoryBound(to: Float.self)
            let r = out[1].mData!.assumingMemoryBound(to: Float.self)
            for i in 0..<Int(count) {
                let p = cursor + i
                l[i] = p < song.frames ? song.left(p) : 0
                r[i] = p < song.frames ? song.right(p) : 0
            }
            cursor += Int(count)
            return noErr
        }
        let isolate = AVAudioUnitEffect(audioComponentDescription: .init(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        engine.attach(source); engine.attach(isolate)
        engine.connect(source, to: isolate, format: mixFormat)
        engine.connect(isolate, to: engine.mainMixerNode, format: mixFormat)
        try engine.enableManualRenderingMode(.offline, format: mixFormat, maximumFrameCount: 4096)

        let unit = isolate.audioUnit
        guard AudioUnitSetParameter(unit, AudioUnitParameterID(kAUSoundIsolationParam_SoundToIsolate), kAudioUnitScope_Global, 0,
                                    AudioUnitParameterValue(kAUSoundIsolationSoundType_HighQualityVoice), 0) == noErr,
              AudioUnitSetParameter(unit, AudioUnitParameterID(kAUSoundIsolationParam_WetDryMixPercent), kAudioUnitScope_Global, 0, 100, 0) == noErr
        else { throw MixyError.separation }
        try engine.start()
        defer { engine.stop() }

        let latency = Int((isolate.auAudioUnit.latency * mixSampleRate).rounded())
        let voice = try StemWriter(url: voiceURL), backing = try StemWriter(url: backingURL)
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
        var rendered = 0
        while rendered < song.frames + latency {
            try Task.checkCancellation()
            guard try engine.renderOffline(4096, to: buffer) == .success, buffer.frameLength > 0 else { throw MixyError.separation }
            let l = buffer.floatChannelData![0], r = buffer.floatChannelData![1]
            let n = Int(buffer.frameLength)
            let from = max(0, latency - rendered), to = min(n, song.frames + latency - rendered)
            if from < to {
                let base = rendered - latency
                try voice.write(count: to - from) { (l[from + $0], r[from + $0]) }
                try backing.write(count: to - from) {
                    let i = from + $0
                    return (song.left(base + i) - l[i], song.right(base + i) - r[i])
                }
            }
            rendered += n
            progress(min(1, Double(rendered) / Double(song.frames)))
        }
        try voice.close(); try backing.close()
    }
}
