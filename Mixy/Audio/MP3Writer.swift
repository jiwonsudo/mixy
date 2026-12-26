import AVFoundation
import CLAME

/// Writes 44.1 kHz stereo audio as a 320 kbps MP3 with the LAME library.
final class MP3Writer {
    private let lame: lame_t
    private let file: FileHandle
    private var bytes = [UInt8](repeating: 0, count: 32_768)
    private let headerSize: Int

    init(url: URL, title: String) throws {
        guard let lame = lame_init() else { throw MixyError.render }
        self.lame = lame
        lame_set_in_samplerate(lame, Int32(mixSampleRate))
        lame_set_out_samplerate(lame, Int32(mixSampleRate))
        lame_set_num_channels(lame, 2)
        lame_set_brate(lame, 320)
        lame_set_quality(lame, 2)
        lame_set_write_id3tag_automatic(lame, 0)
        id3tag_init(lame)
        id3tag_v2_only(lame)
        id3tag_set_textinfo_utf16(lame, "TIT2", [0xFEFF] + Array(title.utf16) + [0])
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard lame_init_params(lame) >= 0, let file = try? FileHandle(forWritingTo: url) else {
            lame_close(lame)
            throw MixyError.render
        }
        self.file = file
        var tag = [UInt8](repeating: 0, count: lame_get_id3v2_tag(lame, nil, 0))
        headerSize = lame_get_id3v2_tag(lame, &tag, tag.count)
        try file.write(contentsOf: Data(tag.prefix(headerSize)))
    }

    deinit { lame_close(lame); try? file.close() }

    func write(_ buffer: AVAudioPCMBuffer) throws {
        let needed = Int(buffer.frameLength) * 5 / 4 + 7200       // worst case, from lame.h
        if bytes.count < needed { bytes = [UInt8](repeating: 0, count: needed) }
        let channels = buffer.floatChannelData!
        try append(lame_encode_buffer_ieee_float(lame, channels[0], channels[1], Int32(buffer.frameLength), &bytes, Int32(bytes.count)))
    }

    func finish() throws {
        try append(lame_encode_flush(lame, &bytes, Int32(bytes.count)))
        // The first frame is a placeholder for the exact length and encoder delay, known only now.
        let info = lame_get_lametag_frame(lame, &bytes, bytes.count)
        if info > 0, info <= bytes.count {
            try file.seek(toOffset: UInt64(headerSize))
            try file.write(contentsOf: Data(bytes.prefix(info)))
        }
        try file.synchronize()
    }

    private func append(_ count: Int32) throws {
        guard count >= 0 else { throw MixyError.render }
        try file.write(contentsOf: Data(bytes.prefix(Int(count))))
    }
}
