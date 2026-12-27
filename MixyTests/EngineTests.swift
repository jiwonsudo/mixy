import AVFoundation
import struct SwiftUI.Color
import Testing
import UIKit
@testable import Mixy

/// Synthetic songs with known tempo, key and bar lines.
enum Synth {
    static func song(bpm: Double, tonic: Int, offset: Double = 0.3, seconds: Double = 40, clicksOnly: Bool = false) -> [Float] {
        let sr = mixSampleRate
        var x = [Float](repeating: 0, count: Int(seconds * sr))
        func add(_ t: Double, _ length: Double, _ f: (Double) -> Double) {
            let s = Int((t * sr).rounded())
            for i in 0..<Int(length * sr) where s + i < x.count { x[s + i] += Float(f(Double(i) / sr)) }
        }
        var rng = SystemRandomNumberGenerator()
        let beat = 60 / bpm, chords = [[0, 4, 7], [7, 11, 14], [9, 12, 16], [5, 9, 12]]
        var b = 0
        while offset + Double(b) * beat < seconds {
            let t = offset + Double(b) * beat
            if clicksOnly {
                add(t, 0.01) { sin(2 * .pi * 1500 * $0) * 0.5 }
            } else {
                if b % 2 == 0 { add(t, 0.25) { sin(2 * .pi * 55 * $0) * exp(-$0 * 14) * 0.5 } }
                else { add(t, 0.15) { Double.random(in: -1...1, using: &rng) * exp(-$0 * 25) * 0.25 } }
                add(t + beat / 2, 0.04) { Double.random(in: -1...1, using: &rng) * exp(-$0 * 80) * 0.1 }
                if b % 4 == 0 {
                    for n in chords[(b / 4) % 4] {
                        let f = 261.63 * pow(2, Double(n + tonic) / 12)
                        add(t, 4 * beat) { u in (1...4).reduce(0) { $0 + sin(2 * .pi * f * Double($1) * u) / Double($1) } * exp(-u) * 0.06 }
                    }
                }
            }
            b += 1
        }
        return x
    }

    static func stem(_ x: [Float], gain: Float = 1) throws -> StemFile {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".pcm")
        let w = try StemWriter(url: url)
        try w.write(count: x.count) { (x[$0] * gain, x[$0] * gain) }
        try w.close()
        return try mapped(url)
    }

    /// The mapping outlives the file, so nothing is left behind, not even by a test that fails.
    static func mapped(_ url: URL) throws -> StemFile {
        defer { try? FileManager.default.removeItem(at: url) }
        return try StemFile(url: url)
    }

    /// A silent voice, then instruments, bass and drums, as the app would split them.
    static func split(_ mix: StemFile) throws -> [StemFile] {
        let urls = (0..<3).map { _ in FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
        try BackingSplitter.split(mix, instruments: urls[0], bass: urls[1], drums: urls[2]) { _ in }
        return try [stem([Float](repeating: 0, count: mix.frames))] + urls.map(mapped)
    }

    static func ready(bpm: Double, offset: Double, voice: Bool, seconds: Double = 40) throws -> Song {
        let clicks = song(bpm: bpm, tonic: 0, offset: offset, seconds: seconds, clicksOnly: true)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return Song(title: "t", stems: try (0..<4).map { try stem(clicks, gain: ($0 == 0) == voice && $0 < 2 ? 1 : 0) },
                    analysis: .init(bpm: bpm, firstDownbeat: offset, key: .init(tonic: 0, isMinor: false), voiceStart: offset, loudness: 0.16, duration: seconds), folder: folder)
    }
}

struct StraightenerTests {
    /// A song that runs up to 1.5 % faster and slower, more than a third of a beat off its own average.
    @Test func evensOutADriftingSong() throws {
        let steady = Synth.song(bpm: 127, tonic: 0, seconds: 90), rate = mixSampleRate
        func drift(_ t: Double) -> Double { t + 0.2 * sin(2 * .pi * t / 85) }
        let drifting = (0..<steady.count).map { i -> Float in
            let at = drift(Double(i) / rate) * rate, k = Int(at), f = Float(at - Double(k))
            return k + 1 < steady.count ? steady[k] * (1 - f) + steady[k + 1] * f : 0
        }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try BeatStraightener.straighten(Synth.stem(drifting), to: url))
        // Every kick (beats 0, 2, 4 ...) starts where an even 127 BPM puts it.
        let out = try StemFile(url: url), beat = 60 / 127.0
        func rise(_ t: Double) -> Double {
            (-60...60).map { Double($0) / 1000 }.max { a, b in slope(t + a) < slope(t + b) }!
        }
        func energy(_ t: Double) -> Float { let s = Int(t * rate); return (s..<(s + 441)).reduce(0) { $0 + out.left($1) * out.left($1) } }
        func slope(_ t: Double) -> Float { energy(t) - energy(t - 0.01) }
        let late = stride(from: 8, to: 170, by: 2).map { rise(0.3 + Double($0) * beat) }.sorted()
        #expect(late[late.count * 9 / 10] - late[late.count / 10] < 0.03, "\(late)")
    }

    @Test(arguments: [92.0, 118.37, 128, 160]) func leavesASteadySongAlone(bpm: Double) throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try !BeatStraightener.straighten(Synth.stem(Synth.song(bpm: bpm, tonic: 2)), to: url))
    }

    /// Kicks on the beat with a long passage in between that has only loud hi-hats off the beat.
    @Test(arguments: [0.0, 0.2]) func aPassageWithoutKicksDoesNotShiftTheRest(drift: Double) throws {
        let rate = mixSampleRate, beat = 60 / 124.0, seconds = 100.0
        var x = [Float](repeating: 0, count: Int(seconds * rate)), rng = SystemRandomNumberGenerator()
        func at(_ t: Double) -> Double { t + drift * sin(2 * .pi * t / 85) }
        func add(_ t: Double, _ length: Double, _ f: (Double) -> Double) {
            let s = Int(at(t) * rate)
            for i in 0..<Int(length * rate) where s + i < x.count { x[s + i] += Float(f(Double(i) / rate)) }
        }
        for b in 0..<Int((seconds - 2) / beat) {
            let t = 0.3 + Double(b) * beat
            if t < 38 || t > 60 { add(t, 0.2) { sin(2 * .pi * 55 * $0) * exp(-$0 * 16) * 0.5 } }
            add(t + beat / 2, 0.05) { Double.random(in: -1...1, using: &rng) * exp(-$0 * 60) * 0.35 }
        }
        let mono = (0..<(x.count / 2)).map { (x[2 * $0] + x[2 * $0 + 1]) / 2 }
        let map = BeatStraightener.map(mono, rate: rate / 2)
        #expect((map == nil) == (drift == 0))
        guard let map else { return }
        // Before and after the passage, the beats found lie equally far from the kicks.
        func off(_ range: ClosedRange<Double>) -> Double {
            let d = (0..<200).map { 0.3 + Double($0) * beat }.filter(range.contains).map { t in map.from.map { $0 - at(t) }.min { abs($0) < abs($1) }! }
            return d.reduce(0, +) / Double(d.count)
        }
        #expect(abs(off(5...35) - off(63...95)) < 0.03, "\(off(5...35)) \(off(63...95))")
    }
}

