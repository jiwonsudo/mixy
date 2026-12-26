import CryptoKit
import Foundation

/// What it takes to go on with a saved remix: both songs and everything that was set.
struct SavedMix: Codable, Equatable {
    struct Source: Codable, Equatable {
        var title: String, file: String         // name in `MixStore.songs`
        var analysis: SongAnalysis
    }
    var id = UUID()
    var name: String                            // of the mp3
    var isPassing: Bool
    var settings: RemixSettings, other: RemixSettings?      // of the screen it was made on, and of the other one
    var a: Source, b: Source
}

/// Keeps saved mixes next to the mp3s, out of sight. A song used in several mixes is kept once.
struct MixStore: Sendable {
    static let shared = MixStore(folder: .applicationSupportDirectory.appending(path: "Mixes"))
    let folder: URL
    private var songs: URL { folder.appending(path: "Songs") }
    private static let tag = "org.mixy.mix"

    func url(of source: SavedMix.Source) -> URL { songs.appending(path: source.file) }

    /// Copies a song in, named after its content.
    func keep(_ song: Song) throws -> SavedMix.Source {
        guard let source = song.source else { throw MixyError.unreadable }
        try FileManager.default.createDirectory(at: songs, withIntermediateDirectories: true)
        let hash = SHA256.hash(data: try Data(contentsOf: source, options: .mappedIfSafe)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let kept = SavedMix.Source(title: song.title, file: hash + "." + source.pathExtension, analysis: song.analysis)
        if !FileManager.default.fileExists(atPath: url(of: kept).path) { try FileManager.default.copyItem(at: source, to: url(of: kept)) }
        return kept
    }

    func save(_ mix: SavedMix, for mp3: URL) throws {
        try JSONEncoder().encode(mix).write(to: folder.appending(path: mix.id.uuidString + ".json"), options: .atomic)
        // On the file itself, so that it can be renamed.
        let id = Array(mix.id.uuidString.utf8)
        setxattr(mp3.path, Self.tag, id, id.count, 0, 0)
    }

    private func all() -> [SavedMix] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { try? JSONDecoder().decode(SavedMix.self, from: Data(contentsOf: $0)) }
    }

    /// The mixes that belong to these mp3s.
    func mixes(for mp3s: [URL]) -> [URL: SavedMix] {
        let all = all().filter { FileManager.default.fileExists(atPath: url(of: $0.a).path) && FileManager.default.fileExists(atPath: url(of: $0.b).path) }
        return mp3s.reduce(into: [:]) { found, mp3 in
            var buffer = [UInt8](repeating: 0, count: 64)
            let n = getxattr(mp3.path, Self.tag, &buffer, buffer.count, 0, 0)
            let id = n > 0 ? UUID(uuidString: String(decoding: buffer.prefix(n), as: UTF8.self)) : nil
            found[mp3] = all.first { id != nil ? $0.id == id : $0.name == mp3.lastPathComponent }
        }
    }

    /// Removes an mp3 with its mix, and the songs that no mix needs any more.
    func delete(_ mp3: URL) throws {
        let mix = mixes(for: [mp3])[mp3]
        try FileManager.default.removeItem(at: mp3)
        guard let mix else { return }
        try FileManager.default.removeItem(at: folder.appending(path: mix.id.uuidString + ".json"))
        let left = all()
        for source in [mix.a, mix.b] where !left.contains(where: { $0.a.file == source.file || $0.b.file == source.file }) { try? FileManager.default.removeItem(at: url(of: source)) }
    }
}
