import AVFoundation
import AudioToolbox

/// Wählbare Ausgabeformate.
enum OutputFormat: String, CaseIterable, Identifiable {
    case m4a, mp3, wav, aiff, flac

    var id: String { rawValue }
    var fileExtension: String { rawValue == "aiff" ? "aif" : rawValue }
    var title: String { rawValue.uppercased() }

    var detail: String {
        switch self {
        case .m4a: return "AAC, 256 kbit/s"
        case .mp3: return "VBR, ca. 245 kbit/s"
        case .wav: return "unkomprimiert, 16 Bit"
        case .aiff: return "unkomprimiert, 16 Bit"
        case .flac: return "verlustfrei, 16 Bit"
        }
    }

    var isAvailable: Bool { self != .mp3 || MP3Writer.isAvailable }
}

enum ExtractError: LocalizedError {
    case unsupported, noAudio, notWritable, mp3Unavailable, failed(String)

    var errorDescription: String? {
        switch self {
        case .unsupported: return "Dateiformat wird nicht unterstützt (MP4, MOV und M4V funktionieren)."
        case .noAudio: return "Die Datei enthält keine Tonspur."
        case .notWritable: return "In diesen Ordner darf nicht geschrieben werden."
        case .mp3Unavailable: return "MP3 ist in dieser Version nicht verfügbar."
        case .failed(let text): return text
        }
    }
}

/// Holt die Tonspur aus einer Videodatei und schreibt sie neben die Quelle.
enum Extractor {
    /// `<name>_audio.<ext>`, bei Bedarf `<name>_audio 2.<ext>`, `<name>_audio 3.<ext>`, …
    static func targetURL(for source: URL, format: OutputFormat, number: Int) -> URL {
        let base = source.deletingPathExtension().lastPathComponent + "_audio" + (number > 1 ? " \(number)" : "")
        return source.deletingLastPathComponent().appendingPathComponent(base).appendingPathExtension(format.fileExtension)
    }

    /// Läuft synchron (im Hintergrund aufrufen). Gibt die erzeugte Datei zurück.
    static func extract(_ source: URL, format: OutputFormat, progress: @escaping (Double) -> Void) throws -> URL {
        let values = try? source.resourceValues(forKeys: [.isDirectoryKey])
        if values?.isDirectory == true { throw ExtractError.failed("Ordner werden nicht unterstützt, bitte die Videodateien selbst ziehen.") }
        if format == .mp3 && !MP3Writer.isAvailable { throw ExtractError.mp3Unavailable }

        let folder = source.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: folder.path) else { throw ExtractError.notWritable }

        let asset = AVURLAsset(url: source)
        let track = try audioTrack(of: asset)
        let duration = CMTimeGetSeconds(asset.duration)

        // Zuerst in eine versteckte Zwischendatei im selben Ordner schreiben, dann umbenennen:
        // So bleibt bei einem Fehler nichts Halbfertiges liegen und nichts wird überschrieben.
        let temp = folder.appendingPathComponent(".AudioExtract-\(UUID().uuidString).\(format.fileExtension)")
        defer { try? FileManager.default.removeItem(at: temp) }

        if format == .m4a, isAAC(track) {
            try passthrough(asset: asset, track: track, to: temp, progress: progress)
        } else {
            try transcode(asset: asset, track: track, format: format, duration: duration, to: temp, progress: progress)
        }