struct AnalyzerTests {
    @Test(arguments: [(92.0, 0), (104.0, 3), (128.0, 7), (147.0, 10), (118.37, 5), (76.0, 2), (111.0, 9), (135.0, 1), (160.0, 4), (174.0, 6)])
    func detectsTempoBeatAndKey(bpm: Double, tonic: Int) throws {
        let stem = try Synth.stem(Synth.song(bpm: bpm, tonic: tonic))
        let r = SongAnalyzer.analyze(song: stem, stems: try Synth.split(stem))
        // Half and double time are interchangeable for the plan.
        let folded = r.bpm * pow(2, log2(bpm / r.bpm).rounded())
        #expect(abs(folded - bpm) < 0.03, "bpm \(r.bpm)")
        // Very fast songs may be read in half time, which the plan folds back; slower ones must not be doubled.
        if bpm < 170 { #expect(abs(r.bpm - bpm) < 0.03, "octave: \(r.bpm)") }
        let beat = 60 / bpm
        let error = (r.firstDownbeat - 0.3).truncatingRemainder(dividingBy: 4 * beat)
        #expect(min(abs(error), 4 * beat - abs(error)) < 0.02, "downbeat \(r.firstDownbeat)")
        #expect(r.key.majorTonic == tonic, "key \(r.key.name)")
    }
}

struct DownbeatTests {
    /// The bass and chords move one beat early, as in a lot of pop. Only the drums' entry and the snare give the bar away.
    @Test(arguments: 0..<4) func earlyBassDoesNotFoolIt(offsetBeats: Int) {
        let rate = 22_050.0, beat = 0.5, n = Int(48 * rate), first = 0.2 + Double(offsetBeats) * beat
        var chords = [Float](repeating: 0, count: n), bass = chords, drums = chords
        var rng = SystemRandomNumberGenerator()
        for i in 0..<n {
            let t = Double(i) / rate - first, bar = Int(((t + beat) / (4 * beat)).rounded(.down))
            let root = [0.0, 7, 9, 5][((bar % 4) + 4) % 4]
            chords[i] = Float(sin(2 * .pi * 261.63 * pow(2, root / 12) * t) * 0.2)
            bass[i] = Float(sin(2 * .pi * 65.41 * pow(2, root / 12) * t) * 0.2)
            guard t >= 16 * beat, t < 80 * beat else { continue }       // drums enter and leave on bar lines
            let k = Int(t / beat), u = t - Double(k) * beat
            drums[i] = k % 2 == 0 ? Float(sin(2 * .pi * 55 * u) * exp(-u * 14) * 0.5) : Float(Double.random(in: -1...1, using: &rng) * exp(-u * 25) * 0.3)
        }
        let found = SongAnalyzer.downbeat([chords, bass, drums], rate: rate, bpm: 120, beat: 0.2).first
        #expect(abs(found - first) < 0.001, "\(found) instead of \(first)")
    }

    @Test func movingTheBarStartRealignsTheSongs() {
        let x = SongAnalysis(bpm: 120, firstDownbeat: 1.7, key: .init(tonic: 0, isMinor: false), voiceStart: 10, loudness: 0.16, duration: 100)
        var s = RemixSettings(); s.barShiftB = -1
        #expect(abs(RemixPlan(a: x, b: x, settings: s).b.anchorSource - 1.2) < 1e-9)
        s.barShiftB = 1     // wraps into the first bar
        #expect(abs(RemixPlan(a: x, b: x, settings: s).b.anchorSource - 0.2) < 1e-9)
    }
}

struct PlanTests {
    let a = SongAnalysis(bpm: 100, firstDownbeat: 0.4, key: .init(tonic: 9, isMinor: true), voiceStart: 10.1, loudness: 0.16, duration: 200)
    let b = SongAnalysis(bpm: 128, firstDownbeat: 0.2, key: .init(tonic: 2, isMinor: false), voiceStart: 15, loudness: 0.16, duration: 180)

    @Test func voiceIsFittedToBacking() {
        let p = RemixPlan(a: a, b: b, settings: .init())
        #expect(p.bpm == 128)
        #expect(abs(p.a.rate - 1.28) < 1e-9 && p.b.rate == 1)
        #expect(p.a.semitones == 2 && p.b.semitones == 0)
        #expect(abs(p.a.anchorOutput - 8 * 60 / 128) < 1e-9)
    }

    @Test func halfTimeSongsAreNotStretchedDouble() {
        var slow = a; slow.bpm = 66
        #expect(abs(RemixPlan(a: slow, b: b, settings: .init()).a.rate - 128.0 / 132) < 1e-9)
    }

    @Test func everyKeyPairEndsUpMatchingWithSmallVoiceShift() {
        for x in MusicalKey.all { for y in MusicalKey.all {
            let s = RemixPlan.keyShifts(guest: x, guide: y, mashup: true)
            #expect((x.majorTonic + s.guest - y.majorTonic - s.guide) % 12 == 0)
            #expect(abs(s.guest) <= 3 && abs(s.guide) <= 3)
        } }
    }

    @Test func joinCrossfadesOnABarOfSongA() {
        var s = RemixSettings(); s.mode = .join
        let p = RemixPlan(a: a, b: b, settings: s)
        let bars = (p.a.source(at: p.a.fadeOut!.lowerBound) - a.firstDownbeat) / 2.4
        #expect(abs(bars - bars.rounded()) < 1e-6)
        #expect(p.a.fadeOut == p.b.fadeIn && p.duration > 150)
    }

    @Test func draggingMovesOnlyThatSong() {
        var s = RemixSettings(); let auto = RemixPlan(a: a, b: b, settings: s)
        s.nudgeA = 3
        var p = RemixPlan(a: a, b: b, settings: s)
        #expect(abs(p.a.anchorOutput - auto.a.anchorOutput - 3 * 60 / 128) < 1e-9 && p.b == auto.b)
        s.nudgeA = 0; s.nudgeB = -4
        p = RemixPlan(a: a, b: b, settings: s)
        #expect(abs(p.b.anchorOutput + 4 * 60 / 128) < 1e-9 && p.a == auto.a)
    }

    @Test(arguments: [1, 2, 4, 8, 16]) func transitionLengthIsRespected(bars: Int) {
        var s = RemixSettings(); s.mode = .join; s.custom = Transition(bars: bars); s.exit = a.duration
        let p = RemixPlan(a: a, b: b, settings: s), f = p.a.fadeOut!
        #expect(abs((f.upperBound - f.lowerBound) - Double(bars) * 2.4) < 1e-9)
        #expect(f.upperBound <= p.a.output(at: a.duration) + 1e-9)
        #expect(p.a.fade(at: f.lowerBound) == 1 && p.a.fade(at: f.upperBound) < 1e-9 && p.b.fade(at: f.upperBound) == 1)
    }

