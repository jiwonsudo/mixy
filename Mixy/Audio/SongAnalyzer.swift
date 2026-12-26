import Accelerate

struct MusicalKey: Equatable, Hashable, Codable {
    var tonic: Int          // 0 = C
    var isMinor: Bool
    static let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
    var name: String { Self.names[tonic] + (isMinor ? " 마이너" : " 메이저") }
    var shortName: String { Self.names[tonic] + (isMinor ? "m" : "") }
    /// Relative major, so A minor and C major count as the same key.
    var majorTonic: Int { isMinor ? (tonic + 3) % 12 : tonic }
    static let all = (0..<12).flatMap { [MusicalKey(tonic: $0, isMinor: false), MusicalKey(tonic: $0, isMinor: true)] }
}

struct SongAnalysis: Equatable, Codable {
    var bpm: Double
    var firstDownbeat: Double   // seconds, within the first bar
    var key: MusicalKey
    var voiceStart: Double      // seconds
    var loudness: Double        // RMS of the louder parts
    var duration: Double
    var sections: [Double] = [] // bar lines where the arrangement changes most, at most four
}

enum SongAnalyzer {
    /// `stems` in `Stem` order. `known`: for a song cut on a bar line, the bars its parts begin at; nothing is guessed then.
    static func analyze(song: StemFile, stems: [StemFile], partsAt known: [Int]? = nil) -> SongAnalysis {
        let rate = mixSampleRate / 2, mono = halfRate(song)
        let parts = stems.dropFirst().map(halfRate), read = tempo(mono, rate: rate)
        let (bpm, beat) = undoubled(read.bpm, read.beat, drums: parts[2], rate: rate)
        let levels = rms(song)
        let loud = levels.sorted()[min(levels.count - 1, levels.count * 3 / 4)]
        let bars = known.map { (first: beat, sections: $0.map { beat + Double($0) * 240 / bpm }) } ?? downbeat(parts, rate: rate, bpm: bpm, beat: beat)
        return SongAnalysis(bpm: bpm, firstDownbeat: bars.first,
                            key: Chroma(mono, rate: rate).key(), voiceStart: voiceStart(stems[0]),
                            loudness: Double(max(loud, 0.001)), duration: Double(song.frames) / mixSampleRate, sections: bars.sections)
    }

    /// A slow song with busy hi-hats can be read at twice its tempo. Then every other beat has no kick or snare.
    static func undoubled(_ bpm: Double, _ beat: Double, drums: [Float], rate: Double) -> (bpm: Double, beat: Double) {
        guard bpm > 130 else { return (bpm, beat) }
        let length = 60 / bpm, from = Int(0.03 * rate), count = Int(0.12 * rate)
        // Kick and snare are weighed separately: a kick carries far more energy than a snare.
        var smooth: Float = 0
        let low = drums.map { x -> Float in smooth += 0.04 * (x - smooth); return smooth }      // about 140 Hz
        let high = zip(drums.dropFirst(), drums).map { $0 - $1 }
        var energy = [0.0, 0.0]
        for band in [low, high] {
            var sum = [0.0, 0.0], i = 0
            while true {
                let start = Int((beat + Double(i) * length) * rate) - from
                if start + count > band.count { break }
                if start >= 0 { sum[i % 2] += Double(vDSP.sumOfSquares(band[start..<(start + count)])) }
                i += 1
            }
            let total = max(sum[0] + sum[1], 1e-12)
            energy[0] += sum[0] / total; energy[1] += sum[1] / total
        }
        let (weak, strong) = (energy.min()!, energy.max()!)
        guard strong > 0, weak < 0.15 * strong else { return (bpm, beat) }
        return (bpm / 2, energy[0] > energy[1] ? beat : beat + length)
    }

    private static func halfRate(_ s: StemFile) -> [Float] {
        (0..<(s.frames / 2)).map { (s.left(2 * $0) + s.right(2 * $0) + s.left(2 * $0 + 1) + s.right(2 * $0 + 1)) / 4 }
    }

    // MARK: Tempo

    static let hop = 256