        var number = 1
        while true {
            let target = targetURL(for: source, format: format, number: number)
            do {
                try FileManager.default.moveItem(at: temp, to: target)
                return target
            } catch CocoaError.fileWriteFileExists {
                number += 1
            } catch {
                if FileManager.default.fileExists(atPath: target.path) { number += 1; continue }
                throw ExtractError.failed(error.localizedDescription)
            }
        }
    }

    private static func audioTrack(of asset: AVURLAsset) throws -> AVAssetTrack {
        let tracks = asset.tracks(withMediaType: .audio)
        if let track = tracks.first(where: { $0.isEnabled }) ?? tracks.first { return track }
        // Keine Tonspur: entweder wirklich stumm oder ein Format, das macOS nicht lesen kann.
        if asset.tracks.isEmpty || !asset.isReadable { throw ExtractError.unsupported }
        throw ExtractError.noAudio
    }

    private static func sourceFormat(of track: AVAssetTrack) -> AudioStreamBasicDescription? {
        guard let desc = track.formatDescriptions.first else { return nil }
        let fd = desc as! CMAudioFormatDescription
        return CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee
    }

    private static func isAAC(_ track: AVAssetTrack) -> Bool {
        sourceFormat(of: track)?.mFormatID == kAudioFormatMPEG4AAC
    }

    // MARK: - M4A ohne Neukodierung

    private static func passthrough(asset: AVAsset, track: AVAssetTrack, to url: URL,
                                    progress: @escaping (Double) -> Void) throws {
        // Nur die Tonspur in eine Komposition übernehmen, sonst will der Export auch das Video mitnehmen.
        let composition = AVMutableComposition()
        guard let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw ExtractError.failed("Tonspur konnte nicht übernommen werden.") }
        do {
            try audio.insertTimeRange(track.timeRange, of: track, at: .zero)
        } catch {
            throw ExtractError.failed(error.localizedDescription)
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
        else { throw ExtractError.failed("Export konnte nicht gestartet werden.") }
        session.outputURL = url
        session.outputFileType = .m4a
        let done = DispatchSemaphore(value: 0)
        session.exportAsynchronously { done.signal() }
        while done.wait(timeout: .now() + 0.1) == .timedOut { progress(Double(session.progress)) }
        if session.status != .completed {
            throw ExtractError.failed(session.error?.localizedDescription ?? "Export fehlgeschlagen.")
        }
        progress(1)
    }

    // MARK: - Dekodieren und neu schreiben

    private static func transcode(asset: AVAsset, track: AVAssetTrack, format: OutputFormat, duration: Double,
                                  to url: URL, progress: @escaping (Double) -> Void) throws {
        let src = sourceFormat(of: track)
        // Höchstens Stereo (5.1-Ton wird heruntergemischt). AAC und MP3 können höchstens 48 kHz.
        let channels = min(2, max(1, Int(src?.mChannelsPerFrame ?? 2)))
        var rate = src?.mSampleRate ?? 48000
        if rate <= 0 { rate = 48000 }
        if format == .m4a || format == .mp3 {
            let allowed: [Double] = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000]
            if !allowed.contains(rate) { rate = rate > 48000 ? 48000 : (allowed.first { $0 >= rate } ?? 48000) }
        }

        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw ExtractError.failed(error.localizedDescription) }
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ExtractError.failed("Tonspur kann nicht gelesen werden.") }
        reader.add(output)

        let sink: AudioSink = format == .mp3
            ? try MP3Writer(url: url, sampleRate: Int(rate), channels: channels)
            : try CoreAudioWriter(url: url, format: format, sampleRate: rate, channels: channels)

        guard reader.startReading() else {
            throw ExtractError.failed(reader.error?.localizedDescription ?? "Lesen fehlgeschlagen.")
        }
        var lastReport = 0.0
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let frames = CMSampleBufferGetNumSamples(buffer)
            var length = 0
            var pointer: UnsafeMutablePointer<CChar>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length,
                                              dataPointerOut: &pointer) == kCMBlockBufferNoErr, let pointer else {
                // Nicht zusammenhängend: in einen eigenen Puffer kopieren.
                var data = [Float](repeating: 0, count: frames * channels)
                let status = data.withUnsafeMutableBytes {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
                }
                if status == kCMBlockBufferNoErr { try data.withUnsafeBufferPointer { try sink.write($0.baseAddress!, frames: frames) } }
                continue
            }
            try pointer.withMemoryRebound(to: Float.self, capacity: frames * channels) {
                try sink.write($0, frames: frames)
            }
            if duration > 0 {
                let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(buffer)) / duration
                if t - lastReport > 0.01 { lastReport = t; progress(min(1, t)) }
            }
        }
        if reader.status == .failed {
            throw ExtractError.failed(reader.error?.localizedDescription ?? "Lesen fehlgeschlagen.")
        }
        try sink.finish()
        progress(1)
    }
}

