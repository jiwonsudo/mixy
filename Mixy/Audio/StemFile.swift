import AVFoundation

let mixSampleRate = 44_100.0
let mixFormat = AVAudioFormat(standardFormatWithSampleRate: mixSampleRate, channels: 2)!

/// 44.1 kHz stereo Int16 audio on disk, memory-mapped so whole songs never sit in RAM.
/// Samples are stored at half scale: an instrumental (song − voice) can exceed full scale.
final class StemFile: @unchecked Sendable {
    static let scale: Float = 0.5
    let url: URL
    let frames: Int
    private let data: NSData
    let samples: UnsafePointer<Int16>

    init(url: URL) throws {
        self.url = url
        data = try NSData(contentsOf: url, options: .alwaysMapped)
        frames = data.length / 4
        guard frames > 0 else { throw MixyError.unreadable }
        samples = data.bytes.assumingMemoryBound(to: Int16.self)
    }

    @inline(__always) func left(_ i: Int) -> Float { Float(samples[i * 2]) / (32767 * Self.scale) }
    @inline(__always) func right(_ i: Int) -> Float { Float(samples[i * 2 + 1]) / (32767 * Self.scale) }
}

final class StemWriter {
    private let handle: FileHandle
    private var scratch: [Int16] = []

    init(url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
    }

    func write(count: Int, _ sample: (Int) -> (Float, Float)) throws {
        scratch.removeAll(keepingCapacity: true)
        for i in 0..<count {
            let (l, r) = sample(i)
            scratch.append(Self.encode(l)); scratch.append(Self.encode(r))
        }
        try scratch.withUnsafeBytes { try handle.write(contentsOf: Data($0)) }
    }

    func close() throws { try handle.close() }

    private static func encode(_ x: Float) -> Int16 { Int16(max(-1, min(1, x * StemFile.scale)) * 32767) }
}

enum MixyError: LocalizedError {
    case unreadable, tooShort, tooLong, separation, render
    var errorDescription: String? {
        switch self {
        case .unreadable: "이 파일은 열 수 없어요. 스트리밍 앱에서 저장한 곡은 잠겨 있어서 쓸 수 없고, mp3·m4a·wav 파일은 쓸 수 있어요."
        case .tooShort: "노래가 너무 짧아요. 15초보다 긴 곡을 골라 주세요."
        case .tooLong: "노래가 너무 길어요. 10분보다 짧은 곡을 골라 주세요."
        case .separation: "목소리를 나누지 못했어요. 다른 파일로 다시 해볼까요?"
        case .render: "저장하다가 문제가 생겼어요. 다시 시도해 주세요."
        }
    }
}
