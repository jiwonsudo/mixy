import Accelerate

/// Splits a backing track into drums, bass and other instruments with signal processing alone.
/// Sustained notes form horizontal lines in a spectrogram and hits form vertical ones, so median filters
/// along each axis tell them apart. The three parts always add up to the backing.
enum BackingSplitter {
    static let size = 2048, hop = 512
    private static let timeSpan = 17, bandSpan = 17         // median lengths: about 0.2 s and 370 Hz
    private static let segment = 512 * 512

    static func split(_ backing: StemFile, instruments: URL, bass: URL, drums: URL, progress: (Double) -> Void) throws {
        let writers = try (StemWriter(url: instruments), StemWriter(url: bass), StemWriter(url: drums))
        let count = (backing.frames + segment - 1) / segment, batch = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
        var done = 0
        while done < count {
            try Task.checkCancellation()
            let n = min(batch, count - done), first = done
            var parts = [Part?](repeating: nil, count: n)
            parts.withUnsafeMutableBufferPointer { out in
                let slots = UncheckedSlots(base: out.baseAddress!)
                DispatchQueue.concurrentPerform(iterations: n) { i in
                    let start = (first + i) * segment
                    slots.base[i] = process(backing, start: start, length: min(segment, backing.frames - start))
                }
            }
            for i in 0..<n {
                let p = parts[i]!, start = (first + i) * segment
                try writers.2.write(count: p.drums.0.count) { (p.drums.0[$0], p.drums.1[$0]) }
                try writers.1.write(count: p.bass.0.count) { (p.bass.0[$0], p.bass.1[$0]) }
                try writers.0.write(count: p.bass.0.count) {
                    (backing.left(start + $0) - p.drums.0[$0] - p.bass.0[$0], backing.right(start + $0) - p.drums.1[$0] - p.bass.1[$0])
                }
            }
            done += n
            progress(Double(done) / Double(count))
        }
        try writers.0.close(); try writers.1.close(); try writers.2.close()
    }

    private struct UncheckedSlots: @unchecked Sendable { let base: UnsafeMutablePointer<Part?> }
    private struct Part { var drums: ([Float], [Float]), bass: ([Float], [Float]) }

    private static func process(_ x: StemFile, start: Int, length: Int) -> Part {
        let bins = size / 2 + 1, margin = timeSpan / 2, overlap = size / hop - 1
        let forward = try! vDSP.DiscreteFourierTransform(count: size, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        let inverse = try! vDSP.DiscreteFourierTransform(count: size, direction: .inverse, transformType: .complexComplex, ofType: Float.self)
        let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)

        // Every frame that touches this segment, plus neighbours for the median along time.
        let used = overlap + (length + hop - 1) / hop, total = used + 2 * margin
        let origin = start - (overlap + margin) * hop
        var re = [[Float]](), im = [[Float]]()
        var mag = [Float](repeating: 0, count: total * bins)
        re.reserveCapacity(total); im.reserveCapacity(total)
        for f in 0..<total {
            // Left in the real part, right in the imaginary part: one transform serves both channels.
            var a = [Float](repeating: 0, count: size), b = a
            let at = origin + f * hop
            for i in max(0, -at)..<max(max(0, -at), min(size, x.frames - at)) { a[i] = x.left(at + i) * window[i]; b[i] = x.right(at + i) * window[i] }
            let z = forward.transform(real: a, imaginary: b)
            for k in 0..<bins {
                let m = (size - k) % size
                mag[f * bins + k] = (z.real[k] * z.real[k] + z.imaginary[k] * z.imaginary[k] + z.real[m] * z.real[m] + z.imaginary[m] * z.imaginary[m]).squareRoot()
            }
            re.append(z.real); im.append(z.imaginary)
        }

        var sustained = [Float](repeating: 0, count: used * bins)
        var median = RunningMedian(span: timeSpan)
        for k in 0..<bins {
            median.reset()
            for f in 0..<total {
                median.push(mag[f * bins + k])
                if f >= 2 * margin { sustained[(f - 2 * margin) * bins + k] = median.value }
            }
        }

        let hz = Float(mixSampleRate) / Float(size)
        var drums = ([Float](repeating: 0, count: length), [Float](repeating: 0, count: length)), bass = drums
        var hits = [Float](repeating: 0, count: bins)
        for f in 0..<used {
            let row = (f + margin) * bins, half = bandSpan / 2
            median.reset()
            for k in 0..<(bins + half) {
                median.push(k < bins ? mag[row + k] : 0)
                if k >= half { hits[k - half] = median.value }
            }
            var dr = [Float](repeating: 0, count: size), di = dr, br = dr, bi = dr
            let zr = re[f + margin], zi = im[f + margin]
            for k in 0..<bins {
                let h = sustained[f * bins + k], p = hits[k], all = mag[row + k], freq = Float(k) * hz
                var drum = p * p / (h * h + p * p + 1e-12)
                // A kick is too narrow for the vertical test; down here anything that is not held is a hit.
                let low = min(1, max(0, (260 - freq) / 100))
                let held = min(1, h / max(all, 1e-9))
                drum = drum * (1 - low) + (1 - held * held) * low
                let bassShare = (1 - drum) * min(1, max(0, (280 - freq) / 80))
                for j in Set([k, (size - k) % size]) {
                    dr[j] = zr[j] * drum; di[j] = zi[j] * drum
                    br[j] = zr[j] * bassShare; bi[j] = zi[j] * bassShare
                }
            }
            let d = inverse.transform(real: dr, imaginary: di), b = inverse.transform(real: br, imaginary: bi)
            let at = (f - overlap) * hop, scale = 1 / (1.5 * Float(size))
            for i in max(0, -at)..<max(max(0, -at), min(size, length - at)) {
                let w = window[i] * scale
                drums.0[at + i] += d.real[i] * w; drums.1[at + i] += d.imaginary[i] * w
                bass.0[at + i] += b.real[i] * w; bass.1[at + i] += b.imaginary[i] * w
            }
        }
        return Part(drums: drums, bass: bass)
    }

    private struct RunningMedian {
        private var ring: [Float], sorted: [Float], next = 0
        init(span: Int) { ring = .init(repeating: 0, count: span); sorted = ring }
        mutating func reset() { for i in ring.indices { ring[i] = 0; sorted[i] = 0 }; next = 0 }
        var value: Float { sorted[sorted.count / 2] }
        mutating func push(_ x: Float) {
            let old = ring[next]
            ring[next] = x
            next = next + 1 == ring.count ? 0 : next + 1
            var i = 0
            while sorted[i] != old { i += 1 }
            while i + 1 < sorted.count, sorted[i + 1] < x { sorted[i] = sorted[i + 1]; i += 1 }
            while i > 0, sorted[i - 1] > x { sorted[i] = sorted[i - 1]; i -= 1 }
            sorted[i] = x
        }
    }
}