    /// Spectral-flux onset strength, one value per `hop` samples.
    static func onsets(_ x: [Float], maxBin: Int = 512) -> [Float] {
        let fft = FFT(size: 1024)
        guard x.count > 1024 else { return [] }
        var previous = [Float](repeating: 0, count: 512), out: [Float] = []
        var start = 0
        while start + 1024 <= x.count {
            var mag = fft.magnitudes(x, at: start)
            var flux: Float = 0
            for k in 1..<maxBin {
                mag[k] = mag[k].squareRoot()   // mild compression: hi-hats must not rival the kick and snare
                flux += max(0, mag[k] - previous[k])
            }
            previous = mag
            out.append(out.isEmpty ? 0 : flux)
            start += hop
        }
        // Remove the local average so sustained loud parts do not dominate.
        let w = 43
        var prefix: [Float] = [0]
        for v in out { prefix.append(prefix.last! + v) }
        return out.indices.map { i in
            let a = max(0, i - w), b = min(out.count, i + w + 1)
            return max(0, out[i] - (prefix[b] - prefix[a]) / Float(b - a))
        }
    }

    static func tempo(_ x: [Float], rate: Double) -> (bpm: Double, beat: Double) {
        // The kick is quiet in broadband flux, so its band is levelled and added on its own.
        func levelled(_ v: [Float]) -> [Float] { let m = max(v.reduce(0, +) / Float(max(v.count, 1)), 1e-9); return v.map { $0 / m } }
        let flux = zip(levelled(onsets(x)), levelled(onsets(x, maxBin: 8))).map { $0 + $1 }, fps = rate / Double(hop)
        guard flux.count > 400 else { return (120, 0) }
        func auto(_ lag: Double) -> Double {
            let l = Int(lag), f = Float(lag - Double(l))
            guard l + 1 < flux.count else { return 0 }
            var s: Float = 0
            for i in 0..<(flux.count - l - 1) { s += flux[i] * (flux[i + l] * (1 - f) + flux[i + l + 1] * f) }
            return Double(s) / Double(flux.count - l)
        }
        var best = (score: -1.0, bpm: 120.0)
        for bpm in stride(from: 65.0, through: 190, by: 0.5) {
            let lag = fps * 60 / bpm
            let prior = exp(-0.5 * pow(log2(bpm / 118) / 0.7, 2))
            let score = (auto(lag) + 0.5 * auto(2 * lag) + 0.5 * auto(4 * lag)) * prior
            if score > best.score { best = (score, bpm) }
        }
        // Refine: the whole song has to line up with one grid, which pins the tempo to a few thousandths.
        func grid(_ bpm: Double) -> (Double, Double) {
            let period = fps * 60 / bpm, bins = 48
            var hist = [Double](repeating: 0, count: bins)
            for (i, v) in flux.enumerated() where v > 0 {
                let phase = (Double(i) / period).truncatingRemainder(dividingBy: 1) * Double(bins)
                let b = Int(phase), f = phase - Double(b)
                hist[b % bins] += Double(v) * (1 - f); hist[(b + 1) % bins] += Double(v) * f
            }
            let smooth = (0..<bins).map { hist[$0] + 0.5 * (hist[($0 + 1) % bins] + hist[($0 + bins - 1) % bins]) }
            let k = smooth.indices.max { smooth[$0] < smooth[$1] }!
            let a = smooth[(k + bins - 1) % bins], b = smooth[k], c = smooth[(k + 1) % bins]
            let offset = (a - 2 * b + c) == 0 ? 0 : 0.5 * (a - c) / (a - 2 * b + c)
            return (b, (Double(k) + offset) / Double(bins) * period / fps)
        }
        let seconds = Double(flux.count) / fps
        let fine = max(0.01, best.bpm * 0.01 / seconds)
        func refine(_ center: Double) -> (score: Double, bpm: Double, beat: Double) {
            var top = (score: -1.0, bpm: center, beat: 0.0)
            for bpm in stride(from: center - 0.8, through: center + 0.8, by: fine) {
                let (s, p) = grid(bpm)
                if s > top.score { top = (s, bpm, p) }
            }
            return top
        }
        var top = refine(best.bpm)
        // Off-beats can fool autocorrelation into reading 2/3 or 3/4 of the tempo. On the wrong grid the
        // beats scatter over several positions, so a clearly sharper related grid wins.
        for ratio in [2.0 / 3, 3.0 / 4, 4.0 / 3, 3.0 / 2] where (65...190).contains(best.bpm * ratio) {
            let other = refine(best.bpm * ratio)
            if other.score > 1.2 * top.score { top = other }
        }
        // Read at half speed, a fast song hides every other beat; if the hidden ones are strong too, count them.
        if top.bpm < 90 {
            let double = refine(top.bpm * 2)
            if double.score > 1.4 * top.score { top = double }
        }
        // Most pop is produced at a whole-number tempo.
        let whole = top.bpm.rounded(), (s, p) = grid(whole)
        if abs(whole - top.bpm) < 0.15, s > 0.95 * top.score { top = (s, whole, p) }
        // A frame's flux describes the audio around the centre of its window.
        let beatLength = 60 / top.bpm
        let beat = (top.beat + 512 / rate).truncatingRemainder(dividingBy: beatLength)
        return (top.bpm, beat < 0 ? beat + beatLength : beat)
    }

