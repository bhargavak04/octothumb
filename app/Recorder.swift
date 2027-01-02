import AVFoundation
import Metal
import VideoToolbox

// Keeps the last 30 seconds of the game, so a good moment can be saved after it happened.
// The Mac's video chip compresses each picture, and only the compressed ones stay in memory, about 50 MB.
// Nothing is written to the disk until the player saves a clip.
final class Recorder {
    static let seconds = 30.0
    enum Problem: LocalizedError {
        case nothing, writing
        var errorDescription: String? { self == .nothing ? "There is nothing to save yet. Play for a few seconds first." : "The clip could not be written." }
    }
    private let queue: MTLCommandQueue, pipeline: MTLRenderPipelineState
    private let lock = NSLock()
    private let work = DispatchQueue(label: "recorder", qos: .userInitiated) // everything the video chip is asked to do, in order
    private var session: VTCompressionSession?, cache: CVMetalTextureCache?, size = (width: 0, height: 0)
    private var pictures: [CMSampleBuffer] = []               // compressed, oldest first; the first can be shown by itself
    private var sounds: [(at: Double, samples: Data)] = []    // 48000 a second, left and right, 16 bits each
    private var last: UInt64 = 0
    private(set) var on = false

    init?(device: MTLDevice, pipeline: MTLRenderPipelineState) { // the pipeline copies a picture onto a bgra8Unorm one
        guard let queue = device.makeCommandQueue(), CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess else { return nil }
        self.queue = queue; self.pipeline = pipeline
    }

    func turn(_ on: Bool) {
        lock.lock(); defer { lock.unlock() }
        self.on = on
        if !on { end(); pictures = []; sounds = [] }
    }
    // Closing the video chip's session while it still hands back pictures crashes, and waiting for it here could freeze the app,
    // because those pictures need the lock too. So it closes later, after the last picture came back.
    private func end() {
        if let old = session { work.async { VTCompressionSessionCompleteFrames(old, untilPresentationTimeStamp: .invalid); VTCompressionSessionInvalidate(old) } }
        session = nil; last = 0
    }
    private func isCurrent(_ one: VTCompressionSession) -> Bool { lock.lock(); defer { lock.unlock() }; return session === one }

