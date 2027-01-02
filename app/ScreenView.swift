import AppKit
import Metal
import MetalFX
import QuartzCore

// Shows Android's picture with Metal and passes mouse and keys on.
final class ScreenView: NSView {
    private let metal = CAMetalLayer()
    private let device = MTLCreateSystemDefaultDevice()!
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var textures: [MTLTexture] = []
    private var turn = 0
    private let drawLock = NSLock()
    var visible = true { didSet { if visible && !oldValue { redraw() } } } // a still picture sends nothing new, so draw the last one
    // Enlarges the game with Apple's MetalFX, which is sharper than plain stretching but takes the graphics chip longer.
    var sharper = false { didSet { redraw() } }
    static let canSharpen = MTLCreateSystemDefaultDevice().map(MTLFXSpatialScalerDescriptor.supportsDevice) ?? false
    private var scaler: MTLFXSpatialScaler?, enlarged: MTLTexture?, resizing = false
    var stats = Stats()
    private(set) lazy var recorder = Recorder(device: device, pipeline: pipeline)

    var onKey: ((NSEvent, Bool) -> Void)?
    var onModifiers: ((NSEvent) -> Void)?
    var onMouseButton: ((_ button: Int, _ down: Bool, _ at: CGPoint) -> Void)?
    var onDrag: ((CGPoint) -> Void)?
    var onMove: ((NSEvent) -> Void)?
    var onScroll: ((NSEvent, CGPoint) -> Void)?

