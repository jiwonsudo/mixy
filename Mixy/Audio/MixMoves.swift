import Foundation

enum Side: String, Codable, Identifiable, CaseIterable { case a, b; var id: String { rawValue } }
enum Stem: Int, Codable, CaseIterable, Identifiable { case voice, instruments, bass, drums; var id: Int { rawValue } }
enum Effect: String, Codable, CaseIterable, Identifiable { case filter, echo, space, crush; var id: String { rawValue } }

/// Something on a deck that can be moved while the music plays.
struct Control: Hashable, Codable {
    enum Part: Hashable, Codable { case stem(Stem), fader, effect, running }     // running: 1 plays, 0 is stopped
    var side: Side, part: Part
}

struct DeckState: Equatable, Codable {
    var stems = [1.0, 1, 1, 1]
    var fader = 1.0
    var effect = 0.0            // −1...1, 0 is off
    var running = 1.0

    subscript(part: Control.Part) -> Double {
        get { switch part { case .stem(let s): stems[s.rawValue]; case .fader: fader; case .effect: effect; case .running: running } }
        set { switch part { case .stem(let s): stems[s.rawValue] = newValue; case .fader: fader = newValue; case .effect: effect = newValue; case .running: running = newValue } }
    }
}

struct MixState: Equatable, Codable {
    var a = DeckState(), b = DeckState()
    subscript(side: Side) -> DeckState {
        get { side == .a ? a : b }
        set { if side == .a { a = newValue } else { b = newValue } }
    }

    static func standard(_ mode: RemixMode) -> MixState {
        let voice = DeckState(stems: [1, 0, 0, 0]), backing = DeckState(stems: [0, 1, 1, 1])
        switch mode {
        case .voiceA, .decks: return MixState(a: voice, b: backing)
        case .voiceB: return MixState(a: backing, b: voice)
        case .join: return MixState()
        }
    }
}

/// A recorded change: from this beat of the remix on, the control has this value.
struct Move: Equatable, Codable { var beat: Double, control: Control, value: Double }

/// From this beat of the remix on, a deck plays `shift` song seconds away from where it was laid out.
/// Relative, so that moving or fine-tuning a song keeps its jumps in time.
struct Jump: Equatable, Codable { var beat: Double, side: Side, shift: Double }

/// One deck's settings over time.
final class DeckCurve: Sendable {
    private let start: DeckState
    private let moves: [(time: Double, part: Control.Part, value: Double)]
    let isConstant: Bool

    init(_ s: RemixSettings, side: Side, bpm: Double) {
        start = s.start[side]
        moves = s.moves.filter { $0.control.side == side }.map { ($0.beat * 60 / bpm, $0.control.part, $0.value) }
        isConstant = moves.isEmpty
    }

    func state(at time: Double) -> DeckState {
        var d = start
        for m in moves { if m.time > time + 1e-6 { break }; d[m.part] = m.value }
        return d
    }

    /// When the deck was stopped, if it is stopped at `time`.
    func stopped(at time: Double) -> Double? {
        var since = start.running > 0.5 ? nil : 0.0
        for m in moves where m.part == .running {
            if m.time > time + 1e-6 { break }
            since = m.value > 0.5 ? nil : since ?? m.time
        }
        return since
    }
}

extension RemixSettings {
    /// Applies a change to the whole remix, replacing anything recorded for that control.
    mutating func set(_ c: Control, to value: Double) {
        moves.removeAll { $0.control == c }
        start[c.side][c.part] = value
    }

    /// Records a change at `beat`. While a knob is being turned, `since` is where the last change landed,
    /// so a new take replaces the old one.
    mutating func record(_ c: Control, _ value: Double, at beat: Double, since: Double? = nil) {
        moves.removeAll { $0.control == c && $0.beat >= (since.map { $0 + 1e-9 } ?? beat) && $0.beat <= beat }
        let i = moves.firstIndex { $0.beat > beat } ?? moves.count
        moves.insert(Move(beat: beat, control: c, value: value), at: i)
    }

    /// Starts, stops or jumps a deck at `beat`. This decides the rest of the remix, unless `keepingLater`
    /// leaves what was recorded further on as it is.
    mutating func perform(_ side: Side, at beat: Double, running: Bool? = nil, shift: Double? = nil, keepingLater: Bool) {
        let c = Control(side: side, part: .running)
        let gone = { (b: Double) in keepingLater ? abs(b - beat) < 0.01 : b >= beat - 0.01 }
        moves.removeAll { $0.control == c && gone($0.beat) }
        if shift != nil || !keepingLater { jumps.removeAll { $0.side == side && gone($0.beat) } }
        if let running { moves.insert(Move(beat: beat, control: c, value: running ? 1 : 0), at: moves.firstIndex { $0.beat > beat } ?? moves.count) }
        if let shift { jumps.insert(Jump(beat: beat, side: side, shift: shift), at: jumps.firstIndex { $0.beat > beat } ?? jumps.count) }
    }

    /// Back to the song playing straight through.
    mutating func clearPerformance(_ side: Side) {
        moves.removeAll { $0.control == Control(side: side, part: .running) }
        jumps.removeAll { $0.side == side }
        start[side].running = 1
    }
}