    /// Chooses which of the four beats starts the bar. `parts` are instruments, bass and drums.
    ///
    /// Chords and bass often move a beat early, so they only break ties. What decides is where sections begin
    /// (drums dropping in or out, for example), and that the snare falls on beats two and four.
    static func downbeat(_ parts: [[Float]], rate: Double, bpm: Double, beat: Double) -> (first: Double, sections: [Double]) {
        let length = 60 / bpm, beats = Int((Double(parts[0].count) / rate - beat) / length) - 1
        guard beats > 16 else { return (beat, []) }
        let start = (0..<beats).map { Int((beat + Double($0) * length) * rate) }, span = Int(length * rate)

        func level(_ x: [Float], _ from: Int, _ count: Int) -> Double {
            let r = max(0, from)..<max(0, min(x.count, from + count))
            return r.isEmpty ? 0 : Double(vDSP.rootMeanSquare(x[r]))
        }
        /// Share of the total that falls on each of the four beats.
        func share(_ v: [Double]) -> [Double] {
            var sum = [Double](repeating: 0, count: 4)
            for (i, x) in v.enumerated() { sum[i % 4] += x }
            let total = max(sum.reduce(0, +), 1e-12)
            return sum.map { $0 / total }
        }

        // Sections: how different the next eight beats are from the last eight, kept only at local peaks.
        var novelty = [Double](repeating: 0, count: beats)
        for x in parts {
            let raw = start.map { level(x, $0, span) }, floor = max((raw.max() ?? 0) * 0.02, 1e-6), db = raw.map { log10($0 + floor) }
            func mean(_ r: Range<Int>) -> Double { db[r].reduce(0, +) / Double(r.count) }
            for i in 4..<(beats - 4) { novelty[i] += abs(mean(i..<min(beats, i + 8)) - mean(max(0, i - 8)..<i)) }
        }
        // Small wobbles are not sections: a song without clear ones leaves this cue out.
        let borders = novelty.indices.map { i -> Double in
            let near = novelty[max(0, i - 6)..<min(beats, i + 7)].max()!
            return novelty[i] == near && near > 0.5 ? near * near : 0
        }
        let trust = min(1, borders.reduce(0, +) / 2), sections = share(borders).map { $0 * trust }

        // Snare: high-frequency energy in the drums right on the beat.
        let hit = Int(0.12 * rate), early = Int(0.03 * rate)
        let bright = zip(parts[2].dropFirst(), parts[2]).map { $0 - $1 }
        let snare = share(start.map { level(bright, $0 - early, hit) })

        /// How much the notes change from one beat to the next.
        func change(_ x: [Float]) -> [Double] {
            let fft = FFT(size: 8192), skip = Int(0.03 * rate)
            var last: [Double]?
            return share(start.map { s in
                guard s + skip + 8192 <= x.count else { return 0 }
                let mag = fft.magnitudes(x, at: s + skip)
                var c = [Double](repeating: 0, count: 12)
                for k in 13..<740 {      // 35 Hz ... 2 kHz
                    let note = Int((12 * log2(Double(k) * rate / 8192 / 440)).rounded()) + 69
                    c[note % 12] += Double(mag[k] * mag[k])
                }
                let norm = max(c.reduce(0, +), 1e-9)
                c = c.map { ($0 / norm).squareRoot() }
                defer { last = c }
                return last.map { 1 - zip($0, c).reduce(0) { $0 + $1.0 * $1.1 } } ?? 0
            })
        }
        let chords = change(parts[0]), bass = change(parts[1])

        let score = (0..<4).map { 3 * sections[$0] + 2 * (snare[($0 + 1) % 4] + snare[($0 + 3) % 4]) + chords[$0] + bass[$0] }
        let phase = score.indices.max { score[$0] < score[$1] }!

        var chosen: [Int] = []      // bars, the strongest changes first, no two close together
        for i in borders.indices.sorted(by: { borders[$0] > borders[$1] }) where borders[i] > 0 && chosen.count < 4 {
            let bar = Int((Double(i - phase) / 4).rounded())
            if bar >= 0, chosen.allSatisfy({ abs($0 - bar) >= 4 }) { chosen.append(bar) }
        }
        return (beat + Double(phase) * length, chosen.sorted().map { beat + Double(phase + 4 * $0) * length })
    }

