import Foundation

#if HAVE_LAME
/// MP3 über den eingebauten LAME-Encoder (macOS selbst hat keinen MP3-Encoder).
final class MP3Writer: AudioSink {
    static let isAvailable = true

    private let lame: OpaquePointer
    private let handle: FileHandle
    private let channels: Int
    private var out = [UInt8]()

    init(url: URL, sampleRate: Int, channels: Int) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = FileHandle(forWritingAtPath: url.path) else {
            throw ExtractError.failed("Zieldatei konnte nicht angelegt werden.")
        }
        guard let lame = lame_init() else { throw ExtractError.failed("MP3-Encoder konnte nicht starten.") }
        self.lame = lame
        self.handle = handle
        self.channels = channels
        lame_set_in_samplerate(lame, Int32(sampleRate))
        lame_set_num_channels(lame, Int32(channels))
        lame_set_mode(lame, channels == 1 ? MONO : JOINT_STEREO)
        lame_set_VBR(lame, vbr_default)
        lame_set_VBR_quality(lame, 0) // V0, ca. 245 kbit/s
        lame_set_quality(lame, 2)
        lame_set_write_id3tag_automatic(lame, 0)
        guard lame_init_params(lame) >= 0 else { throw ExtractError.failed("MP3-Einstellungen werden nicht unterstützt.") }
    }

    func write(_ samples: UnsafePointer<Float>, frames: Int) throws {
        let needed = Int(1.25 * Double(frames)) + 7200
        if out.count < needed { out = [UInt8](repeating: 0, count: needed) }
        let count: Int32 = out.withUnsafeMutableBufferPointer { buf in
            if channels == 1 {
                return lame_encode_buffer_ieee_float(lame, samples, samples, Int32(frames), buf.baseAddress, Int32(buf.count))
            }
            return lame_encode_buffer_interleaved_ieee_float(lame, samples, Int32(frames), buf.baseAddress, Int32(buf.count))
        }
        guard count >= 0 else { throw ExtractError.failed("MP3-Kodierung fehlgeschlagen (\(count)).") }
        if count > 0 { try handle.write(contentsOf: Data(out[0..<Int(count)])) }
    }

    func finish() throws {
        if out.count < 7200 { out = [UInt8](repeating: 0, count: 7200) }
        let count = out.withUnsafeMutableBufferPointer { lame_encode_flush(lame, $0.baseAddress, Int32($0.count)) }
        if count > 0 { try handle.write(contentsOf: Data(out[0..<Int(count)])) }
        // VBR-Kopf (Xing/LAME-Tag) an den Dateianfang, damit Player die Länge kennen.
        var tag = [UInt8](repeating: 0, count: 2880)
        let tagSize = tag.withUnsafeMutableBufferPointer { lame_get_lametag_frame(lame, $0.baseAddress, $0.count) }
        if tagSize > 0 && tagSize <= tag.count {
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: Data(tag[0..<tagSize]))
        }
        try handle.close()
    }

    deinit { lame_close(lame) }
}
#else
final class MP3Writer: AudioSink {
    static let isAvailable = false
    init(url: URL, sampleRate: Int, channels: Int) throws { throw ExtractError.mp3Unavailable }
    func write(_ samples: UnsafePointer<Float>, frames: Int) throws {}
    func finish() throws {}
}
#endif
