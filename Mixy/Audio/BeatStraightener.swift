import Foundation

/// Some songs speed up and slow down by a percent or so. No even grid fits those, and two of them cannot be
/// laid over each other, so they are played onto an even beat once, when they are opened.
enum BeatStraightener {
    /// Matching moments in the song (`from`) and in its straightened version (`to`), one per beat.
    struct Map { var from: [Double], to: [Double] }

    /// Writes the straightened song and returns true, or returns false when the song is even enough as it is.
    static func straighten(_ song: StemFile, to url: URL) throws -> Bool {
        let rate = mixSampleRate / 2
        let mono = (0..<(song.frames / 2)).map { (song.left(2 * $0) + song.right(2 * $0) + song.left(2 * $0 + 1) + song.right(2 * $0 + 1)) / 4 }
        guard let map = map(mono, rate: rate) else { return false }
        try render(song, map, to: url)
        return true
    }

    static func map(_ mono: [Float], rate: Double) -> Map? {
        func levelled(_ v: [Float]) -> [Float] { let m = max(v.reduce(0, +) / Float(max(v.count, 1)), 1e-9); return v.map { $0 / m } }
        let kick = SongAnalyzer.onsets(mono, maxBin: 6)
        // The kick leads: hi-hats and bass between the beats would pull the count half a beat off in quiet passages.
        let coarse = zip(levelled(SongAnalyzer.onsets(mono)), levelled(kick)).map { min($0 + 3 * $1, 24) }
        guard coarse.count > 1500 else { return nil }
        let fine = 4, step = Double(SongAnalyzer.hop) / rate / Double(fine)      // about 3 ms
        let flux = (0..<((coarse.count - 1) * fine)).map { i -> Float in
            let f = Float(i % fine) / Float(fine)
            return coarse[i / fine] * (1 - f) + coarse[i / fine + 1] * f
        }
        let read = SongAnalyzer.tempo(mono, rate: rate), period = 60 / read.bpm / step
        let shift = 512 / rate / step       // a frame's flux describes the middle of its window
        let even = stride(from: read.beat / step - shift, to: Double(flux.count), by: period).filter { $0 >= 0 }
        let wandering = wander(kick, even.map { $0 / Double(fine) })
        if let wandering, wandering < 0.12 { return nil }       // the kick keeps to an even beat from start to end
        let beats = smooth(track(flux, period: period), flux)
        guard beats.count > 32 else { return nil }

        // Close to an even beat already, or not really a beat at all: leave the song alone.
        guard strength(flux, beats) > 1.15 * strength(flux, even) else { return nil }
        // Straightening must not push part of the song off its own beat.
        if let after = wander(kick, beats.map { $0 / Double(fine) }), after > min(0.2, wandering ?? 1) { return nil }
        let mean = (beats.last! - beats[0]) / Double(beats.count - 1)
        guard zip(beats.dropFirst(), beats).allSatisfy({ abs(($0 - $1) / mean - 1) < 0.05 }) else { return nil }

        let from = beats.map { ($0 + shift) * step }
        let bpm = 60 / (mean * step), length = 60 / (abs(bpm - bpm.rounded()) < 0.5 ? bpm.rounded() : bpm)
        return Map(from: from, to: from.indices.map { from[0] + Double($0) * length })
    }

    /// How far the kick strays from its usual place between the beats, in beats, over stretches of 32 where it is
    /// clear; nil when there are too few of those.
    static func wander(_ kick: [Float], _ beats: [Double]) -> Double? {
        var places: [(x: Double, y: Double)] = []
        for a in stride(from: 0, to: beats.count - 32, by: 32) {
            var x = 0.0, y = 0.0, sum = 0.0, k = a
            for i in max(0, Int(beats[a]))..<max(0, min(kick.count, Int(beats[a + 32]))) {
                while k < a + 31, Double(i) >= beats[k + 1] { k += 1 }
                let angle = 2 * .pi * (Double(i) - beats[k]) / (beats[k + 1] - beats[k]), v = Double(kick[i])
                x += v * cos(angle); y += v * sin(angle); sum += v
            }
            let length = hypot(x, y)
            if length > 0.3 * sum, sum > 0 { places.append((x / length, y / length)) }
        }
        guard places.count >= 3 else { return nil }
        let usual = atan2(places.reduce(0) { $0 + $1.y }, places.reduce(0) { $0 + $1.x })
        return places.map { abs(remainder(atan2($0.y, $0.x) - usual, 2 * .pi)) / (2 * .pi) }.max()
    }

