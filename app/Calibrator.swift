import SwiftUI

// Finds the aim speed that fits this mouse, this hand and the game's own sensitivity setting:
// 1. it turns the camera round by itself and sees when the same view comes back, so it knows how much
//    finger movement the game wants for a full turn;
// 2. the player swipes the mouse as far as a half turn should take, three times.
// The mouse's DPI doesn't need to be known, because both are counted in the mouse's own steps.
final class Calibrator: ObservableObject {
    enum Step: Equatable { case off, intro, turning, lost, swipe, feel }
    @Published private(set) var step = Step.off { didSet { if step != oldValue { quietSince = ProcessInfo.processInfo.systemUptime; onStep?(step) } } }
    var onStep: ((Step) -> Void)?
    private var quietSince = 0.0 // a forgotten step stops by itself, so the mouse is never kept
    @Published private(set) var swipes: [Double] = []
    @Published private(set) var swiping = false
    @Published private(set) var speed = 1.0
    @Published private(set) var note = ""
    private(set) var fullTurn = 0.0 // even steps for one full turn
    private let controls: Controls
    private let pixels: () -> UnsafeRawPointer?
    private let canTurn: () -> Bool
    private let done: (Double?) -> Void   // the new speed, or nil to keep the old one
    private var timer: Timer?, views: [[Float]] = [], before = Layout.Aim(x: 0, y: 0, sensitivity: 1)
    private var sum = 0.0, movedAt = 0.0
    static let perTick = 12.0, curve = 95.0

    init(controls: Controls, pixels: @escaping () -> UnsafeRawPointer?, canTurn: @escaping () -> Bool, done: @escaping (Double?) -> Void) {
        self.controls = controls; self.pixels = pixels; self.canTurn = canTurn; self.done = done
    }
    var on: Bool { step != .off }

    func start() { guard !on else { return }; before = controls.layout.aim; note = ""; step = .intro }
    func cancel() { guard on else { return }; finish(nil) }

    // Returns true if the key was for us. While we are on, no key reaches the game.
    func key(_ name: String?) {
        switch (step, name) {
        case (_, "Escape"): cancel()
        case (.intro, "Return"), (.intro, "Space"), (.lost, "Return"), (.lost, "Space"): turn()
        case (.feel, "Return"), (.feel, "Space"): finish(speed)
        case (.feel, "="), (.feel, "Right"), (.feel, "Up"): set(speed * 1.05)
        case (.feel, "-"), (.feel, "Left"), (.feel, "Down"): set(speed / 1.05)
        case (.feel, "R"), (.swipe, "R"): swipes = []; sum = 0; swiping = false; controls.releaseAll(); step = .swipe
        default: break
        }
    }

    // Mouse movement in the mouse's own steps.
    func move(_ dx: Double, _ dy: Double) {
        if dx != 0 || dy != 0 { quietSince = ProcessInfo.processInfo.systemUptime }
        if step == .feel { controls.look(dx: dx, dy: dy) }
        guard step == .swipe else { return }
        movedAt = ProcessInfo.processInfo.systemUptime; sum += dx; swiping = true
    }

    private func finish(_ result: Double?) {
        timer?.invalidate(); timer = nil; controls.releaseAll(); views = []
        controls.layout.aim = before; step = .off
        done(result)
    }
    private func set(_ s: Double) { speed = min(max(s, 0.01), 50); controls.layout.aim.sensitivity = speed }