    private func begin(_ width: Int, _ height: Int) -> VTCompressionSession? {
        let pixels = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
                      kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        var made: VTCompressionSession?
        VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
                                   imageBufferAttributes: pixels, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made)
        guard let made else { return nil }
        for (key, value) in [(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue!), (kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse!),
                             (kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_High_AutoLevel), (kVTCompressionPropertyKey_ExpectedFrameRate, 60 as CFNumber),
                             (kVTCompressionPropertyKey_AverageBitRate, width * height * 8 as CFNumber), // 11.5 million bits a second at 900p
                             (kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, 1 as CFNumber), (kVTCompressionPropertyKey_ColorPrimaries, kCVImageBufferColorPrimaries_ITU_R_709_2),
                             (kVTCompressionPropertyKey_TransferFunction, kCVImageBufferTransferFunction_ITU_R_709_2), (kVTCompressionPropertyKey_YCbCrMatrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2)] as [(CFString, CFTypeRef)] {
            VTSessionSetProperty(made, key: key, value: value)
        }
        size = (width, height)
        return made
    }

    // Called for every new picture, on the network thread. The graphics chip copies it, then the video chip compresses it.
    func picture(_ picture: MTLTexture, madeAt: UInt64) {
        lock.lock(); defer { lock.unlock() }
        guard on, madeAt > last else { return }
        if session == nil || size != (picture.width, picture.height) { end(); pictures = []; session = begin(picture.width, picture.height) }
        guard let session, let cache, let pool = VTCompressionSessionGetPixelBufferPool(session) else { return }
        var buffer: CVPixelBuffer?, view: CVMetalTexture?
        let most = [kCVPixelBufferPoolAllocationThresholdKey: 8] as CFDictionary // if the video chip falls behind, skip a picture instead of slowing the game
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, most, &buffer) == kCVReturnSuccess, let buffer,
              CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm, picture.width, picture.height, 0, &view) == kCVReturnSuccess,
              let view, let target = CVMetalTextureGetTexture(view), let commands = queue.makeCommandBuffer() else { return }
        last = madeAt
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline); encoder.setFragmentTexture(picture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); encoder.endEncoding()
        commands.addCompletedHandler { [weak self] _ in
            _ = view // must live until the copy is done
            self?.work.async {
                guard let self, self.isCurrent(session) else { return }
                let bad = VTCompressionSessionEncodeFrame(session, imageBuffer: buffer, presentationTimeStamp: CMTime(value: Int64(madeAt), timescale: 1_000_000), duration: .invalid, frameProperties: nil, infoFlagsOut: nil) { [weak self] status, _, sample in
                    if status == noErr, let sample { self?.keep(sample, from: session) }
                }
                if bad != noErr { self.restart(session) }
            }
        }
        commands.commit()
    }
    // The video chip can be taken away, for example when the Mac sleeps. The next picture starts a new session.
    private func restart(_ old: VTCompressionSession) { lock.lock(); if session === old { end(); pictures = [] }; lock.unlock() }

    private static func isWhole(_ sample: CMSampleBuffer) -> Bool { // it doesn't build on an earlier picture
        let notes = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        return notes?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
    }
    private func keep(_ sample: CMSampleBuffer, from one: VTCompressionSession) {
        lock.lock(); defer { lock.unlock() }
        let whole = Self.isWhole(sample)
        guard on, session === one, whole || !pictures.isEmpty else { return }
        pictures.append(sample)
        guard whole else { return }
        let cut = sample.presentationTimeStamp.seconds - Self.seconds
        if let first = pictures.lastIndex(where: { $0.presentationTimeStamp.seconds <= cut && Self.isWhole($0) }) { pictures.removeFirst(first) }
    }

    func sound(_ samples: Data, at microseconds: UInt64) {
        lock.lock(); defer { lock.unlock() }
        guard on else { return }
        let at = Double(microseconds) / 1_000_000
        sounds.append((at, samples))
        if sounds[0].at < at - Self.seconds - 3 { sounds.removeAll { $0.at < at - Self.seconds - 2 } }
    }

    // Seen once, cause unknown: Android's sound got stuck, and only a fifteenth of it arrived, in tiny pieces of silence.
    // It lasted until Android opened its sound again, which leaving the game for a few seconds does.
    static func stuck(_ sounds: [(at: Double, samples: Data)]) -> Bool {
        let recent = sounds.suffix(500).map(\.samples.count).sorted() // about 5 seconds; a good piece is 2044 bytes, a stuck one 132
        return recent.count >= 100 && recent[recent.count / 2] < 500
    }
    var soundStuck: Bool { lock.lock(); defer { lock.unlock() }; return Self.stuck(sounds) }

    // One unbroken piece of sound from `start` to `end`. Missing sound becomes silence, so it stays in step with the picture.
    static func join(_ sounds: [(at: Double, samples: Data)], from start: Double, to end: Double) -> Data {
        let rate = 48000.0, size = 4
        var out = Data()
        for s in sounds {
            let now = start + Double(out.count / size) / rate, gap = s.at - now
            let loose = out.isEmpty ? 0 : 0.05 // exact at the start; after that, packets may arrive a little early or late
            if gap > loose { out.append(Data(count: Int(gap * rate) * size)) }
            let skip = gap < -loose ? min(Int(-gap * rate) * size, s.samples.count) : 0 // from before the start
            out.append(s.samples.dropFirst(skip))
        }
        let want = max(Int((end - start) * rate), 0) * size
        return out.count > want ? out.prefix(want) : out + Data(count: want - out.count)
    }

    // Android's volume starts at a third, which makes very quiet clips. This raises the whole clip, so its loudest moment is loud.
    static func raise(_ samples: Data) -> Data {
        var out = samples
        out.withUnsafeMutableBytes { raw in
            let all = raw.bindMemory(to: Int16.self), peak = all.reduce(0) { max($0, abs(Int($1))) }
            let gain = min(26000 / Double(max(peak, 1)), 30) // at most 30 times, or silence would become noise
            if gain > 1 { for i in all.indices { all[i] = Int16(Double(all[i]) * gain) } }
        }
        return out
    }

    // Writes the last 30 seconds as an mp4. Recording goes on meanwhile.
    func save(to file: URL, done: @escaping (Error?) -> Void) {
        lock.lock(); let pictures = self.pictures, sounds = self.sounds; lock.unlock()
        DispatchQueue.global(qos: .utility).async { done(Self.write(pictures, sounds, to: file)) }
    }
    private static func write(_ pictures: [CMSampleBuffer], _ sounds: [(at: Double, samples: Data)], to file: URL) -> Error? {
        guard let first = pictures.first?.presentationTimeStamp, let newest = pictures.last?.presentationTimeStamp, let look = pictures[0].formatDescription else { return Problem.nothing }
        // A still screen sends no pictures, but the sound goes on.
        let end = max(newest.seconds + 1 / 60, sounds.last?.at ?? 0), start = max(first.seconds, end - seconds)
        func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 1_000_000) }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
            writer.shouldOptimizeForNetworkUse = true
            let video = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: look)
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000])
            writer.add(video)
            var parts: [CMSampleBuffer] = []
            if !sounds.isEmpty {
                writer.add(audio)
                var kind = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                                                       mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
                var format: CMAudioFormatDescription?
                CMAudioFormatDescriptionCreate(allocator: nil, asbd: &kind, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
                let all = raise(join(sounds, from: start, to: end)), step = 4800 * 4
                for at in stride(from: 0, to: all.count, by: step) {
                    let piece = Data(all.dropFirst(at).prefix(step)); var block: CMBlockBuffer?, sample: CMSampleBuffer?
                    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: piece.count, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: piece.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
                    guard let block, let format else { return Problem.writing }
                    _ = piece.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: piece.count) }
                    CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: piece.count / 4,
                                                                        presentationTimeStamp: time(start) + CMTime(value: Int64(at / 4), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sample)
                    if let sample { parts.append(sample) }
                }
            }
            guard writer.startWriting() else { return writer.error ?? Problem.writing }
            writer.startSession(atSourceTime: time(start))
            var v = 0, a = 0
            while writer.status == .writing, v < pictures.count || a < parts.count {
                var waited = true
                if v < pictures.count, video.isReadyForMoreMediaData { video.append(pictures[v]); v += 1; waited = false; if v == pictures.count { video.markAsFinished() } }
                if a < parts.count, audio.isReadyForMoreMediaData { audio.append(parts[a]); a += 1; waited = false; if a == parts.count { audio.markAsFinished() } }
                if waited { Thread.sleep(forTimeInterval: 0.002) }
            }
            guard writer.status == .writing else { try? FileManager.default.removeItem(at: file); return writer.error ?? Problem.writing }
            writer.endSession(atSourceTime: time(end))
            let finished = DispatchSemaphore(value: 0)
            writer.finishWriting { finished.signal() }
            finished.wait()
            if writer.status != .completed { try? FileManager.default.removeItem(at: file); return writer.error ?? Problem.writing }
            return nil
        } catch { return error }
    }
}