    @Test(arguments: Transition.Preset.allCases) func everyTransitionHandsOverCompletely(preset: Transition.Preset) {
        var s = RemixSettings(); s.mode = .join; s.preset = preset
        let p = RemixPlan(a: a, b: b, settings: s), f = p.a.fadeOut!
        for stem in Stem.allCases {
            #expect(p.a.level(stem, at: f.lowerBound) == 1 && p.a.level(stem, at: f.upperBound) < 1e-9, "\(preset) \(stem)")
            #expect(p.b.level(stem, at: f.lowerBound) < 1e-9 && p.b.level(stem, at: f.upperBound) == 1, "\(preset) \(stem)")
        }
        #expect(p.b.effect(at: f.upperBound) == nil && p.a.effect(at: f.lowerBound) == nil)
        for u in stride(from: 0.05, to: 1, by: 0.05) {      // never a hole, never two basses at full level when they swap
            let t = f.lowerBound + u * (f.upperBound - f.lowerBound), x = p.a.level(.drums, at: t), y = p.b.level(.drums, at: t)
            #expect(x * x + y * y > 0.2, "\(preset) \(u)")
            if p.a.transition!.bass == .swap { #expect(p.a.level(.bass, at: t) + p.b.level(.bass, at: t) <= 1.01) }
        }
    }

    @Test(arguments: [1, 2, 8, 16], [0.0, 0.25, 0.5, 0.75, 1]) func everyStemGoesOverAtItsOwnMoment(bars: Int, at: Double) {
        var s = RemixSettings(); s.mode = .join; s.custom = Transition(bars: bars, volume: .cut)
        let simple = RemixPlan(a: a, b: b, settings: s)
        s.byStem = true
        s.stems = [.init(at: at), .init(at: at, gradual: true), .init(at: 1 - at), .init(at: 0.5)]
        let p = RemixPlan(a: a, b: b, settings: s), f = p.a.fadeOut!, length = f.upperBound - f.lowerBound
        for stem in Stem.allCases {
            #expect(p.a.level(stem, at: f.lowerBound) == 1 && p.a.level(stem, at: f.upperBound) == 0)
            #expect(p.b.level(stem, at: f.lowerBound) == 0 && p.b.level(stem, at: f.upperBound) == 1)
            for u in stride(from: 0.02, to: 1, by: 0.02) {     // one song or the other always has it
                let x = p.a.level(stem, at: f.lowerBound + u * length), y = p.b.level(stem, at: f.lowerBound + u * length)
                #expect(abs(x * x + y * y - 1) < 1e-6, "\(stem) \(u)")
            }
        }
        // On its beat the new voice is already whole, and the old one gone.
        if at > 0 { #expect(p.b.level(.voice, at: f.lowerBound + (at + 1e-6) * length) > 0.999 && p.a.level(.voice, at: f.lowerBound + (at + 1e-6) * length) < 0.001) }
        if at > 0.1 { #expect(p.a.level(.voice, at: f.lowerBound + (at - 0.3 / Double(bars * 4)) * length) == 1) }
        s.byStem = false
        #expect(RemixPlan(a: a, b: b, settings: s) == simple)
    }

    /// The feel says how a stem goes over, its bar says when.
    @Test(arguments: Transition.Preset.allCases, [0.25, 0.5, 0.75]) func everyFeelWorksStemByStem(preset: Transition.Preset, at: Double) {
        var s = RemixSettings(); s.mode = .join; s.preset = preset; s.byStem = true
        s.stems = [.init(at: at, gradual: true), .init(at: at), .init(at: 0), .init(at: 1)]
        let how = s.transition(from: a, to: b), plain = preset.transition(from: a, to: b)
        #expect(how.bars == plain.bars && how.colour == plain.colour && how.volume == plain.volume)
        for stem in Stem.allCases {
            #expect(how.level(stem, leaving: true, 0) == 1 && how.level(stem, leaving: true, 1) == 0 && how.level(stem, leaving: false, 0) == 0 && how.level(stem, leaving: false, 1) == 1)
            for u in stride(from: 0.01, to: 1, by: 0.01) {
                let x = how.level(stem, leaving: true, u), y = how.level(stem, leaving: false, u)
                #expect(x * x + y * y > 0.2 && x <= 1 && y <= 1, "\(preset) \(stem) \(u)")
            }
        }
        let middle = [true, false].map { how.level(.voice, leaving: $0, at) }
        if how.volume == .overlap { #expect(middle == [1, 1]) }         // both at full level
        if how.volume == .cut { #expect(middle == [0, 1]) }             // the gradual kind has no say
    }

    /// "From the start" and "to the end" hold for the gradual kind too.
    @Test(arguments: Transition.lengths, [false, true]) func atTheEndsOnlyOneSongHasTheStem(bars: Int, gradual: Bool) {
        func heard(_ at: Double, _ u: Double) -> [Double] {
            let t = Transition(bars: bars, stems: Array(repeating: .init(at: at, gradual: gradual), count: 4))
            return [true, false].map { t.volume(leaving: $0, u) * t.level(.instruments, leaving: $0, u) }
        }
        for u in stride(from: 0.03, through: 0.9, by: 0.03) {
            #expect(heard(0, u) == [0, 1] && heard(1, u) == [1, 0] || u > 1 - 0.3 / Double(bars * 4), "\(u)")
        }
    }

    @Test func anInstantCutLeavesNoGap() {
        for hand in Transition.Handover.allCases {
            let t = Transition(bars: 8, volume: .cut, voice: hand, bass: hand)
            for u in stride(from: 0.0, to: 1, by: 0.1) { for stem in Stem.allCases { #expect(t.volume(leaving: true, u) * t.level(stem, leaving: true, u) == 1) } }
        }
    }

    @Test func theTransitionStartsWhereItIsPutOnBarLinesOfBothSongs() {
        var s = RemixSettings(); s.mode = .join; s.exit = 60; s.entry = 31
        let p = RemixPlan(a: a, b: b, settings: s), t = p.a.fadeOut!.lowerBound
        #expect(abs(p.a.source(at: t) - 60) <= 1.2 && abs(p.b.source(at: t) - 31) <= 0.94)
        for (track, bar) in [(p.a, 2.4), (p.b, 1.875)] {
            let n = (track.source(at: t) - track.downbeat) / bar
            #expect(abs(n - n.rounded()) < 1e-6)
        }
    }

    @Test func changingModeResetsVolumes() {
        var s = RemixSettings(); s.start.a.stems[0] = 0.2; s.moves = [Move(beat: 1, control: .init(side: .a, part: .fader), value: 0)]; s.mode = .voiceB
        #expect(s.start == .standard(.voiceB) && s.moves.isEmpty)
    }
}

struct RenderTests {
    /// Renders each song alone and compares where the clicks land.
    @Test(arguments: [(100.0, 120.0, 1.0), (140.0, 110.0, 1.0), (100.0, 104.0, 1.2), (128.0, 96.0, 0.85)])
    func beatsLineUpInTheRenderedAudio(bpmA: Double, bpmB: Double, speed: Double) throws {
        let a = try Synth.ready(bpm: bpmA, offset: 0.35, voice: true), b = try Synth.ready(bpm: bpmB, offset: 0.15, voice: false)
        var s = RemixSettings(); s.speed = speed; s.pitchFollowsSpeed = speed != 1
        let plan = RemixPlan(a: a.analysis, b: b.analysis, settings: s)
        func clicks(_ v: MixState) throws -> [Double] {
            s.start = v
            var x: [Float] = []
            try RemixExporter.render(a: a, b: b, settings: s) { buf in x += UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength)) }
            #expect(abs(Double(x.count) / mixSampleRate - plan.duration) < 0.01)
            let beat = 60 / plan.bpm, peak = x.map(abs).max()!
            #expect(peak > 0.05)
            // Energy centre of the clicks around each beat of the middle of the remix.
            return stride(from: 12, to: 32, by: 1).map { k in
                let c = Int(Double(k) * beat * mixSampleRate), w = Int(beat * 0.45 * mixSampleRate)
                var e = 0.0, m = 0.0
                for i in (c - w)..<(c + w) where i < x.count { let q = Double(x[i] * x[i]); e += q; m += q * Double(i - c) }
                return m / max(e, 1e-12) / mixSampleRate
            }
        }
        let va = try clicks(.init(a: .init(stems: [1, 0, 0, 0]), b: .init(stems: [0, 0, 0, 0])))
        let vb = try clicks(.init(a: .init(stems: [0, 0, 0, 0]), b: .init(stems: [0, 1, 0, 0])))
        let gap = zip(va, vb).map { $0 - $1 }
        let mean = gap.reduce(0, +) / Double(gap.count)
        print("ALIGN", bpmA, bpmB, speed, "mean", mean, "max", gap.map(abs).max()!, "abs", vb[0])
        #expect(abs(mean) < 0.015)
        #expect(gap.map(abs).max()! < 0.03)
    }
}

struct MP3Tests {
    @Test func exportsAPlayableMP3ThatMatchesTheMix() async throws {
        let a = try Synth.ready(bpm: 100, offset: 0.35, voice: true), b = try Synth.ready(bpm: 120, offset: 0.15, voice: false)
        let url = FileManager.default.temporaryDirectory.appending(path: "별빛 × Moonlight \(UUID().uuidString.prefix(4)).mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        try await RemixExporter.export(a: a, b: b, settings: .init(), to: url) { _ in }
        var mix: [Float] = []
        try RemixExporter.render(a: a, b: b, settings: .init()) { mix += UnsafeBufferPointer(start: $0.floatChannelData![0], count: Int($0.frameLength)) }

        let file = try AVAudioFile(forReading: url)
        #expect(file.fileFormat.settings[AVFormatIDKey] as? UInt32 == kAudioFormatMPEGLayer3)
        #expect(abs(Double(file.length - Int64(mix.count))) < 2400)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let out = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        // Same audio, allowing for the codec's fixed delay.
        let from = mix.count / 3, n = 44_100 * 3
        let best = (-2400...2400).map { lag -> Float in
            var ab: Float = 0, aa: Float = 0, bb: Float = 0
            for i in stride(from: from, to: from + n, by: 3) { let x = mix[i], y = out[i + lag]; ab += x * y; aa += x * x; bb += y * y }
            return ab / (aa * bb).squareRoot()
        }.max()!
        #expect(best > 0.98, "correlation \(best)")
        let title = try await AVURLAsset(url: url).load(.metadata).first { $0.commonKey == .commonKeyTitle }?.load(.stringValue)
        #expect(title == url.deletingPathExtension().lastPathComponent)
    }

    @Test func licenseTextShipsWithTheApp() throws {
        #expect(try LicensesView.lameLicense().contains("GNU LIBRARY GENERAL PUBLIC LICENSE"))
    }
}

struct SplitterTests {
    /// Bass note, held chord and noise hits, each with a known original.
    @Test func separatesDrumsBassAndInstrumentsAndLosesNothing() throws {
        let n = 44_100 * 12, sr = mixSampleRate
        var bass = [Float](repeating: 0, count: n), chord = bass, hits = bass
        var rng = SystemRandomNumberGenerator()
        for i in 0..<n {
            let t = Double(i) / sr
            bass[i] = Float(sin(2 * .pi * (t.truncatingRemainder(dividingBy: 4) < 2 ? 65.4 : 98) * t) * 0.2)
            chord[i] = Float([392.0, 523.25, 659.25, 1318.5].reduce(0) { $0 + sin(2 * .pi * $1 * t) } * 0.06)
            let u = t.truncatingRemainder(dividingBy: 0.5)
            hits[i] = Float(Double.random(in: -1...1, using: &rng) * exp(-u * 45) * 0.5)
        }
        let mix = try Synth.stem((0..<n).map { bass[$0] + chord[$0] + hits[$0] })
        let urls = (0..<3).map { _ in FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
        defer { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
        try BackingSplitter.split(mix, instruments: urls[0], bass: urls[1], drums: urls[2]) { _ in }
        let parts = try urls.map(StemFile.init(url:))
        func match(_ s: StemFile, _ x: [Float]) -> Float {
            var ab: Float = 0, aa: Float = 0, bb: Float = 0
            for i in 44_100..<(n - 44_100) { let y = s.left(i); ab += x[i] * y; aa += x[i] * x[i]; bb += y * y }
            return ab / (aa * bb).squareRoot()
        }
        let scores = [match(parts[0], chord), match(parts[1], bass), match(parts[2], hits)]
        print("SPLIT", scores)
        #expect(scores.allSatisfy { $0 > 0.9 }, "\(scores)")
        let worst = stride(from: 0, to: n, by: 97).map { abs(parts[0].left($0) + parts[1].left($0) + parts[2].left($0) - mix.left($0)) }.max()!
        #expect(worst < 0.001)
    }
}

struct MoveTests {
    let drums = Control(side: .b, part: .stem(.drums)), knob = Control(side: .a, part: .effect)

    @Test func recordedMovesApplyFromTheirBeatOn() {
        var s = RemixSettings()
        s.record(drums, 0, at: 8); s.record(drums, 1, at: 16); s.record(knob, 0.5, at: 12)
        let c = DeckCurve(s, side: .b, bpm: 120)
        #expect([3.9, 4.1, 7.9, 8.1].map { c.state(at: $0)[drums.part] } == [1, 0, 0, 1])
        s.set(drums, to: 0)
        #expect(s.moves.map(\.control) == [knob] && s.start.b.stems[3] == 0)
    }

    @Test func aNewTakeReplacesTheOldOne() {
        var s = RemixSettings()
        for b in 0..<8 { s.record(knob, 1, at: Double(b)) }
        s.record(knob, -1, at: 1.5)
        s.record(knob, -0.5, at: 4.5, since: 1.5)
        #expect(s.moves.map(\.beat) == [0, 1, 1.5, 4.5, 5, 6, 7])
    }

    /// Mutes, faders and filters recorded partway through have to be in the exported audio.
    @Test func movesAreAudibleInTheRender() throws {
        let a = try Synth.ready(bpm: 120, offset: 0.1, voice: true), b = try Synth.ready(bpm: 120, offset: 0.1, voice: false)
        func levels(_ s: RemixSettings) throws -> [Double] {
            var x: [Float] = []
            try RemixExporter.render(a: a, b: b, settings: s) { x += UnsafeBufferPointer(start: $0.floatChannelData![0], count: Int($0.frameLength)) }
            return [6..<9, 11..<14].map { r in let w = x[(r.lowerBound * 44_100)..<(r.upperBound * 44_100)]; return Double(w.reduce(0) { $0 + $1 * $1 } / Float(w.count)).squareRoot() }
        }
        var s = RemixSettings()
        s.start.a.stems = [0, 0, 0, 0]
        let plain = try levels(s)
        #expect(plain[0] > 0.01 && abs(plain[1] / plain[0] - 1) < 0.1)
        s.record(.init(side: .b, part: .stem(.instruments)), 0, at: 20)     // 10 s
        let muted = try levels(s)
        #expect(abs(muted[0] / plain[0] - 1) < 0.05 && muted[1] < plain[1] * 0.001)
        s.moves = []; s.record(.init(side: .b, part: .effect), -1, at: 20)   // 1.5 kHz clicks under a 150 Hz low-pass
        let filtered = try levels(s)
        #expect(abs(filtered[0] / plain[0] - 1) < 0.05 && filtered[1] < plain[1] * 0.2, "\(filtered) \(plain)")
        for e in [Effect.echo, .space, .crush] {
            s.effectB = e
            let wet = try levels(s)
            #expect(abs(wet[0] / plain[0] - 1) < 0.05 && abs(wet[1] / plain[1] - 1) > 0.05 && wet[1] < 0.5, "\(e) \(wet) \(plain)")
        }
    }
}

struct DeckTests {
    let x = SongAnalysis(bpm: 100, firstDownbeat: 0.3, key: .init(tonic: 0, isMinor: false), voiceStart: 10, loudness: 0.16, duration: 200)
    let y = SongAnalysis(bpm: 120, firstDownbeat: 0.1, key: .init(tonic: 0, isMinor: false), voiceStart: 10, loudness: 0.16, duration: 200)

    @Test func jumpsMoveOneSongAndTheEndFollows() {
        var s = RemixSettings()
        let plain = RemixPlan(a: x, b: y, settings: s)
        s.perform(.b, at: 40, running: true, shift: 100, keepingLater: false)      // 20 s
        let p = RemixPlan(a: x, b: y, settings: s)
        #expect(p.a == plain.a && p.layout == plain.layout)
        #expect(p.b.source(at: 19.9) == plain.b.source(at: 19.9) && abs(p.b.source(at: 21) - plain.b.source(at: 21) - 100) < 1e-9)
        #expect(abs(p.duration - plain.b.output(at: 100)) < 1e-9 && p.duration < plain.duration)
        s.fineNudge = 0.02; s.speed = 1.1      // still the same moment of the song at the same beat
        let q = RemixPlan(a: x, b: y, settings: s)
        #expect(abs(q.b.source(at: 41 * 60 / q.bpm) - p.b.source(at: 20.5)) < 1e-6)
    }

    @Test func performingDecidesTheRestUnlessLaterMovesAreKept() {
        var s = RemixSettings()
        s.perform(.a, at: 8, running: false, keepingLater: false)
        s.perform(.a, at: 16, running: true, shift: 2, keepingLater: false)
        var kept = s
        kept.perform(.a, at: 4, shift: 1, keepingLater: true)
        #expect(kept.jumps.map(\.beat) == [4, 16] && kept.moves.map(\.beat) == [8, 16])
        s.perform(.a, at: 4, running: false, keepingLater: false)
        #expect(s.jumps.isEmpty && s.moves.map(\.beat) == [4])
        let c = DeckCurve(kept, side: .a, bpm: 120)
        #expect(c.stopped(at: 3) == nil && c.stopped(at: 6) == 4 && c.stopped(at: 9) == nil)
        s.clearPerformance(.a)
        #expect(s.moves.isEmpty && s.jumps.isEmpty)
    }

    /// What is under the playhead stays put while a deck is stopped, and goes on from there.
    @Test func aStoppedDeckStandsStill() {
        var s = RemixSettings()
        s.perform(.b, at: 40, running: false, keepingLater: false)
        func seen(_ now: Double) -> Double {
            let p = RemixPlan(a: x, b: y, settings: s)
            return p.b.place(DeckCurve(s, side: .b, bpm: p.bpm), at: now)
        }
        let p = RemixPlan(a: x, b: y, settings: s), beat = 60 / p.bpm, stop = p.b.source(at: 40 * beat)
        for later in [0.0, 1, 7.3] { #expect(abs(seen(40 * beat + later) - stop) < 1e-9) }
        s.perform(.b, at: 50, running: true, shift: -10 * beat * p.b.rate, keepingLater: false)
        #expect(abs(seen(50 * beat) - stop) < 1e-9 && abs(seen(52 * beat) - stop - 2 * beat * p.b.rate) < 1e-9)
        // Moved while it stands still: it waits at the new place.
        s.perform(.b, at: 60, running: false, keepingLater: false)
        s.perform(.b, at: 64, running: false, shift: 30, keepingLater: false)
        let there = RemixPlan(a: x, b: y, settings: s).b.source(at: 64 * beat)
        #expect(abs(seen(64 * beat) - there) < 1e-9 && abs(seen(70 * beat) - there) < 1e-9 && seen(63 * beat) < there - 20)
    }

    @Test func bothDecksPlayFromTheFirstSecondToTheLast() {
        var s = RemixSettings(); s.mode = .decks
        let p = RemixPlan(a: x, b: y, settings: s)
        #expect(abs(p.a.output(at: p.a.downbeat) - p.b.output(at: p.b.downbeat)) < 1e-9)
        #expect(p.a.source(at: 0) <= 1e-9 && p.b.source(at: 0) <= 1e-9 && max(p.a.source(at: 0), p.b.source(at: 0)) > -1e-9)
        #expect(abs(p.duration - max(p.a.output(at: 200), p.b.output(at: 200))) < 1e-9)
        s.perform(.a, at: 20, running: false, keepingLater: false)       // the end is that of what still plays
        s.perform(.b, at: 40, running: true, shift: 50, keepingLater: false)
        let q = RemixPlan(a: x, b: y, settings: s)
        #expect(abs(q.b.source(at: q.duration) - 200) < 1e-6)
    }

    @Test func withoutQuantizeThePassageIsWhereItWasPut() {
        var s = RemixSettings(); s.mode = .join; s.exit = 60.7; s.entry = 31.3
        func at() -> (Double, Double) { let p = RemixPlan(a: x, b: y, settings: s), t = p.a.fadeOut!.lowerBound; return (p.a.source(at: t), p.b.source(at: t)) }
        let bars = ((at().0 - 0.3) / 2.4, (at().1 - 0.1) / 2)
        #expect(abs(bars.0 - bars.0.rounded()) < 1e-6 && abs(bars.1 - bars.1.rounded()) < 1e-6)
        s.quantize = false
        #expect(abs(at().0 - 60.7) < 1e-6 && abs(at().1 - 31.3) < 1e-6)
    }

    @Test func aDeckStartedByHandIsHeardOutsideTheCrossfade() {
        var s = RemixSettings(); s.mode = .join
        let fade = RemixPlan(a: x, b: y, settings: s).b.fadeIn!, beat = (fade.lowerBound - 10) * 100 / 60
        s.perform(.b, at: beat, running: true, shift: 0, keepingLater: false)
        s.perform(.a, at: beat, running: true, shift: 0, keepingLater: false)
        let p = RemixPlan(a: x, b: y, settings: s)
        #expect(p.b.fade(at: fade.lowerBound - 11) == 0 && p.b.fade(at: fade.lowerBound - 9) == 1)
        #expect(p.a.fade(at: fade.upperBound + 1) < 1e-9)      // song A still leaves on time
    }

    /// The song changes pitch every ten seconds, so the render tells which part is playing.
    @Test func cuesAndStopsAreInTheRender() throws {
        let n = 60 * 44_100
        var tone = [Float](repeating: 0, count: n)
        for i in 0..<n { tone[i] = Float(sin(2 * .pi * 400 * Double(1 + i / 441_000) * Double(i) / 44_100) * 0.3) }
        let quiet = try Synth.stem([Float](repeating: 0, count: n)), loud = try Synth.stem(tone)
        let info = SongAnalysis(bpm: 120, firstDownbeat: 0, key: .init(tonic: 0, isMinor: false), voiceStart: 0, loudness: 0.16, duration: 60)
        func song(_ s: [StemFile]) -> Song { Song(title: "t", stems: s, analysis: info, folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)) }
        var s = RemixSettings()
        s.perform(.b, at: 10, running: true, shift: 35, keepingLater: false)       // 5 s → song second 40
        s.perform(.b, at: 16, running: false, keepingLater: false)                 // 8 s, at song second 43
        s.perform(.b, at: 20, running: true, shift: -5, keepingLater: false)       // 10 s → song second 5
        var out: [Float] = []
        try RemixExporter.render(a: song([quiet, quiet, quiet, quiet]), b: song([quiet, loud, quiet, quiet]), settings: s) {
            out += UnsafeBufferPointer(start: $0.floatChannelData![0], count: Int($0.frameLength))
        }
        func pitch(_ from: Double, _ to: Double) -> Double {
            let w = out[Int(from * 44_100)..<Int(to * 44_100)]
            return Double(zip(w, w.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count) / (to - from)
        }
        #expect(abs(pitch(3, 4.8) - 400) < 5 && abs(pitch(5.3, 7.8) - 2000) < 5 && abs(pitch(10.3, 14.8) - 400) < 5 && abs(pitch(15.3, 17) - 800) < 5)
        #expect(out[Int(8.3 * 44_100)..<Int(9.8 * 44_100)].allSatisfy { abs($0) < 0.001 })
        #expect(out.allSatisfy { abs($0) < 1 })
    }
}

struct CourseTests {
    @Test func takesKeepWhatWasPlayed() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        let buffer = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: 4410)!
        buffer.frameLength = 4410
        for c in 0..<2 { for i in 0..<4410 { buffer.floatChannelData![c][i] = Float(sin(2 * .pi * 440 * Double(i) / 44_100)) * 0.3 } }
        let short = try TakeRecorder(url: url)
        for _ in 0..<5 { short.add(buffer) }
        #expect(try !short.finish() && !FileManager.default.fileExists(atPath: url.path))
        let take = try TakeRecorder(url: url)
        for _ in 0..<30 { take.add(buffer) }
        #expect(try take.finish())
        take.add(buffer)    // late buffers are ignored
        #expect(abs(Double(try AVAudioFile(forReading: url).length) / 44_100 - 3) < 0.06)
    }

    @MainActor @Test func eachScreenKeepsItsOwnMix() {
        let studio = RemixStudio(), first = studio.screen
        studio.show(.performance)
        studio.setBPM(.a, to: 111)
        studio.set(Control(side: .a, part: .fader), to: 0.5)
        studio.settings.start.a.fader = 0.5
        studio.show(.passing)
        #expect(studio.settings.mode == .join && studio.settings.start.a.fader == 1 && studio.settings.bpmA == 111)
        studio.settings.exit = 50
        studio.show(.performance)
        #expect(studio.settings.mode != .join && studio.settings.start.a.fader == 0.5 && studio.settings.exit == nil)
        studio.show(.passing)
        #expect(studio.settings.exit == 50)
        studio.show(first)
    }

    @MainActor @Test func theCourseFollowsWhatIsDoneAndPutsEverythingBack() async throws {
        let studio = RemixStudio(), start = (studio.screen, studio.settings)
        studio.startCourse(at: .drumsOff)
        var ready: Date?        // both ticks stay on screen for a second
        for _ in 0..<6000 where studio.course == nil {
            if ready == nil, studio.isReady { ready = Date(); #expect(!studio.isOpen) }
            try await Task.sleep(for: .milliseconds(10))
        }
        let held = Date().timeIntervalSince(try #require(ready))
        #expect(held > 0.9 && held < 1.6 && studio.isOpen, "\(held)")
        #expect(studio.course == .drumsOff && studio.isReady && !studio.courseAchieved)
        let a = try #require(studio.songA), b = try #require(studio.songB), plan = try #require(studio.plan)
        #expect(abs(a.analysis.bpm - 124) < 0.1 && abs(b.analysis.bpm - 127) < 0.1 && plan.a.semitones == 0 && plan.b.semitones == 0)
        #expect(studio.settings.cuesA[1] != nil && plan.duration > 60)
        let bar = 240 / plan.bpm, off = plan.b.downbeat / bar
        #expect(abs(off - off.rounded()) < 0.02, "\(plan.b.downbeat)")     // it was cut on a bar line
        // Laid over each other, the kicks of both fall together from start to end.
        for (song, track) in [(a, plan.a), (b, plan.b)] {
            let drums = song.stems[Stem.drums.rawValue], rate = mixSampleRate / 2
            let mono = (0..<(drums.frames / 2)).map { (drums.left(2 * $0) + drums.right(2 * $0) + drums.left(2 * $0 + 1) + drums.right(2 * $0 + 1)) / 4 }
            let length = 60 / song.analysis.bpm, hop = Double(SongAnalyzer.hop) / rate
            let beats = stride(from: track.downbeat, to: song.analysis.duration, by: length).map { ($0 - 512 / rate) / hop }.filter { $0 >= 0 }
            let astray = try #require(BeatStraightener.wander(SongAnalyzer.onsets(mono, maxBin: 6), beats))
            #expect(astray < 0.08, "\(song.title) \(astray)")
        }
        // Whatever is pressed, there is something to hear: both drums play all through.
        for (song, track) in [(a, plan.a), (b, plan.b)] {
            for t in stride(from: 1.0, to: plan.duration - 4, by: 2) {
                #expect(song.waves[Stem.drums.rawValue].peak(from: track.source(at: t), to: track.source(at: t + 2)) > 0.2, "\(song.title) \(t)")
            }
        }
        studio.set(Control(side: .a, part: .stem(.drums)), to: 0)
        #expect(studio.courseAchieved)
        studio.showCourse(.drumsOn)
        #expect(!studio.courseAchieved && studio.settings.start.a.stems == [1, 1, 1, 0])
        studio.set(Control(side: .b, part: .stem(.drums)), to: 1)
        #expect(studio.courseAchieved)
        studio.showCourse(.cue)
        #expect(!studio.courseAchieved)
        studio.hotCue(.a, 1)
        #expect(studio.courseAchieved)
        studio.showCourse(.deck)
        #expect(!studio.courseAchieved && studio.settings.jumps.isEmpty)
        studio.toggleDeck(.a)
        #expect(studio.courseAchieved)
        studio.showCourse(.effect)
        #expect(!studio.courseAchieved)
        studio.set(Control(side: .a, part: .effect), to: -0.6)
        #expect(studio.courseAchieved)
        studio.goHome()     // not out of a lesson
        #expect(studio.isOpen && !studio.isResting)
        // Correcting a tempo stretches that song onto the other; nil brings the detected one back.
        let before = try #require(studio.plan)
        studio.setBPM(.b, to: 120)
        #expect(studio.bpm(.b) == 120 && abs(studio.plan!.b.rate - before.bpm / 120) < 0.002 && studio.plan!.bpm == before.bpm)
        // The remix takes its tempo from the song that is not fitted, until one is chosen by hand.
        #expect(studio.tempoBase == .a && abs(studio.heardBPM(.b) - before.bpm) < 0.01 && studio.heardBPM(.a) == studio.bpm(.a))
        studio.settings.targetBPM = 130
        #expect(studio.tempoBase == nil && abs(studio.heardBPM(.a) - 130) < 0.01 && abs(studio.heardBPM(.b) - 130) < 0.01)
        studio.stepRemixBPM(1)
        #expect(abs(studio.plan!.bpm - 131) < 0.01)
        studio.setRemixBPM(to: nil)
        #expect(studio.tempoBase == .a && studio.plan!.bpm == before.bpm)
        studio.stepRemixBPM(-1)
        #expect(abs(studio.plan!.bpm - (before.bpm.rounded() - 1)) < 0.01 && studio.tempoBase == nil)
        studio.setRemixBPM(to: 999)
        #expect(abs(studio.plan!.bpm - 220) < 0.01)
        studio.setRemixBPM(to: nil)
        studio.setBPM(.b, to: 999)
        #expect(studio.bpm(.b) == 240)
        studio.setBPM(.b, to: nil)
        #expect(studio.plan == before)
        // Passing one song on to the next.
        studio.startCourse(at: .listen)
        #expect(studio.screen == .passing && !studio.courseAchieved && !studio.isPlaying)
        studio.previewTransition()
        #expect(studio.courseAchieved && studio.isPreviewing)
        let ways: [(CourseStep, (RemixStudio) -> Void)] = [
            (.leave, { s in s.edit { $0.exit = 20 } }), (.enter, { s in s.edit { $0.entry = 30 } }),
            (.length, { s in s.shape { $0.bars = 2 } }), (.feel, { for p in [Transition.Preset.echo, .rise, .cut] { $0.choose(p) } })]
        for (step, act) in ways {
            studio.showCourse(step)
            #expect(!studio.courseAchieved && studio.isPreviewing, "\(step)")
            act(studio)
            #expect(studio.courseAchieved, "\(step)")
        }
        // One feel pressed again and again is still one; a new start counts from nothing.
        studio.showCourse(.feel)
        for p in [Transition.Preset.fade, .fade, .fade, .blend] { studio.choose(p) }
        #expect(studio.courseFeels == [.fade, .blend] && !studio.courseAchieved && studio.settings.preset == .blend)
        studio.choose(.echo)
        #expect(studio.courseAchieved)
        #expect(CourseStep.save.next == nil && CourseStep.listen.previous == nil && CourseStep.keep.next == nil)
        // Another length is still the same feel, another bass is not.
        studio.shape { $0.bars = 8 }
        #expect(studio.chosenPreset == .echo && studio.plan!.a.transition!.bars == 8)
        studio.shape { $0.bass = .gradual }
        #expect(studio.chosenPreset == nil)
        studio.pause()
        // Every feel, rendered: always something to hear on the way over, and nothing louder than full scale.
        var base = studio.settings
        base.custom = nil
        let around = try await withThrowingTaskGroup(of: (Transition.Preset, Float, Float).self) { group in
            for preset in Transition.Preset.allCases {
                var s = base; s.preset = preset
                group.addTask { [s] in
                    let fade = RemixPlan(a: a.analysis, b: b.analysis, settings: s).a.fadeOut!
                    var n = 0, sum: Float = 0, count = 0, quietest = Float.infinity, peak: Float = 0
                    try RemixExporter.render(a: a, b: b, settings: s) { buffer in
                        let x = buffer.floatChannelData![0]
                        for i in 0..<Int(buffer.frameLength) {
                            let t = Double(n) / mixSampleRate; n += 1
                            peak = max(peak, abs(x[i]))
                            guard t > fade.lowerBound - 2, t < fade.upperBound + 2 else { continue }
                            sum += x[i] * x[i]; count += 1
                            if count == 22_050 { quietest = min(quietest, (sum / 22_050).squareRoot()); sum = 0; count = 0 }
                        }
                    }
                    return (preset, quietest, peak)
                }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        for (preset, quietest, peak) in around {
            print("PASSAGE \(preset) quietest \(quietest) peak \(peak)")
            #expect(quietest > 0.015 && peak <= 1.01, "\(preset): \(quietest), \(peak)")
        }
        studio.endCourse()
        #expect(studio.course == nil && !studio.isReady && !studio.isPlaying && studio.settings == start.1 && studio.screen == start.0)
        // The same two songs to mix freely: no steps, no pitch changes, on both screens, and never a file.
        studio.startPractice()
        #expect(studio.isOpen && studio.isPractice && studio.course == nil && studio.screen == start.0 && studio.settings.cuesA[1] != nil)
        for screen in [RemixStudio.Screen.performance, .passing] {
            studio.show(screen)
            #expect(studio.plan!.a.semitones == 0 && studio.plan!.b.semitones == 0 && studio.settings.mode == (screen == .passing ? .join : .decks))
        }
        // A cue is where the deck goes: within half a beat, or exactly there without quantize.
        studio.show(.performance)
        let cue = try #require(studio.settings.cuesA[1]), half = 30 * studio.plan!.a.rate / studio.plan!.bpm, was = studio.settings
        func phase(_ side: Side) -> Double {
            let p = studio.plan!, t = side == .a ? p.a : p.b
            let beats = (t.place(DeckCurve(studio.settings, side: side, bpm: p.bpm), at: 7.77) - t.downbeat) / (60 * t.rate / p.bpm)
            return beats - beats.rounded(.down)
        }
        func apart() -> Double { let d = abs(phase(.a) - phase(.b)); return min(d, 1 - d) }
        for on in [true, false] {
            studio.settings = was
            studio.setQuantize(on)
            studio.seek(to: 7.77)
            studio.moveDeck(.a, to: cue)
            #expect(abs(studio.position(.a) - cue) <= (on ? half + 1e-6 : 1e-6), "\(on) \(studio.position(.a)) \(cue)")
            if on { #expect(apart() < 1e-6) }
        }
        studio.setQuantize(true)            // the other deck then joins the one that was put anywhere
        studio.moveDeck(.b, to: 40)
        #expect(apart() < 1e-6 && abs(studio.position(.b) - 40) < 0.3)
        studio.hotCue(.a, 1)
        #expect(studio.isPlaying && abs(studio.position(.a) - cue) < half + 0.3)
        studio.pause()
        studio.settings = was
        studio.show(.passing)
        let passage = studio.passage(.a)!.lowerBound
        studio.setQuantize(false)
        #expect(abs(studio.passage(.a)!.lowerBound - passage) < 1e-6)       // switching it off moves nothing
        studio.putPassage(.a, at: passage + 0.37)
        #expect(abs(studio.passage(.a)!.lowerBound - passage - 0.37) < 1e-6)
        studio.setQuantize(true)
        #expect(abs(studio.passage(.a)!.lowerBound - passage) < 1e-6)
        studio.export()
        #expect(studio.exportProgress == nil && studio.alert != nil)
        studio.alert = nil
        studio.toggleRecording()
        #expect(!studio.isRecording && !studio.isPlaying && studio.alert != nil)
        studio.edit { $0.exit = 20 }
        let mine = studio.settings
        studio.startCourse(at: .play)       // a lesson in between leaves it alone
        studio.endCourse()
        #expect(studio.isOpen && studio.isPractice && studio.settings == mine)
        studio.goHome(); studio.resume()
        #expect(studio.isOpen && studio.settings == mine)
        studio.show(start.0)
    }
}

struct ToneTests {
    @Test(arguments: CueTone.allCases) func everySetHasItsPictureAndIcon(tone: CueTone) {
        #expect(UIImage(named: tone.blend) != nil)
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        let others = icons?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
        if let icon = tone.icon { #expect(others[icon] != nil) } else { #expect(icons?["CFBundlePrimaryIcon"] != nil) }
    }
}

/// Everything written or pressed has to be readable in both modes, in every colour set.
struct ContrastTests {
    private func luminance(_ c: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: nil)
        let l = [r, g, b].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
    }
    private func contrast(_ a: Color, _ b: Color, _ mode: UIUserInterfaceStyle) -> Double {
        let t = UITraitCollection(userInterfaceStyle: mode), x = luminance(UIColor(a).resolvedColor(with: t)), y = luminance(UIColor(b).resolvedColor(with: t))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark]) func textStandsOut(mode: UIUserInterfaceStyle) {
        for ground in [Color("Paper"), Color(.secondarySystemGroupedBackground), Color(.systemGroupedBackground)] {
            for text in [Color.primary, .soft, Color("AccentColor"), .record, .good] { #expect(contrast(text, ground, mode) >= 4.5, "\(text) on \(ground)") }
        }
        for fill in [Color("AccentColor"), .record, .good] { #expect(contrast(.onAccent, fill, mode) >= 4.5, "on \(fill)") }
    }

    @Test(arguments: CueTone.allCases, [UIUserInterfaceStyle.light, .dark]) func everySetIsReadable(tone: CueTone, mode: UIUserInterfaceStyle) {
        for s in Stem.allCases { #expect(contrast(tone.ink(s), tone.color(s), mode) >= 4.5, "stem \(s)") }
        for i in 0..<4 { #expect(contrast(tone.ink(i), tone.color(i), mode) >= 4.5, "cue \(i)") }
        for s in Side.allCases { #expect(contrast(tone.ink(s), tone.color(s), mode) >= 4.5, "side \(s)") }
        guard mode == .dark else { return }     // on a light background the grey of what is off tells it apart
        let card = Color(.secondarySystemGroupedBackground)
        for c in Stem.allCases.map({ tone.color($0) }) + (0..<4).map({ tone.color($0) }) + Side.allCases.map({ tone.color($0) }) { #expect(contrast(c, card, mode) >= 2, "\(c)") }
    }
}

struct TempoBaseTests {
    @Test(arguments: RemixMode.allCases, Side.allCases) func eitherSongCanLead(mode: RemixMode, side: Side) {
        let a = SongAnalysis(bpm: 124, firstDownbeat: 0.4, key: .init(tonic: 9, isMinor: true), voiceStart: 10, loudness: 0.16, duration: 200)
        let b = SongAnalysis(bpm: 100, firstDownbeat: 0.2, key: .init(tonic: 2, isMinor: false), voiceStart: 15, loudness: 0.16, duration: 180)
        var s = RemixSettings(); s.mode = mode
        #expect(RemixPlan(a: a, b: b, settings: s).bpm == (mode == .voiceA || mode == .decks ? 100 : 124))
        s.base = side
        let p = RemixPlan(a: a, b: b, settings: s), own = side == .a ? p.a : p.b, other = side == .a ? p.b : p.a, bpm = side == .a ? 124.0 : 100
        #expect(p.bpm == bpm && own.rate == 1 && abs(other.rate * (side == .a ? 100 : 124) - bpm) < 1e-9)
        let bars = (p.a.output(at: p.a.downbeat) - p.b.output(at: p.b.downbeat)) / (240 / bpm)
        #expect(abs(bars - bars.rounded()) < 1e-6)      // still in time
        s.targetBPM = 110
        #expect(RemixPlan(a: a, b: b, settings: s).bpm == 110)
    }

    @MainActor @Test func aNameThatDiffersOnlyInCaseIsTaken() throws {
        try FileManager.default.createDirectory(at: RemixStudio.library, withIntermediateDirectories: true)
        let name = "Test " + UUID().uuidString, file = RemixStudio.library.appending(path: name.lowercased() + ".mp3")
        try Data([1]).write(to: file); defer { try? FileManager.default.removeItem(at: file) }
        #expect(RemixStudio.freeURL(name: name).lastPathComponent == name + " 2.mp3")
    }
}

struct WaveStyleTests {
    @Test func theColourTellsWhatItSays() {
        // Every choice comes back as itself, and whatever an older version stored is exactly one of them.
        for c in WaveColors.allCases { #expect(WaveColors(c.parts.layers, c.parts.coloring) == c) }
        #expect(WaveColors(.auto, .gradient) == .gradient && WaveColors(.always, .song) == .stems)
        #expect(WaveColors.allCases.filter { $0.isLayered(stems: true) != $0.isLayered(stems: false) } == [.standard])
        var look = WaveLook(layered: false, coloring: .loud, a: .primary, b: .primary, shape: .bars, size: 1, showsMuted: true, tone: .standard)
        #expect(look.step([0, 0.05, 0, 0]) == 0 && look.step([0.5, 0.4, 0.5, 0.6]) == WaveLook.steps - 1 && look.step([0, 0, 0, 0]) == 0)
        look.coloring = .depth
        #expect(look.step([0, 0, 0.5, 0.5]) == 0 && look.step([0.5, 0.1, 0, 0]) == WaveLook.steps - 1 && look.step([0, 0, 0, 0]) == 0)
        for tone in CueTone.allCases { #expect(tone.ramp.count == WaveLook.steps) }
    }
}

struct MixStoreTests {
    @Test func everySettingSurvivesTheFile() throws {
        var s = RemixSettings(); s.mode = .join
        s.moves = [Move(beat: 4.5, control: .init(side: .b, part: .stem(.bass)), value: 0), Move(beat: 8, control: .init(side: .a, part: .running), value: 1), Move(beat: 9, control: .init(side: .a, part: .effect), value: -0.123456789)]
        s.jumps = [Jump(beat: 16, side: .a, shift: -3.25)]; s.cuesA = [1, nil, 3.5, nil]; s.effectB = .crush
        s.preset = .rise; s.custom = Transition(bars: 16, volume: .overlap, voice: .both, bass: .gradual, colour: .sink); s.byStem = true; s.stems[2].at = 0.125
        s.exit = 100.1; s.entry = 7; s.targetBPM = 121; s.base = .b; s.bpmB = 127.03; s.keyA = .init(tonic: 3, isMinor: false); s.barShiftB = 2; s.matchKeys = false; s.semitonesA = -2; s.fineNudge = 0.01; s.quantize = false
        #expect(try JSONDecoder().decode(RemixSettings.self, from: JSONEncoder().encode(s)) == s)
        s.quantize = true       // as in files from before there was a choice
        let old = try JSONEncoder().encode(s)
        #expect(!String(decoding: old, as: UTF8.self).contains("isFree"))
        #expect(try JSONDecoder().decode(RemixSettings.self, from: old).quantize)
    }

    /// Save, forget everything, open again: the same mix, also after the mp3 was renamed.
    @MainActor @Test func aSavedRemixOpensAsItWas() async throws {
        let store = MixStore(folder: .temporaryDirectory.appending(path: "mixes-" + UUID().uuidString)), screen = UserDefaults.standard.string(forKey: "screen")
        defer { try? FileManager.default.removeItem(at: store.folder); UserDefaults.standard.set(screen, forKey: "screen") }
        func wait(_ studio: RemixStudio, _ done: () -> Bool) async throws {
            for _ in 0..<6000 where !done() && studio.alert == nil { try await Task.sleep(for: .milliseconds(10)) }
            try #require(done(), "A \(studio.slot(.a)), B \(studio.slot(.b)), open \(studio.isOpen), saving \(String(describing: studio.exportProgress)), \(studio.alert ?? "no alert")")
        }
        let songs = try ["Lost", "Come Here"].map { try #require(Bundle.main.url(forResource: $0, withExtension: "m4a")) }
        let studio = RemixStudio(store: store)
        studio.load(songs[0], into: .a); studio.load(songs[1], into: .b)
        try await wait(studio) { studio.isOpen }
        studio.show(.passing)
        studio.edit { $0.exit = 30; $0.byStem = true; $0.stems[0].at = 0.5; $0.targetBPM = 125 }
        studio.show(.performance)
        studio.edit { $0.start.b.fader = 0.4; $0.jumps = [Jump(beat: 32, side: .a, shift: 8)]; $0.cuesB[2] = 12.5 }
        let settings = studio.settings, plan = try #require(studio.plan)
        studio.export()
        try await wait(studio) { studio.exported != nil }
        var mp3 = try #require(studio.exported)
        defer { try? FileManager.default.removeItem(at: mp3) }
        let renamed = mp3.deletingLastPathComponent().appending(path: "renamed \(UUID().uuidString).mp3")
        try FileManager.default.moveItem(at: mp3, to: renamed); mp3 = renamed
        let mix = try #require(store.mixes(for: [mp3])[mp3])

        // With the songs still there it opens at once.
        studio.edit { $0.start.b.fader = 1 }
        studio.open(mix)
        #expect(studio.isOpen && studio.settings == settings && studio.plan == plan)

        let later = RemixStudio(store: store)
        later.open(mix)
        #expect(!later.isOpen && later.isLoading)
        try await wait(later) { later.isOpen }
        #expect(later.screen == .performance && later.settings == settings && later.plan == plan && later.songA?.title == studio.songA?.title)
        for s in Stem.allCases { #expect(later.songA!.waves[s.rawValue].power(from: 10, to: 20) == studio.songA!.waves[s.rawValue].power(from: 10, to: 20)) }
        later.show(.passing)
        #expect(later.settings.exit == 30 && later.settings.byStem && later.settings.targetBPM == 125)

        // Another song picked while one is being opened: a new mix, not the old settings on other songs.
        let third = RemixStudio(store: store)
        third.open(mix); third.load(songs[1], into: .a)
        #expect(third.isLoading && !third.isReady)
        if case .empty = third.slot(.b) {} else { Issue.record("B went on loading") }
        third.load(songs[0], into: .b)
        try await wait(third) { third.isOpen }
        #expect(third.settings.start.b.fader == 1 && third.settings.jumps.isEmpty)

        try store.delete(mp3)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: store.folder.path) == ["Songs"])
        mp3 = .temporaryDirectory.appending(path: "gone")
    }
}