    /// Follows the beat from hit to hit, letting its length change only a little at a time.
    private static func track(_ flux: [Float], period: Double) -> [Double] {
        let near = Int(period * 0.94), far = Int((period * 1.06).rounded(.up))
        guard flux.count > 8 * far else { return [] }
        let cost = (near...far).map { Float(150 * pow(log(Double($0) / period), 2) * 10) }
        var total = flux, back = [Int](repeating: -1, count: flux.count)
        for i in far..<flux.count {
            var best = -Float.infinity
            for (k, c) in cost.enumerated() {
                let v = total[i - near - k] - c
                if v > best { best = v; back[i] = i - near - k }
            }
            total[i] += best
        }
        var i = (flux.count - far..<flux.count).max { total[$0] < total[$1] }!, out: [Double] = []
        while i >= 0 { out.append(Double(i)); i = back[i] }
        return out.reversed()
    }

    /// A straight line through the beats around each one, the clear hits counting most.
    private static func smooth(_ beats: [Double], _ flux: [Float]) -> [Double] {
        beats.indices.map { i in
            var w = 0.0, x = 0.0, y = 0.0, xx = 0.0, xy = 0.0
            for j in max(0, i - 10)...min(beats.count - 1, i + 10) {
                let d = Double(j - i), g = (1.1 - abs(d) / 10) * (0.1 + Double(flux[Int(beats[j])]))
                w += g; x += g * d; y += g * beats[j]; xx += g * d * d; xy += g * d * beats[j]
            }
            let below = w * xx - x * x
            return below == 0 ? beats[i] : (xx * y - x * xy) / below
        }
    }

    private static func strength(_ flux: [Float], _ beats: [Double]) -> Float {
        let v = beats.map { Int($0.rounded()) }.filter { flux.indices.contains($0) }.map { flux[$0] }
        return v.reduce(0, +) / Float(max(v.count, 1))
    }

    /// The change in speed is around one percent, too little to hear as a change in pitch.
    private static func render(_ song: StemFile, _ map: Map, to url: URL) throws {
        let taps = 32, phases = 512
        let table = (0...phases).flatMap { p -> [Float] in
            let h = (0..<taps).map { t -> Double in
                let x = Double(t - taps / 2 + 1) - Double(p) / Double(phases)
                return (abs(x) < 1e-9 ? 1 : sin(.pi * x) / (.pi * x)) * (0.5 + 0.5 * cos(.pi * x / Double(taps / 2)))
            }
            let sum = h.reduce(0, +)
            return h.map { Float($0 / sum) }
        }
        let last = map.from.count - 2
        var k = 0
        /// Where in the song the given moment of the straightened one comes from; asked in rising order.
        func source(_ t: Double) -> Double {
            while k < last, t >= map.to[k + 1] { k += 1 }
            return map.from[k] + (t - map.to[k]) * (map.from[k + 1] - map.from[k]) / (map.to[k + 1] - map.to[k])
        }
        let ending = Double(song.frames) / mixSampleRate
        let slope = (map.to[last + 1] - map.to[last]) / (map.from[last + 1] - map.from[last])
        let count = Int((map.to[last] + (ending - map.from[last]) * slope) * mixSampleRate)
        let writer = try StemWriter(url: url)
        var done = 0
        while done < count {
            try Task.checkCancellation()
            let n = min(16_384, count - done), first = done
            try writer.write(count: n) { i in
                let at = source(Double(first + i) / mixSampleRate) * mixSampleRate, whole = Int(at.rounded(.down))
                let row = Int((at - Double(whole)) * Double(phases) + 0.5) * taps, base = whole - taps / 2 + 1
                var l: Float = 0, r: Float = 0
                for t in max(0, -base)..<max(max(0, -base), min(taps, song.frames - base)) {
                    l += table[row + t] * song.left(base + t); r += table[row + t] * song.right(base + t)
                }
                return (l, r)
            }
            done += n
        }
        try writer.close()
    }
}