/// Nimmt Float32-Samples (verschachtelt) entgegen.
protocol AudioSink {
    func write(_ samples: UnsafePointer<Float>, frames: Int) throws
    func finish() throws
}

/// WAV, AIFF, FLAC und AAC über ExtAudioFile (Bordmittel von macOS).
final class CoreAudioWriter: AudioSink {
    private var file: ExtAudioFileRef?
    private let channels: Int

    init(url: URL, format: OutputFormat, sampleRate: Double, channels: Int) throws {
        self.channels = channels
        let ch = UInt32(channels)
        var fileFormat = AudioStreamBasicDescription()
        fileFormat.mSampleRate = sampleRate
        fileFormat.mChannelsPerFrame = ch
        let type: AudioFileTypeID
        switch format {
        case .wav, .aiff:
            type = format == .wav ? kAudioFileWAVEType : kAudioFileAIFFType
            fileFormat.mFormatID = kAudioFormatLinearPCM
            fileFormat.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked
                | (format == .aiff ? kLinearPCMFormatFlagIsBigEndian : 0)
            fileFormat.mBitsPerChannel = 16
            fileFormat.mFramesPerPacket = 1
            fileFormat.mBytesPerFrame = 2 * ch
            fileFormat.mBytesPerPacket = 2 * ch
        case .flac:
            type = kAudioFileFLACType
            fileFormat.mFormatID = kAudioFormatFLAC
            fileFormat.mFormatFlags = kAppleLosslessFormatFlag_16BitSourceData
        default:
            type = kAudioFileM4AType
            fileFormat.mFormatID = kAudioFormatMPEG4AAC
        }
        if fileFormat.mFormatID != kAudioFormatLinearPCM {
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &fileFormat)
        }

        var status = ExtAudioFileCreateWithURL(url as CFURL, type, &fileFormat, nil,
                                               AudioFileFlags.eraseFile.rawValue, &file)
        guard status == noErr, let file else { throw ExtractError.failed("Zieldatei konnte nicht angelegt werden (\(status)).") }

        var client = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsFloat | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4 * ch, mFramesPerPacket: 1, mBytesPerFrame: 4 * ch,
            mChannelsPerFrame: ch, mBitsPerChannel: 32, mReserved: 0)
        status = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                         UInt32(MemoryLayout.size(ofValue: client)), &client)
        guard status == noErr else { throw ExtractError.failed("Format wird nicht unterstützt (\(status)).") }

        if format == .m4a {
            var converter: AudioConverterRef?
            var size = UInt32(MemoryLayout<AudioConverterRef?>.size)
            if ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter) == noErr, let converter {
                var bitrate: UInt32 = channels == 1 ? 128_000 : 256_000
                AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, UInt32(MemoryLayout<UInt32>.size), &bitrate)
                var config: Unmanaged<CFArray>? = nil
                ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig,
                                        UInt32(MemoryLayout<Unmanaged<CFArray>?>.size), &config)
            }
        }
    }

    func write(_ samples: UnsafePointer<Float>, frames: Int) throws {
        guard let file else { return }
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
            mNumberChannels: UInt32(channels), mDataByteSize: UInt32(frames * channels * 4),
            mData: UnsafeMutableRawPointer(mutating: samples)))
        let status = ExtAudioFileWrite(file, UInt32(frames), &list)
        if status != noErr { throw ExtractError.failed("Schreiben fehlgeschlagen (\(status)).") }
    }

    func finish() throws {
        guard let file else { return }
        self.file = nil
        let status = ExtAudioFileDispose(file)
        if status != noErr { throw ExtractError.failed("Datei konnte nicht abgeschlossen werden (\(status)).") }
    }

    deinit { if let file { ExtAudioFileDispose(file) } }
}
