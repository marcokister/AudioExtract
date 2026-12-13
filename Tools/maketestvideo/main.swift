import AVFoundation

// Erzeugt ein kurzes Testvideo (schwarzes Bild + 440-Hz-Ton) für automatische Tests.
// maketestvideo <ausgabe.mov|.mp4> <aac|lpcm|none> [sekunden]
let args = CommandLine.arguments
let url = URL(fileURLWithPath: args[1])
let audio = args[2]
let seconds = args.count > 3 ? Double(args[3])! : 3
try? FileManager.default.removeItem(at: url)
let writer = try! AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mp4" ? .mp4 : .mov)

let w = 320, h = 240, fps = 10
let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w,
    kCVPixelBufferHeightKey as String: h])
writer.add(video)

let rate = 48000.0
var sound: AVAssetWriterInput?
if audio != "none" {
    let settings: [String: Any] = audio == "aac"
        ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128000]
        : [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
           AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
           AVLinearPCMIsNonInterleaved: false]
    let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
    writer.add(input)
    sound = input
}
writer.startWriting()
writer.startSession(atSourceTime: .zero)

for i in 0..<Int(seconds * Double(fps)) {
    while !video.isReadyForMoreMediaData { usleep(1000) }
    var pb: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
    CVPixelBufferLockBaseAddress(pb!, [])
    memset(CVPixelBufferGetBaseAddress(pb!), Int32(i * 4 % 255), CVPixelBufferGetDataSize(pb!))
    CVPixelBufferUnlockBaseAddress(pb!, [])
    adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
}
video.markAsFinished()

if let sound {
    var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
        mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
    var fmt: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                   magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
    let chunk = 4800
    let totalFrames = Int(seconds * rate)
    var pos = 0
    while pos < totalFrames {
        while !sound.isReadyForMoreMediaData { usleep(1000) }
        let n = min(chunk, totalFrames - pos)
        var samples = [Int16](repeating: 0, count: n * 2)
        for f in 0..<n {
            let v = Int16(sin(2 * Double.pi * 440 * Double(pos + f) / rate) * 12000)
            samples[2 * f] = v; samples[2 * f + 1] = v
        }
        var block: CMBlockBuffer?
        let bytes = n * 4
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &block)
        samples.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: bytes) }
        var sb: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: fmt!,
            sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(pos), timescale: CMTimeScale(rate)),
            packetDescriptions: nil, sampleBufferOut: &sb)
        sound.append(sb!)
        pos += n
    }
    sound.markAsFinished()
}
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
print(writer.status == .completed ? "ok \(url.path)" : "error \(String(describing: writer.error))")