    func turn() {
        guard canTurn() else { note = "Octothumb can't see the fire button yet. Stand in Training or the gun try-out, and close any menu or message."; return }
        note = ""; views = []; controls.releaseAll()
        controls.layout.aim.sensitivity = 1; controls.layout.aim.curve = Self.curve; controls.layout.aim.raw = true
        step = .turning
        var ticks = -30 // stand still first, so the last movement is over
        let t = Timer(timeInterval: 1 / 60.0, repeats: true) { [weak self] _ in
            guard let self, let p = self.pixels() else { return }
            ticks += 1; guard ticks > 0 else { return }
            self.controls.look(dx: Self.perTick, dy: 0)
            self.views.append(Self.view(p))
            guard [460, 620, 900].contains(ticks) else { return }
            if let lap = Self.lap(self.views) { self.turned(lap * Self.perTick) } else if ticks == 900 { self.timer?.invalidate(); self.controls.releaseAll(); self.step = .lost }
        }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    private func turned(_ steps: Double) {
        timer?.invalidate(); controls.releaseAll(); views = []
        fullTurn = steps; swipes = []; sum = 0; swiping = false; step = .swipe
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.checkSwipe() }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    func checkSwipe() {
        if ProcessInfo.processInfo.systemUptime - quietSince > 20 { cancel(); return }
        guard step == .swipe, swiping, ProcessInfo.processInfo.systemUptime - movedAt > 0.35 else { return }
        let length = abs(sum); sum = 0; swiping = false
        guard length > 60 else { return } // a twitch, not a swipe
        swipes.append(length)
        guard swipes.count == 3 else { return }
        controls.releaseAll(); set(Self.speed(fullTurn: fullTurn, swipes: swipes)); step = .feel; quietSince = ProcessInfo.processInfo.systemUptime
    }
    static func speed(fullTurn: Double, swipes: [Double]) -> Double { fullTurn / 2 / swipes.sorted()[swipes.count / 2] }

    // The scenery as light and dark steps from left to right. The character and the buttons are left out.
    static func view(_ raw: UnsafeRawPointer) -> [Float] {
        let p = raw.assumingMemoryBound(to: UInt8.self); var o: [Float] = []
        for y in stride(from: 110, to: 400, by: 24) {
            var last: Float?
            for x in stride(from: 390, to: 1130, by: 20) {
                if (x > 570 && x < 790 && y > 300) || (x > 960 && y > 240 && y < 390) || (x > 640 && x < 960 && y < 120) { last = nil; continue }
                var s = 0; for dy in stride(from: 0, to: 20, by: 5) { for dx in stride(from: 0, to: 20, by: 5) { let spot = Emulator.pixel(x + dx, y + dy), a = (spot.y * Emulator.real.width + spot.x) * 4; s += Int(p[a]) + Int(p[a + 1]) + Int(p[a + 2]) } }
                let now = Float(s) / 48; if let last { o.append(min(max(now - last, -50), 50)) }; last = now
            }
        }
        let size = max(o.reduce(0) { $0 + $1 * $1 }.squareRoot(), 1); return o.map { $0 / size }
    }

    // How many views apart the same views come back, or nil if that isn't clear. Compares the whole turn with
    // itself, allowing for small stumbles, so look-alike walls can't fool it.
    static func lap(_ v: [[Float]]) -> Double? {
        let least = 40, most = v.count - 60; guard most > least * 2 else { return nil }
        let rows = stride(from: 0, to: v.count, by: 3).map { i in (i..<v.count).map { j in zip(v[i], v[j]).reduce(Float(0)) { $0 + $1.0 * $1.1 } } }
        var score = [Double](repeating: 0, count: most), place = score
        for g in least..<most {
            var s = 0.0, at = 0.0, n = 0.0
            for row in rows where row.count > g + 2 { let k = (g - 2...g + 2).max { row[$0] < row[$1] }!; s += Double(row[k]); at += Double(k); n += 1 }
            score[g] = s / n; place[g] = at / n
        }
        let range = score[least..<most], best = range.max()!, usual = range.sorted()[range.count / 2]
        guard best > 0.45, best > usual + 0.25, let away = range.firstIndex(where: { $0 < best * 0.6 }) else { return nil }
        // Two turns match as well as one, so take the first peak that is about as good as the best.
        guard var g = range[away...].firstIndex(where: { $0 > best * 0.85 }) else { return nil }
        g = (g...min(most - 1, g + g / 10)).max { score[$0] < score[$1] }!
        return place[g]
    }
}

struct CalibratorView: View {
    @ObservedObject var calibrator: Calibrator
    var body: some View {
        if calibrator.on {
            VStack(spacing: 10) {
                switch calibrator.step {
                case .intro:
                    title("Set up your mouse")
                    Text("Stand still in Training or the gun try-out. First the camera turns round by itself for about 8 seconds. Then you swipe the mouse three times.")
                    buttons("Start")
                case .turning:
                    title("Measuring the game…"); Text("Hands off the mouse for a few seconds.")
                    ProgressView().controlSize(.small)
                    keys("Esc to stop")
                case .lost:
                    title("That didn't work"); Text("The view wasn't clear enough. Stand in the middle of the first Training room and try again.")
                    buttons("Try again")
                case .swipe:
                    title("Swipe for a half turn")
                    Text("Move the mouse to the right as far as you want it to take to look behind you. Then stop, and do it again. The camera stays still for now.")
                    HStack(spacing: 8) { ForEach(0..<3, id: \.self) { i in Circle().fill(i < calibrator.swipes.count ? Color.orange : Color.white.opacity(i == calibrator.swipes.count && calibrator.swiping ? 0.6 : 0.2)).frame(width: 12, height: 12) } }
                    keys("R to start over, Esc to stop and get the mouse back")
                case .feel:
                    title("Try it"); Text("Look around. Your swipe should now turn you right round to look behind you.")
                    Text(String(format: "Speed %.2f", calibrator.speed)).monospacedDigit().foregroundStyle(.orange)
                    keys("+ faster, − slower, R to swipe again, Return to keep it, Esc to cancel")
                case .off: EmptyView()
                }
                if !calibrator.note.isEmpty { Text(calibrator.note).foregroundStyle(.orange) }
            }
            .multilineTextAlignment(.center).font(.title3).foregroundStyle(.white)
            .padding(24).frame(width: 520).background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.orange, lineWidth: 2))
            // in the middle, where it can't be missed; lower down while looking around
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: calibrator.step == .feel ? .bottom : .center).padding(.bottom, calibrator.step == .feel ? 24 : 0)
        }
    }
    private func buttons(_ start: String) -> some View {
        HStack { Button("Cancel (Esc)") { calibrator.cancel() }; Button("\(start) (Return)") { calibrator.turn() }.buttonStyle(.borderedProminent) }.controlSize(.large)
    }
    private func title(_ t: String) -> some View { Text(t).font(.title.bold()) }
    private func keys(_ t: String) -> some View { Text(t).font(.callout).foregroundStyle(.white.opacity(0.65)) }
}

// Shows the calibrator over the game. Only its buttons catch clicks.
final class CalibratorOverlay: NSHostingView<CalibratorView> {
    override func hitTest(_ point: NSPoint) -> NSView? { [.intro, .lost].contains(rootView.calibrator.step) ? super.hitTest(point) : nil }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