    // MARK: Level

    /// RMS per 0.1 s.
    private static func rms(_ s: StemFile) -> [Float] {
        let n = Int(mixSampleRate / 10)
        return stride(from: 0, to: max(1, s.frames - n), by: n).map { start in
            var sum: Float = 0
            for i in stride(from: start, to: min(s.frames, start + n), by: 2) { let v = (s.left(i) + s.right(i)) / 2; sum += v * v }
            return (sum / Float(n / 2)).squareRoot()
        }
    }

    static func voiceStart(_ voice: StemFile) -> Double {
        let level = rms(voice), sorted = level.sorted()
        let threshold = max(0.004, sorted[sorted.count * 9 / 10] * 0.3)
        for i in level.indices where i + 8 <= level.count {
            if level[i] > threshold, level[i..<(i + 8)].filter({ $0 > threshold }).count >= 5 { return Double(i) / 10 }
        }
        return 0
    }
}

struct Chroma {
    private var frames: [[Double]] = []
    private let seconds: Double

    init(_ x: [Float], rate: Double) {
        let size = 8192, hop = 4096
        seconds = Double(hop) / rate
        let fft = FFT(size: size)
        let bins = (1..<(size / 2)).compactMap { k -> (Int, Int)? in
            let f = Double(k) * rate / Double(size)
            guard f > 100, f < 2000 else { return nil }
            let note = 12 * log2(f / 440) + 69
            guard abs(note - note.rounded()) < 0.35 else { return nil }
            return (k, Int(note.rounded()) % 12)
        }
        var start = 0
        while start + size <= x.count {
            let mag = fft.magnitudes(x, at: start)
            var c = [Double](repeating: 0, count: 12)
            for (k, pc) in bins where mag[k] > mag[k - 1] && mag[k] >= mag[k + 1] { c[pc] += Double(mag[k]).squareRoot() }
            let total = c.reduce(0, +)
            frames.append(total > 0 ? c.map { $0 / total } : c)
            start += hop
        }
    }

    func average(from: Double, to: Double) -> [Double] {
        let a = max(0, Int((from / seconds).rounded(.up))), b = min(frames.count, max(a + 1, Int(to / seconds)))
        guard a < b else { return [Double](repeating: 0, count: 12) }
        return (0..<12).map { pc in (a..<b).reduce(0) { $0 + frames[$1][pc] } / Double(b - a) }
    }

    func key() -> MusicalKey {
        let total = average(from: 0, to: .init(frames.count) * seconds)
        // Temperley key profiles.
        let major = [5, 2, 3.5, 2, 4.5, 4, 2, 4.5, 2, 3.5, 1.5, 4], minor = [5, 2, 3.5, 4.5, 2, 4, 2, 4.5, 3.5, 2, 1.5, 4]
        func correlation(_ key: MusicalKey) -> Double {
            let p = key.isMinor ? minor : major
            let mp = p.reduce(0, +) / 12, mt = total.reduce(0, +) / 12
            var num = 0.0, dp = 0.0, dt = 0.0
            for i in 0..<12 {
                let a = p[i] - mp, b = total[(i + key.tonic) % 12] - mt
                num += a * b; dp += a * a; dt += b * b
            }
            return num / max((dp * dt).squareRoot(), 1e-12)
        }
        return MusicalKey.all.max { correlation($0) < correlation($1) }!
    }
}

final class FFT {
    private let size: Int, dft: vDSP.DiscreteFourierTransform<Float>
    private let window: [Float], zeros: [Float]

    init(size: Int) {
        self.size = size
        dft = try! vDSP.DiscreteFourierTransform(count: size, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        zeros = [Float](repeating: 0, count: size)
    }

    func magnitudes(_ x: [Float], at start: Int) -> [Float] {
        let out = dft.transform(real: vDSP.multiply(window, x[start..<(start + size)]), imaginary: zeros)
        return vDSP.hypot(out.real[0..<(size / 2)], out.imaginary[0..<(size / 2)])
    }
}
