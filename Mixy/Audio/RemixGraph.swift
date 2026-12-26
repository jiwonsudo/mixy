import AVFoundation
import os

/// Mixes one song's four stems from their place on the remix timeline.
final class DeckSource {
    let node: AVAudioSourceNode
    private let state: State

    /// What the audio thread needs to know, replaced as a whole.
    struct Program { var curve: DeckCurve, track: RemixPlan.Track, duration: Double }

    private final class State {
        let stems: [StemFile]
        let program: OSAllocatedUnfairLock<Program>
        var origin = 0.0, played = 0                    // remix time where playback began, song frames since
        var position = 0, jump: RemixPlan.Track.Jump?   // song frame, and the jump that led to it
        var gains = [Float](repeating: 0, count: 4)
        init(stems: [StemFile], program: Program) { self.stems = stems; self.program = .init(initialState: program) }

        func target(_ stem: Int, _ p: Program, _ deck: DeckState, _ t: Double) -> Float {
            Float(deck.stems[stem] * deck.fader * deck.running * p.track.gain * p.track.level(Stem(rawValue: stem)!, at: t) * min(1, max(0, (p.duration - t) / 2)))  // two-second ending
        }

        func render(_ count: Int, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>) {
            let p = program.withLock { $0 }
            for k in 0..<count { l[k] = 0; r[k] = 0 }

            func add(_ file: StemFile, _ start: Int, _ i: Int, _ n: Int, from: Float, to: Float) {
                if from == 0, to == 0 { return }
                var gain = from
                let step = (to - from) / Float(n)
                for k in 0..<n {
                    gain += step
                    let f = start + k
                    if f >= 0, f < file.frames { l[i + k] += file.left(f) * gain; r[i + k] += file.right(f) * gain }
                }
            }
            var i = 0
            while i < count {
                let n = min(256, count - i), time = origin + Double(played) / (mixSampleRate * p.track.rate), deck = p.curve.state(at: time)
                let now = p.track.jump(at: time), jumped = now != jump, old = position
                if jumped { jump = now; position = frame(p.track.source(at: time)) }
                for s in 0..<4 {
                    let next = target(s, p, deck, time)
                    if jumped {     // a very short crossfade instead of a click
                        add(stems[s], old, i, n, from: gains[s], to: 0)
                        add(stems[s], position, i, n, from: 0, to: next)
                    } else {
                        add(stems[s], position, i, n, from: gains[s], to: next)
                    }
                    gains[s] = next
                }
                position += n
                played += n
                i += n
            }
        }
        func frame(_ source: Double) -> Int { Int((source * mixSampleRate).rounded()) }
    }

    init(stems: [StemFile], program: Program) {
        let state = State(stems: stems, program: program)
        self.state = state
        node = AVAudioSourceNode(format: mixFormat) { _, _, count, list in
            let out = UnsafeMutableAudioBufferListPointer(list)
            state.render(Int(count), out[0].mData!.assumingMemoryBound(to: Float.self), out[1].mData!.assumingMemoryBound(to: Float.self))
            return noErr
        }
    }

    var time: Double { state.origin + Double(state.played) / (mixSampleRate * state.program.withLock { $0.track.rate }) }

    /// Safe while playing, as long as the song's rate stays the same.
    func use(_ program: Program) { state.program.withLock { $0 = program } }

    /// Only call while the engine is not rendering.
    func move(to time: Double, _ program: Program) {
        use(program)
        state.origin = time
        state.played = 0
        state.jump = program.track.jump(at: time)
        state.position = state.frame(program.track.source(at: time))
        let deck = program.curve.state(at: time)
        for s in 0..<4 { state.gains[s] = state.target(s, program, deck, time) }
    }
}

/// The full signal path, shared by live playback and export so both sound the same. Per song:
/// stems → time/pitch → filter → crush → echo → reverb, then both into a limiter.
final class RemixGraph {
    let engine = AVAudioEngine()

    private final class Deck {
        let source: DeckSource
        let pitch = AVAudioUnitTimePitch(), filter = AVAudioUnitEQ(numberOfBands: 2), crush = AVAudioUnitDistortion()
        let echo = AVAudioUnitDelay(), reverb = AVAudioUnitReverb()
        var curve: DeckCurve, kind = Effect.filter, track: RemixPlan.Track
        private var applied: (Effect, Double)?

        init(source: DeckSource, curve: DeckCurve, track: RemixPlan.Track) {
            self.source = source; self.curve = curve; self.track = track
            filter.bands[0].filterType = .resonantLowPass
            filter.bands[1].filterType = .resonantHighPass
            for band in filter.bands { band.bandwidth = 0.9; band.bypass = true }
            crush.loadFactoryPreset(.multiDecimated2); crush.preGain = -6; crush.wetDryMix = 0
            echo.wetDryMix = 0; echo.feedback = 0; echo.lowPassCutoff = 9000
            reverb.loadFactoryPreset(.largeHall2); reverb.wetDryMix = 0
        }