    override init(frame: NSRect) {
        queue = device.makeCommandQueue()!
        // The shader draws one big triangle that covers the window and paints the picture on it.
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct V { float4 position [[position]]; float2 uv; };
        vertex V corner(uint i [[vertex_id]]) {
            float2 p = float2((i << 1) & 2, i & 2);
            return { float4(p * float2(2, -2) + float2(-1, 1), 0, 1), p };
        }
        fragment float4 paint(V in [[stage_in]], texture2d<float> picture [[texture(0)]]) {
            constexpr sampler smooth(filter::linear);
            return float4(picture.sample(smooth, in.uv).rgb, 1);
        }
        """
        let library = try! device.makeLibrary(source: source, options: nil)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "corner")
        d.fragmentFunction = library.makeFunction(name: "paint")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try! device.makeRenderPipelineState(descriptor: d)
        super.init(frame: frame)
        metal.device = device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.displaySyncEnabled = false // show each picture as soon as it's ready
        metal.maximumDrawableCount = 2   // fewer pictures waiting in line means less delay
        metal.isOpaque = true
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }
    required init?(coder: NSCoder) { fatalError() }
    override func makeBackingLayer() -> CALayer { metal }
    override var isFlipped: Bool { true } // y grows downwards, as on Android
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() { super.layout(); resize() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); resize() }
    override func viewWillStartLiveResize() { super.viewWillStartLiveResize(); drawLock.lock(); resizing = true; drawLock.unlock() }
    override func viewDidEndLiveResize() { super.viewDidEndLiveResize(); drawLock.lock(); resizing = false; drawLock.unlock(); redraw() }
    private func resize() {
        let scale = window?.backingScaleFactor ?? 2
        drawLock.lock()
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: max(bounds.width * scale, 1), height: max(bounds.height * scale, 1))
        drawLock.unlock()
        redraw()
    }

    // Called on the network thread for every new picture.
    func show(_ pixels: UnsafeRawPointer, madeAt: UInt64) {
        drawLock.lock(); defer { drawLock.unlock() }
        let real = Emulator.real
        if textures.isEmpty { // the first picture: now Android's resolution is known
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: real.width, height: real.height, mipmapped: false)
            t.storageMode = .shared
            t.usage = [.shaderRead, .renderTarget] // what MetalFX may ask for
            textures = (0..<3).map { _ in device.makeTexture(descriptor: t)! }
        }
        turn = (turn + 1) % textures.count
        let size = MTLRegionMake2D(0, 0, real.width, real.height)
        // Copy first, so Android can't change the picture while it's being drawn.
        textures[turn].replace(region: size, mipmapLevel: 0, withBytes: pixels, bytesPerRow: real.width * 4)
        recorder?.picture(textures[turn], madeAt: madeAt)
        if visible { draw(madeAt) }
    }
    private func redraw() { drawLock.lock(); draw(0); drawLock.unlock() }

    // The picture enlarged to the window's size, or nil when plain stretching is the better choice.
    private func enlarge(_ picture: MTLTexture, _ width: Int, _ height: Int, _ commands: MTLCommandBuffer) -> MTLTexture? {
        guard sharper, Self.canSharpen, !resizing, width > picture.width, height > picture.height else { scaler = nil; enlarged = nil; return nil }
        if scaler?.outputWidth != width || scaler?.outputHeight != height {
            let d = MTLFXSpatialScalerDescriptor()
            d.inputWidth = picture.width; d.inputHeight = picture.height; d.outputWidth = width; d.outputHeight = height
            d.colorTextureFormat = picture.pixelFormat; d.outputTextureFormat = .rgba8Unorm; d.colorProcessingMode = .perceptual
            scaler = d.makeSpatialScaler(device: device)
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
            t.storageMode = .private; t.usage = (scaler?.outputTextureUsage ?? []).union(.shaderRead)
            enlarged = scaler == nil ? nil : device.makeTexture(descriptor: t)
        }
        guard let scaler, let enlarged else { return nil }
        scaler.colorTexture = picture; scaler.outputTexture = enlarged
        scaler.encode(commandBuffer: commands)
        return enlarged
    }

    private func draw(_ madeAt: UInt64) {
        autoreleasepool {
            guard !textures.isEmpty, let drawable = metal.nextDrawable(), let commands = queue.makeCommandBuffer() else { return }
            let picture = enlarge(textures[turn], drawable.texture.width, drawable.texture.height, commands) ?? textures[turn]
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            let encoder = commands.makeRenderCommandEncoder(descriptor: pass)!
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(picture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            if madeAt > 0 {
                let stats = self.stats
                drawable.addPresentedHandler { shown in stats.add(shownAt: shown.presentedTime, madeAt: madeAt) }
            }
            commands.present(drawable)
            commands.commit()
        }
    }

    // Window position -> Android position.
    func androidPoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x / bounds.width * CGFloat(Emulator.screen.width), y: p.y / bounds.height * CGFloat(Emulator.screen.height))
    }

    override func keyDown(with event: NSEvent) { if !event.isARepeat || !event.modifierFlags.contains(.command) { onKey?(event, true) } }
    override func keyUp(with event: NSEvent) { onKey?(event, false) }
    override func flagsChanged(with event: NSEvent) { onModifiers?(event) }
    override func mouseDown(with event: NSEvent) { onMouseButton?(0, true, androidPoint(event)) }
    override func mouseUp(with event: NSEvent) { onMouseButton?(0, false, androidPoint(event)) }
    override func rightMouseDown(with event: NSEvent) { onMouseButton?(1, true, androidPoint(event)) }
    override func rightMouseUp(with event: NSEvent) { onMouseButton?(1, false, androidPoint(event)) }
    override func otherMouseDown(with event: NSEvent) { onMouseButton?(event.buttonNumber, true, androidPoint(event)) }
    override func otherMouseUp(with event: NSEvent) { onMouseButton?(event.buttonNumber, false, androidPoint(event)) }
    override func mouseMoved(with event: NSEvent) { onMove?(event) }
    override func mouseDragged(with event: NSEvent) { onMove?(event); onDrag?(androidPoint(event)) }
    override func rightMouseDragged(with event: NSEvent) { onMove?(event) }
    override func otherMouseDragged(with event: NSEvent) { onMove?(event) }
    override func scrollWheel(with event: NSEvent) { onScroll?(event, androidPoint(event)) }
}

// Measures frames per second and how old each picture is when it reaches the display.
final class Stats {
    private let lock = NSLock()
    private var shown: [Double] = [], ages: [Double] = []
    private var recent: [(at: Double, age: Double)] = [] // the last two seconds, for the speed display
    func add(shownAt: Double, madeAt: UInt64) {
        guard shownAt > 0 else { return } // skipped: a newer picture replaced it
        let offset = Date().timeIntervalSince1970 - CACurrentMediaTime()
        let age = (shownAt + offset) * 1000 - Double(madeAt) / 1000
        lock.lock(); shown.append(shownAt); ages.append(age)
        recent.append((shownAt, age)); if recent.count > 400 { recent.removeFirst(200) }
        lock.unlock()
    }
    // For the speed display. Android sends a picture only when something changes, so a still screen has no speed.
    func live(_ now: Double = CACurrentMediaTime()) -> String {
        lock.lock(); recent.removeAll { $0.at < now - 2 }; let r = recent.sorted { $0.at < $1.at }; lock.unlock()
        guard r.count > 10, let first = r.first, let last = r.last, now - last.at < 0.5 else { return "still picture" }
        let gap = zip(r.dropFirst(), r).map { $0.at - $1.at }.max()! * 1000, ages = r.map(\.age).sorted()
        return String(format: "%.0f fps   delay %.0f ms   longest gap %.0f ms", Double(r.count - 1) / (last.at - first.at), ages[ages.count / 2], gap)
    }
    // Reports since the last call.
    func report() -> String {
        lock.lock(); let s = shown.sorted(), a = ages.sorted(); shown = []; ages = []; lock.unlock()
        guard s.count > 2 else { return "no new pictures" }
        let gaps = zip(s.dropFirst(), s).map { ($0 - $1) * 1000 }.sorted()
        func at(_ v: [Double], _ p: Double) -> Double { v[Int(Double(v.count - 1) * p)] }
        return String(format: "fps %.1f, gap median %.1f p95 %.1f worst %.1f ms, picture age median %.1f p95 %.1f ms",
                      Double(s.count - 1) / (s.last! - s[0]), at(gaps, 0.5), at(gaps, 0.95), at(gaps, 1), at(a, 0.5), at(a, 0.95))
    }
}

// The mouse's own movement, before macOS speeds it up. Nil if the event doesn't say.
private var hasRaw = false
func rawMove(_ event: NSEvent) -> (Double, Double)? {
    guard let e = event.cgEvent else { return nil }
    let x = e.getDoubleValueField(.eventUnacceleratedPointerMovementX), y = e.getDoubleValueField(.eventUnacceleratedPointerMovementY)
    if x != 0 || y != 0 { hasRaw = true }
    return hasRaw ? (x, y) : nil
}
