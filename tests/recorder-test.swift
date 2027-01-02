import AVFoundation
import Metal

// A made-up game: grey pictures for 40 seconds, with a white flash and a beep at the same moment every 5 seconds.
// The saved clip must be the last 30 seconds, with every flash and beep still together.
setvbuf(stdout, nil, _IONBF, 0)
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { failures += 1 } }
func second(_ n: Int, _ value: Int16) -> Data { (0..<n * 2).map { _ in value }.withUnsafeBytes { Data($0) } }
let quiet = Recorder.join([(10.5, second(4800, 9))], from: 10, to: 11)
check(quiet.count == 48000 * 4 && quiet[(23900 * 4)] == 0 && quiet[(24100 * 4)] == 9 && quiet[(29000 * 4)] == 0, "missing sound becomes silence and the rest stays in place")
let early = Recorder.join([(9.5, second(48000, 7))], from: 10, to: 10.4)
check(early.count == 19200 * 4 && early.first == 7, "sound from before the clip is left out")

func peak(_ d: Data) -> Int { d.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { abs(Int($0)) }.max()! } }
check(peak(Recorder.raise(second(100, -1000))) == 26000 && peak(Recorder.raise(second(100, 2))) == 60 && peak(Recorder.raise(second(100, -32768))) == 32768, "quiet clips get louder, silence stays quiet and loud ones stay as they are")

check(Recorder.stuck((0..<500).map { (Double($0) / 90, second(33, 2)) }) && !Recorder.stuck((0..<500).map { (Double($0) / 90, second(511, 2)) }) && !Recorder.stuck([]), "stuck sound is noticed, and quiet sound is not mistaken for it")

guard let device = MTLCreateSystemDefaultDevice() else { print("ok   skipped: no graphics here"); exit(failures == 0 ? 0 : 1) }
let library = try! device.makeLibrary(source: """
#include <metal_stdlib>
using namespace metal;
struct V { float4 position [[position]]; float2 uv; };
vertex V corner(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); return { float4(p * float2(2, -2) + float2(-1, 1), 0, 1), p }; }
fragment float4 paint(V in [[stage_in]], texture2d<float> t [[texture(0)]]) { constexpr sampler s(filter::linear); return float4(t.sample(s, in.uv).rgb, 1); }
""", options: nil)
let d = MTLRenderPipelineDescriptor(); d.vertexFunction = library.makeFunction(name: "corner"); d.fragmentFunction = library.makeFunction(name: "paint"); d.colorAttachments[0].pixelFormat = .bgra8Unorm
let recorder = Recorder(device: device, pipeline: try! device.makeRenderPipelineState(descriptor: d))!
let w = 640, h = 360, t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false); t.storageMode = .shared
func paint(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> MTLTexture { let x = device.makeTexture(descriptor: t)!; var p = [UInt8](); for _ in 0..<w * h { p += [r, g, b, 255] }; x.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: p, bytesPerRow: w * 4); return x }
let grey = paint(200, 40, 40), white = paint(255, 255, 255) // the "grey" is red, to notice swapped colours
func flash(_ s: Double) -> Bool { s.truncatingRemainder(dividingBy: 5) < 0.1 && s > 1 }
let file = FileManager.default.temporaryDirectory.appending(path: "octothumb-test-\(getpid()).mp4")
func save() -> Error? { let s = DispatchSemaphore(value: 0); var e: Error?; recorder.save(to: file) { e = $0; s.signal() }; s.wait(); return e }
recorder.picture(grey, madeAt: 1); check(save() != nil, "with nothing recorded there is no clip, only a message")
recorder.turn(true)
let zero = 1_800_000_000.0
for i in 0..<40 * 60 {
    let s = Double(i) / 60, at = UInt64((zero + s) * 1_000_000)
    recorder.picture(flash(s + 0.001) ? white : grey, madeAt: at)
    recorder.sound(second(800, flash(s + 0.001) ? (i % 2 == 0 ? 9000 : -9000) : 0), at: at)
    Thread.sleep(forTimeInterval: 0.004)
}
Thread.sleep(forTimeInterval: 0.5)
let problem = save(); check(problem == nil, "the clip is saved \(problem.map { "\($0)" } ?? "")")
if problem == nil {
    let clip = AVURLAsset(url: file), long = clip.duration.seconds
    check(abs(long - 30) < 0.1, "it is 30 seconds long (\(String(format: "%.2f", long)))")
    func read(_ type: AVMediaType, _ settings: [String: Any], _ each: (CMSampleBuffer) -> Void) { let r = try! AVAssetReader(asset: clip), o = AVAssetReaderTrackOutput(track: clip.tracks(withMediaType: type)[0], outputSettings: settings); r.add(o); r.startReading(); while let s = o.copyNextSampleBuffer() { each(s) } }
    var flashes: [Double] = [], beeps: [Double] = [], count = 0, colour = (0, 0, 0), lit = false, loud = -9.0
    read(.video, [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]) { s in
        guard let p = s.imageBuffer else { return }; CVPixelBufferLockBaseAddress(p, .readOnly); defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
        let b = CVPixelBufferGetBaseAddress(p)!.assumingMemoryBound(to: UInt8.self) + CVPixelBufferGetBytesPerRow(p) * 180 + 320 * 4
        count += 1; let now = b[1] > 180; if now && !lit { flashes.append(s.presentationTimeStamp.seconds) }; lit = now
        if !now { colour = (Int(b[2]), Int(b[1]), Int(b[0])) }
    }
    read(.audio, [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]) { s in
        var n = 0, p: UnsafeMutablePointer<CChar>?; CMBlockBufferGetDataPointer(s.dataBuffer!, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &n, dataPointerOut: &p)
        p!.withMemoryRebound(to: Int16.self, capacity: n / 2) { q in for i in stride(from: 0, to: n / 2, by: 2) where abs(Int(q[i])) > 3000 { let at = s.presentationTimeStamp.seconds + Double(i / 2) / 48000; if at - loud > 1 { beeps.append(at) }; loud = at } }
    }
    check(count > 1700, "nearly every picture is in it (\(count) of 1800)")
    check(abs(colour.0 - 200) < 12 && abs(colour.1 - 40) < 12 && abs(colour.2 - 40) < 12, "the colours are right \(colour)")
    check(flashes.count >= 5 && flashes.count == beeps.count && zip(flashes, beeps).allSatisfy { abs($0 - $1) < 0.025 }, "picture and sound stay together (\(zip(flashes, beeps).map { String(format: "%.0f", ($1 - $0) * 1000) }.joined(separator: ", ")) ms apart)")
}
recorder.turn(false); check(save() != nil, "turning it off forgets everything")
// Turning it off while pictures come in crashed or froze the app once.
var going = true, at: UInt64 = 1_000_000, off = 0, done = DispatchSemaphore(value: 0)
Thread.detachNewThread { while going { at += 16667; recorder.picture(grey, madeAt: at); usleep(3000) }; done.signal() }
Thread.detachNewThread { for _ in 0..<80 { recorder.turn(true); usleep(.random(in: 20000...120000)); recorder.turn(false); off += 1 }; going = false; done.signal() }
check(done.wait(timeout: .now() + 30) == .success && done.wait(timeout: .now() + 5) == .success, "turning it on and off 80 times neither crashes nor freezes (\(off))")
try? FileManager.default.removeItem(at: file)
exit(failures == 0 ? 0 : 1)