        var units: [AVAudioNode] { [pitch, filter, crush, echo, reverb] }

        /// Turning left darkens, turning right thins out; the other effects add themselves on top, as on a DJ mixer.
        func update(at time: Double) {
            let passing = track.effect(at: time), kind = passing?.kind ?? kind
            let x = max(-1, min(1, passing?.amount ?? curve.state(at: time).effect))
            if let applied, applied == (kind, x) { return }
            applied = (kind, x)
            let amount = abs(x) < 0.02 ? 0 : abs(x), depth = kind == .filter ? 1 : 0.45
            filter.bands[0].bypass = !(amount > 0 && x < 0)
            filter.bands[1].bypass = !(amount > 0 && x > 0)
            if x < 0 { filter.bands[0].frequency = Float(18_000 * pow(150.0 / 18_000, amount * depth)) }
            if x > 0 { filter.bands[1].frequency = Float(25 * pow(7000.0 / 25, amount * depth)) }
            crush.wetDryMix = kind == .crush ? Float(amount * 70) : 0
            echo.wetDryMix = kind == .echo ? Float(amount * 50) : 0
            echo.feedback = kind == .echo ? Float(20 + amount * 50) : 0
            reverb.wetDryMix = kind == .space ? Float(amount * 75) : 0
        }
        func forceUpdate(at time: Double) { applied = nil; update(at: time) }
    }

    private let a: Deck, b: Deck
    private let limiter = AVAudioUnitEffect(audioComponentDescription: .init(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private(set) var plan: RemixPlan

    init(a songA: Song, b songB: Song, plan: RemixPlan, settings: RemixSettings) {
        self.plan = plan
        let engine = engine, sum = AVAudioMixerNode()
        engine.attach(sum); engine.attach(limiter)
        func deck(_ song: Song, _ side: Side, _ track: RemixPlan.Track) -> Deck {
            let curve = DeckCurve(settings, side: side, bpm: plan.bpm)
            let d = Deck(source: DeckSource(stems: song.stems, program: .init(curve: curve, track: track, duration: plan.duration)), curve: curve, track: track)
            var last: AVAudioNode = d.source.node
            engine.attach(last)
            for unit in d.units { engine.attach(unit); engine.connect(last, to: unit, format: mixFormat); last = unit }
            engine.connect(last, to: sum, format: mixFormat)
            return d
        }
        a = deck(songA, .a, plan.a)
        b = deck(songB, .b, plan.b)
        engine.connect(sum, to: limiter, format: mixFormat)
        engine.connect(limiter, to: engine.mainMixerNode, format: mixFormat)
        seek(to: 0, plan: plan, settings: settings)
    }

    var time: Double { a.source.time }

    /// Hands over everything that is heard, after the limiter.
    func listen(_ block: @escaping (AVAudioPCMBuffer) -> Void) {
        limiter.installTap(onBus: 0, bufferSize: 4096, format: mixFormat) { buffer, _ in block(buffer) }
    }
    func stopListening() { limiter.removeTap(onBus: 0) }

    /// Stems, faders, effects and jumps: safe while playing. A plan with another layout needs `seek` instead.
    func apply(_ s: RemixSettings, plan new: RemixPlan) {
        if new.layout == plan.layout { plan = new }
        for (deck, side, kind, track) in [(a, Side.a, s.effectA, plan.a), (b, Side.b, s.effectB, plan.b)] {
            deck.curve = DeckCurve(s, side: side, bpm: plan.bpm)
            deck.source.use(.init(curve: deck.curve, track: track, duration: plan.duration))
            deck.kind = kind
            deck.track = track
        }
    }

    /// Effects follow recorded moves from here; called often during playback and before every exported block.
    func updateEffects(at time: Double) { a.update(at: time); b.update(at: time) }

    /// Call only while the engine is paused or before it starts: every stem then starts on the same sample.
    func seek(to time: Double, plan: RemixPlan, settings: RemixSettings) {
        self.plan = plan
        apply(settings, plan: plan)
        for (deck, track) in [(a, plan.a), (b, plan.b)] {
            deck.source.move(to: time, .init(curve: deck.curve, track: track, duration: plan.duration))
            deck.pitch.rate = Float(track.rate)
            deck.pitch.pitch = Float(track.semitones * 100)
            deck.echo.delayTime = min(2, 0.75 * 60 / plan.bpm)
            deck.pitch.reset(); deck.echo.reset(); deck.reverb.reset()
            deck.forceUpdate(at: time)
        }
    }
}
