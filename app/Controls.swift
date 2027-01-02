import Foundation

// One saved layout, e.g. controls/freefire.json. Positions are pixels on the 1600x900 screen.
struct Layout: Codable {
    struct Stick: Codable { var x, y, radius, sprintRadius: Double; var up, left, down, right, sprint: String }
    struct Aim: Codable { var x, y, sensitivity: Double; var vertical: Double?; var lockKey: String?; var curve: Double?; var raw: Bool? // vertical: up/down speed compared to sideways
        // The two speeds as people set them. Changing one leaves the other alone.
        var speedX: Double { get { sensitivity } set { let y = speedY; sensitivity = min(max(newValue, 0.01), 50); speedY = y } }
        var speedY: Double { get { sensitivity * (vertical ?? 1) } set { vertical = min(max(newValue / sensitivity, 0.1), 5) } }
    }
    struct Button: Codable {
        var name, key: String
        var x, y: Double
        var aims: Bool?      // old way to write kind "drag"
        var kind: String?    // one of Kind; tap if missing
        var ms: Double?      // repeat: time between taps. swipe and zoom: how long it takes
        var x2, y2: Double?  // swipe: where it ends. tap: the other place to tap while an item is in the hand
        var hand: String?    // what it puts in the hand: "item" (gloo wall, grenade) or "weapon"
        var run: [String]?   // script: its steps
        var frees: Bool?     // opens a menu, so the mouse is freed after it
        var type: Kind { get { kind.flatMap(Kind.init) ?? (aims == true ? .drag : .tap) } set { kind = newValue.rawValue; aims = nil } }
    }
    enum Kind: String, CaseIterable { case tap, drag, hold, `repeat`, swipe, zoomIn, zoomOut, script }
    struct Script: Codable { var name, key: String; var run: [String] }
    struct Mark: Codable { var name: String; var x, y, width, height: Int; var match: Double; var pattern: [Int]; var menu: Bool? } // menu: seeing it means a menu is open
    var app: String
    var joystick: Stick
    var noStick: Bool?       // this game has no joystick, so W A S D are free
    var aim: Aim
    var buttons: [Button]
    var scripts: [Script]
    var playingMarks: [Mark] // small patterns that are on screen only while playing
    var itemMark: Mark?      // "Tap to Switch" on the big weapon card: a gloo wall or grenade is in the hand

    // A keymap with nothing on it, for any game.
    static func blank(_ app: String) -> Layout {
        Layout(app: app, joystick: .init(x: 250, y: 680, radius: 110, sprintRadius: 200, up: "W", left: "A", down: "S", right: "D", sprint: "Shift"), noStick: true,
               aim: .init(x: 1205, y: 450, sensitivity: 1, raw: true), buttons: [], scripts: [], playingMarks: [])
    }

    // Brings older and hand-written files into one shape, and keeps every position on the screen.
    mutating func tidy() {
        for (i, s) in scripts.enumerated() { buttons.append(.init(name: s.name, key: s.key, x: 800, y: 120 + Double(i) * 60, kind: "script", run: s.run)) }
        scripts = []
        func inside(_ v: Double, _ max: Double) -> Double { v.isFinite ? Swift.min(Swift.max(v, 0), max) : max / 2 }
        for i in buttons.indices {
            buttons[i].type = buttons[i].type
            buttons[i].x = inside(buttons[i].x, 1599); buttons[i].y = inside(buttons[i].y, 899)
            if let x = buttons[i].x2 { buttons[i].x2 = inside(x, 1599) }
            if let y = buttons[i].y2 { buttons[i].y2 = inside(y, 899) }
            if let ms = buttons[i].ms { buttons[i].ms = ms.isFinite ? min(max(ms, 20), 10000) : 100 }
        }
        joystick.x = inside(joystick.x, 1599); joystick.y = inside(joystick.y, 899)
        joystick.radius = min(max(joystick.radius, 20), 400); joystick.sprintRadius = min(max(joystick.sprintRadius, 20), 800)
        aim.x = inside(aim.x, 1599); aim.y = inside(aim.y, 899)
        aim.sensitivity = aim.sensitivity.isFinite ? min(max(aim.sensitivity, 0.01), 50) : 1
        if let c = aim.curve { aim.curve = c.isFinite && c > 0 ? min(max(c, 10), 10000) : nil }
        if let v = aim.vertical { aim.vertical = v.isFinite ? min(max(v, 0.1), 5) : 1 }
    }
}

// Turns keys and mouse movement into fingers on the Android screen. Used from the main thread only.
final class Controls {
    var layout: Layout { didSet { releaseAll() } }
    let send: ([Finger]) -> Void
    private var free = Array(1...9)               // finger 0 is the plain mouse click
    private var held: Set<String> = []
    private var item = false                       // the last hand key was a gloo wall or grenade
    private var itemAt = 0.0, handRound = 0, seenItem = false
    var sees: ((Layout.Mark) -> Bool)?             // is this mark on the screen now?
    private var buttonFingers: [String: Finger] = [:]
    private var taps: [String: Finger] = [:]       // short taps that haven't ended yet
    private var waiting: [Layout.Button] = []      // pressed during a tap; lands right after it
    private var stays: [String: Finger?] = [:]     // plain holds; nil while waiting for the aim finger to land first
    private var repeats: [String: Int] = [:]       // which round of repeated taps a key is on
    var onFree: (() -> Void)?                      // a key that opens a menu was pressed
    private var stick: Finger?
    private var slideAt = 0.0, lifting = false, sprinting = false
    private var aim: Finger?
    private var startX = 0.0, turned = 0.0, aimY = 0.0, aimFinger = 0, lateX = 0.0, lateY = 0.0 // where the aiming finger started, how far it turned, and its id
    private var waking = Controls.awake, landings = 0, fresh = true, movedAt = 0.0, liftingSoon = false, resting = false, lookedAt = 0.0
    private var scripts: [String: ScriptRun] = [:]
    private var covered: [String: (x: Int, y: Int, until: Double)] = [:] // buttons under a finger now or just before

    init(layout: Layout, send: @escaping ([Finger]) -> Void) { self.layout = layout; self.send = send; self.layout.tidy() }

    func take() -> Int? { free.isEmpty ? nil : free.removeFirst() }
    func give(_ id: Int) { free.append(id) } // to the back, so a finger isn't reused straight away

    // Returns true if the key does something in this layout.
    @discardableResult
    func key(_ key: String, down: Bool) -> Bool {
        let j = layout.joystick
        if down { guard held.insert(key).inserted else { return true } } else { held.remove(key) }
        if layout.noStick != true, key == j.sprint {
            // One press starts a sprint and the next one ends it. The game's sprint button only listens
            // while standing still; while moving, moveStick() slides the thumb up to it instead.
            if down {
                sprinting.toggle()
                if held.isDisjoint(with: [j.up, j.left, j.down, j.right]) { tap(.init(name: "Sprint", key: key, x: j.x, y: j.y - j.sprintRadius)) }
                moveStick()
            }
            return true
        }
        if layout.noStick != true, [j.up, j.left, j.down, j.right].contains(key) { moveStick(); return true }
        if let button = layout.buttons.first(where: { $0.key == key }) {
            // With an item in the hand the last gun waits in the big card, not in the small boxes, so a gun key needs another place.
            var button = button
            if down, let hand = button.hand {
                let back = button.type == .tap && hand != "item" && itemInHand()
                item = hand == "item"; handRound += 1; if item { itemAt = ProcessInfo.processInfo.systemUptime }
                if back, let x = button.x2, let y = button.y2 { button.x = x; button.y = y; tryAgain(button, handRound, 8) }
            }
            switch button.type {
            case .drag: hold(button, down)
            case .hold: stay(button, down)
            case .tap: if down { tap(button) }
            case .repeat: if down { repeats[key, default: 0] += 1; tapAgain(button, repeats[key]!) }
            case .swipe, .zoomIn, .zoomOut, .script: if down { run(button) }
            }
            if down && button.frees == true { DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in self?.onFree?() } }
            return true
        }
        return false
    }

    private func seesItem() -> Bool {
        guard let mark = layout.itemMark, sees?(mark) == true else { return false }
        seenItem = true; return true
    }
    // The screen knows best, because the game can put a gun back by itself. The keys only count when the
    // screen can't tell: just after the key, or when this mark was never seen (another language, say).
    private func itemInHand() -> Bool { seesItem() || item && (!seenItem || justTaken) }
    private var justTaken: Bool { ProcessInfo.processInfo.systemUptime - itemAt < 0.5 }
    // The game refuses to switch for a moment after an item is taken out. So tap again until the item is gone.
    private func tryAgain(_ button: Layout.Button, _ round: Int, _ left: Int) {
        guard left > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.handRound == round else { return }
            if self.seesItem() { self.tap(button) } else if !self.justTaken { return }
            self.tryAgain(button, round, left - 1)
        }
    }

    // The game turns the camera with the first finger that lands on the right side, whatever it lands on.
    // So most buttons get a short tap however long the key is held, and an aiming finger waits for the
    // tap to end. Otherwise holding scope or jump would freeze the aim.
    private func tap(_ button: Layout.Button) {
        guard taps[button.key] == nil, let id = take() else { return }
        let finger = Finger(id: id, x: Int(button.x), y: Int(button.y), down: true)
        taps[button.key] = finger; cover(button.key); send([finger])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in
            self?.endTap(button.key, id)
        }
    }
    private func endTap(_ key: String, _ id: Int) {
        guard var f = taps[key], f.id == id else { return }
        taps[key] = nil; f.down = false; send([f]); give(id)
        guard taps.isEmpty else { return }
        let late = waiting; waiting = []
        for b in late { // fire was pressed during the tap
            hold(b, true)
            if !held.contains(b.key) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in if self?.held.contains(b.key) == false { self?.hold(b, false) } } }
        }
    }

    private func tapAgain(_ button: Layout.Button, _ round: Int) {
        guard held.contains(button.key), repeats[button.key] == round else { return }
        tap(button)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(button.ms ?? 100, 60) / 1000) { [weak self] in self?.tapAgain(button, round) }
    }

    private func run(_ button: Layout.Button) {
        guard scripts[button.key]?.running != true else { return }
        let w = Double(Emulator.screen.width) / 100, h = Double(Emulator.screen.height) / 100, ms = button.ms ?? 200
        var lines = button.run ?? []
        switch button.type {
        case .swipe: lines = ["swipe \(button.x / w) \(button.y / h) \((button.x2 ?? button.x) / w) \((button.y2 ?? button.y - 200) / h) \(ms)"]
        case .zoomIn, .zoomOut: // two fingers moving apart or together
            func at(_ i: Int) -> (String, String) {
                let part = Double(button.type == .zoomIn ? i : 10 - i) / 10, gap = 50 + 200 * part
                return ("\((button.x - gap) / w) \(button.y / h)", "\((button.x + gap) / w) \(button.y / h)")
            }
            lines = ["touchDown 1 \(at(0).0)", "touchDown 2 \(at(0).1)"]
            for i in 1...10 { lines += ["wait \(ms / 10)", "touchMove 1 \(at(i).0)", "touchMove 2 \(at(i).1)"] }
        default: break
        }
        let script = ScriptRun(lines: lines, controls: self)
        scripts[button.key] = script; script.start()
    }

    // A plain hold. The aim finger must land first, so that it keeps turning the camera meanwhile.
    private func stay(_ button: Layout.Button, _ down: Bool) {
        func land() {
            guard let id = take() else { stays[button.key] = nil; return }
            let f = Finger(id: id, x: Int(button.x), y: Int(button.y), down: true)
            stays[button.key] = f; cover(button.key); send([f])
        }
        if down {
            guard stays[button.key] == nil else { return }
            let aiming = aim != nil || !buttonFingers.isEmpty
            guard button.x >= 800, !aiming, taps.isEmpty, let id = take() else { land(); return }
            stays[button.key] = .some(nil)
            aim = Finger(id: id, x: Int(aimHome.0), y: Int(aimHome.1), down: true); landed(aim!); send([aim!])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { [weak self] in
                guard let self, case .some(.none) = self.stays[button.key] else { return }
                land()
                if !self.held.contains(button.key) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in if self?.held.contains(button.key) == false { self?.stay(button, false) } } }
            }
        } else if case .some(.some(var f)) = stays[button.key] {
            stays[button.key] = nil; f.down = false; send([f]); give(f.id); cover(button.key)
        }
    }

    // Fire, and anything else that is dragged to aim, stays down as long as its key.
    private func hold(_ button: Layout.Button, _ down: Bool) {
        if down {
            guard buttonFingers[button.key] == nil else { return }
            guard taps.isEmpty else { waiting.append(button); return }
            liftAim()
            guard let id = take() else { return }
            let finger = Finger(id: id, x: Int(button.x), y: Int(button.y), down: true)
            buttonFingers[button.key] = finger; landed(finger); send([finger])
        } else if var finger = buttonFingers.removeValue(forKey: button.key) {
            finger.down = false; send([finger]); give(finger.id); cover(button.key)
        }
    }

    private func moveStick() {
        let j = layout.joystick
        var dx = 0.0, dy = 0.0
        if held.contains(j.up) { dy -= 1 }
        if held.contains(j.down) { dy += 1 }
        if held.contains(j.left) { dx -= 1 }
        if held.contains(j.right) { dx += 1 }
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else {
            guard var finger = stick, !lifting else { return }
            sprinting = false
            if Double(finger.y) < j.y - j.radius - 1 {
                // Lifting the thumb up at the running icon makes the game run on by itself. Slide back first.
                finger.x = Int(j.x); finger.y = Int(j.y); stick = finger; send([finger]); lifting = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak self] in
                    guard let self, self.lifting, self.stick?.id == finger.id else { return }
                    self.lifting = false; finger.down = false; self.stick = nil; self.send([finger]); self.give(finger.id)
                }
            } else { finger.down = false; send([finger]); give(finger.id); stick = nil }
            return
        }
        lifting = false // pressed again before the thumb was up: keep using it
        var x = Int((j.x + dx / length * j.radius).rounded()), y = Int((j.y + dy / length * j.radius).rounded())
        if sprinting, dy < 0 { // sprinting means sliding all the way up to the running icon
            x = Int((j.x + dx * j.radius).rounded()); y = Int((j.y - j.sprintRadius).rounded())
        }
        if stick == nil {
            if let f = taps[j.sprint] { endTap(j.sprint, f.id) } // two fingers on this side would confuse the game
            guard let id = take() else { return }
            stick = Finger(id: id, x: Int(j.x), y: Int(j.y), down: true)
            send([stick!])
            // A real thumb lands in the middle first, then slides. If the game sees both in one frame, it
            // thinks the thumb landed where it slid to, and doesn't walk. So give it a frame in between.
            slideAt = ProcessInfo.processInfo.systemUptime + 0.025
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.026) { [weak self] in if self?.stick?.id == id { self?.moveStick() } }
        }
        guard ProcessInfo.processInfo.systemUptime >= slideAt else { return }
        guard x != stick!.x || y != stick!.y else { return }
        stick!.x = x; stick!.y = y
        send([stick!])
    }

    // Where an aiming finger may go: well inside the right half. The game takes a spare finger in the
    // left half for the movement thumb, and then the joystick jumps to it and sticks.
    static let aimArea = (left: 880.0, right: 1580.0, top: 20.0, bottom: 880.0)

    // Mouse movement drags a finger, which is how the game turns the camera. The game listens to one
    // such finger only, the first to land. So while fire is held, the fire finger itself is dragged,
    // and otherwise an invisible one. There are never two.
    //
    // Free Fire doesn't turn evenly. Sideways, each pixel turns the camera more the further the finger is
    // from where it started: 1 + distance / 95 times as much. And a movement right after landing is
    // thrown away, and so are its first 15 pixels. So we count in even steps and work out where the finger must be for them (`aim.curve`
    // is that 95), and wake a finger that has just landed before the mouse moves it.
    func look(dx: Double, dy: Double) {
        let dx = dx + lateX, dy = dy + lateY; lateX = 0; lateY = 0
        guard dx != 0 || dy != 0 else { return }
        func later() { lateX += dx; lateY += dy }
        lookedAt = ProcessInfo.processInfo.systemUptime
        let moveX = dx * speed, moveY = dy * speed * (layout.aim.vertical ?? 1)
        let fire = layout.buttons.first { $0.type == .drag && buttonFingers[$0.key] != nil }
        let home = fire.map { ($0.x, $0.y) } ?? aimHome
        var finger = fire.map { buttonFingers[$0.key]! } ?? aim
        if let f = finger {
            if aimFinger != f.id { landed(f) }
            guard waking == Controls.awake else { later(); return }
            // While a right-side button is held, a new aim finger would be ignored, so stop at the edge instead.
            let staying = stays.values.contains { ($0?.x ?? 0) >= 800 }
            if !staying, !fresh, !fits(moveX, moveY) {
                guard taps.isEmpty else { later(); return }
                let wait = curve == nil ? 0 : movedAt + Controls.frame - lookedAt
                if wait > 0 { // the game must see the last movement before the finger goes up, or that is lost too
                    later()
                    if !liftingSoon { liftingSoon = true; DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.001) { [weak self] in self?.liftingSoon = false; self?.look(dx: 0, dy: 0) } }
                    return
                }
                finger!.down = false; send([finger!]); give(f.id); finger = nil; aim = nil // ran out of room: lift and start again
            }
        }
        if finger == nil {
            guard taps.isEmpty else { later(); return }
            guard let id = take() else { if let fire { buttonFingers[fire.key] = nil }; return }
            finger = Finger(id: id, x: Int(home.0), y: Int(home.1), down: true)
            if let fire { buttonFingers[fire.key] = finger } else { aim = finger }
            landed(finger!); send([finger!])
            guard waking == Controls.awake else { later(); return }
        }
        let area = Controls.aimArea
        let wanted = turned + moveX
        turned = min(max(wanted, even(area.left - startX)), even(area.right - startX)); fresh = false
        if curve != nil, stays.isEmpty, wanted != turned { // a very fast flick goes on after the next landing
            lateX += (wanted - turned) / speed
            DispatchQueue.main.asyncAfter(deadline: .now() + Controls.frame) { [weak self] in self?.look(dx: 0, dy: 0) }
        }
        aimY = min(max(aimY + moveY, area.top), area.bottom)
        let x = Int((startX + uneven(turned)).rounded()), y = Int(aimY.rounded())
        if x != finger!.x || y != finger!.y { finger!.x = x; finger!.y = y; movedAt = lookedAt; send([finger!]) }
        if let fire { buttonFingers[fire.key] = finger } else { aim = finger }
        if curve != nil, fire == nil { startAgainWhenStill() }
    }

    // Free Fire counts in Android's real pixels: at 1080p it turns 1.2 times as fast as at 900p, its curve bends sooner
    // and a finger wakes sooner. This evens it out, so the aim feels the same at every resolution. Other games may not
    // do that, and only Free Fire's keymap has a curve.
    private var shrink: Double { Double(Emulator.screen.height) / Double(Emulator.real.height) }
    private var speed: Double { layout.aim.sensitivity * (curve == nil ? 1 : shrink) }
    private var curve: Double? { layout.aim.curve.flatMap { $0 > 0 ? $0 * shrink : nil } }
    // Finger distance to even steps, and back.
    private func even(_ d: Double) -> Double { curve.map { d + d * abs(d) / (2 * $0) } ?? d }
    private func uneven(_ u: Double) -> Double { curve.map { k in (u < 0 ? -1 : 1) * k * ((1 + 2 * abs(u) / k).squareRoot() - 1) } ?? u }

    // Far from the start, one pixel turns a lot, which looks jerky. So with a curve, start again earlier.
    private static let farthest = 350.0
    private func fits(_ moveX: Double, _ moveY: Double) -> Bool {
        let area = Controls.aimArea, d = uneven(turned + moveX), x = startX + d, y = aimY + moveY
        return x >= area.left && x <= area.right && y >= area.top && y <= area.bottom && (curve == nil || abs(d) <= Controls.farthest)
    }

    // After landing, a finger has to stay where it is until the game has seen it there. Otherwise the game
    // thinks it landed where it moved to, and that movement is lost. Free Fire may draw only 30 pictures a second.
    // It also ignores slow movement within about 16 pixels of that place. So unless the mouse is already moving fast,
    // the finger goes to just before that and then a little further, which turns the view by a third of a degree.
    private static let frame = 0.04, awake = 4
    private func landed(_ f: Finger) {
        aimFinger = f.id; startX = Double(f.x); aimY = Double(f.y); turned = 0; fresh = true
        landings += 1; waking = curve == nil ? Controls.awake : 0
        if waking == 0 { wakeSoon(landings) }
    }
    private func wakeSoon(_ landing: Int, in wait: Double = Controls.frame) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.landings == landing, self.waking < Controls.awake else { return }
            let fire = self.layout.buttons.first { $0.type == .drag && self.buttonFingers[$0.key] != nil }
            guard var f = fire.map({ self.buttonFingers[$0.key]! }) ?? self.aim, f.id == self.aimFinger else { return }
            let fast = 20 * self.shrink, speed = self.speed
            if self.waking < 2, abs(self.uneven(self.lateX * speed)) > fast || abs(self.lateY * speed) > fast { self.waking = Controls.awake }
            else if self.waking == 0 { self.waking = 1; self.wakeSoon(landing, in: 0.02) }
            else if self.waking == 3 { self.waking = Controls.awake }
            else { // slowly: every step needs a picture of its own
                let side = self.startX + 25 < Controls.aimArea.right ? 1.0 : -1.0, d = side * ((self.waking == 1 ? 14 : 18) * self.shrink).rounded()
                f.x = Int(self.startX + d); self.turned = self.even(d); self.waking += 1; self.send([f])
                if let fire { self.buttonFingers[fire.key] = f } else { self.aim = f }
                self.wakeSoon(landing, in: self.waking == 3 ? Controls.frame : 0.06)
            }
            if self.waking == Controls.awake { self.look(dx: 0, dy: 0) }
        }
    }

    // When the mouse rests, put the finger back at its start, so it rarely runs out of room mid-turn.
    private func startAgainWhenStill() {
        guard !resting else { return }
        resting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            self.resting = false
            guard var f = self.aim, self.aimFinger == f.id, self.waking == Controls.awake, abs(self.uneven(self.turned)) > 120 || abs(self.aimY - self.aimHome.1) > 150 else { return }
            guard ProcessInfo.processInfo.systemUptime - self.lookedAt > 0.13, self.taps.isEmpty, self.stays.isEmpty, self.buttonFingers.isEmpty else { self.startAgainWhenStill(); return }
            f.down = false; self.send([f]); self.give(f.id); self.aim = nil
            guard let id = self.take() else { return }
            let new = Finger(id: id, x: Int(self.aimHome.0), y: Int(self.aimHome.1), down: true)
            self.aim = new; self.landed(new); self.send([new])
        }
    }
    private var aimHome: (Double, Double) {
        let a = Controls.aimArea
        return (min(max(layout.aim.x, a.left), a.right), min(max(layout.aim.y, a.top), a.bottom))
    }
    private func liftAim() { if var f = aim { f.down = false; send([f]); give(f.id); aim = nil } }

    // The game moves and redraws a button while a finger is on it, so for that time it can't be used to
    // tell whether a match is on. The other marks still can, so an opened menu is noticed even then.
    private func cover(_ key: String) {
        guard let b = layout.buttons.first(where: { $0.key == key }) else { return }
        covered[key] = (Int(b.x), Int(b.y), ProcessInfo.processInfo.systemUptime + 0.5) // it needs a moment to spring back
    }
    func marksToCheck() -> [Layout.Mark] {
        let now = ProcessInfo.processInfo.systemUptime
        for key in Array(buttonFingers.keys) + Array(stays.keys) { cover(key) }
        covered = covered.filter { $0.value.until > now }
        let hidden = Set(layout.playingMarks.filter { m in
            covered.values.contains { $0.x >= m.x && $0.x < m.x + m.width && $0.y >= m.y && $0.y < m.y + m.height }
        }.map(\.name))
        return layout.playingMarks.filter { !hidden.contains($0.name) }
    }

    // Lifts every finger, so nothing stays pressed when a menu opens or the window loses focus.
    func releaseAll() {
        scripts.values.forEach { $0.stop() }; scripts = [:]
        held = []; moveStick(); sprinting = false
        let fingers: [Finger] = [aim].compactMap { $0 } + Array(buttonFingers.values) + Array(taps.values) + stays.values.compactMap { $0 }
        aim = nil; buttonFingers = [:]; stays = [:]; taps = [:]; waiting = []; lateX = 0; lateY = 0
        for var finger in fingers { finger.down = false; send([finger]); give(finger.id) }
    }
}

// Runs a script: a list of simple steps. Positions are percentages of the screen, as in BlueStacks.
//   tap 50 50        tap 50 50 80 (hold 80 ms)      wait 100
//   swipe 20 50 80 50 200       touchDown 1 50 50   touchMove 1 60 50   touchUp 1
//   loop 3 ... loopEnd
final class ScriptRun {
    private(set) var running = false
    private let steps: [[String]]
    private weak var controls: Controls?
    private var position = 0
    private var loops: [(start: Int, left: Int)] = []
    private var fingers: [String: Finger] = [:]

    init(lines: [String], controls: Controls) {
        steps = lines.map { $0.split(separator: " ").map(String.init) }.filter { !$0.isEmpty }
        self.controls = controls
    }
    func start() { running = true; next() }
    func stop() {
        running = false
        for name in Array(fingers.keys) { up(name) }
    }

    // The first step that isn't understood, if there is one.
    static func problem(_ lines: [String]) -> String? {
        let needs = ["tap": 2, "wait": 1, "swipe": 4, "touchdown": 3, "touchmove": 3, "touchup": 1, "loop": 1, "loopend": 0]
        for (i, line) in lines.enumerated() {
            let s = line.split(separator: " "); guard let word = s.first?.lowercased() else { continue }
            guard let n = needs[word] else { return "Line \(i + 1): \(s[0]) isn't a step" }
            guard s.count > n, s.dropFirst().allSatisfy({ Double($0)?.isFinite == true }) else { return "Line \(i + 1): \(s[0]) needs \(n) number\(n == 1 ? "" : "s")" }
        }
        return nil
    }
    private func place(_ x: String, _ y: String) -> (Int, Int)? {
        guard let a = Double(x), let b = Double(y) else { return nil }
        guard a.isFinite, b.isFinite, abs(a) < 1000, abs(b) < 1000 else { return nil }
        return (Int((a / 100 * Double(Emulator.screen.width)).rounded()), Int((b / 100 * Double(Emulator.screen.height)).rounded()))
    }
    private func down(_ name: String, _ at: (Int, Int)) {
        guard let c = controls, fingers[name] == nil, let id = c.take() else { return }
        fingers[name] = Finger(id: id, x: at.0, y: at.1, down: true); c.send([fingers[name]!])
    }
    private func move(_ name: String, _ at: (Int, Int)) {
        guard var f = fingers[name] else { return }
        f.x = at.0; f.y = at.1; fingers[name] = f; controls?.send([f])
    }
    private func up(_ name: String) {
        guard var f = fingers.removeValue(forKey: name) else { return }
        f.down = false; controls?.send([f]); controls?.give(f.id)
    }
    private func after(_ ms: Double, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(ms, 0) / 1000) { [weak self] in if self?.running == true { work() } }
    }

    private func next() {
        guard running, position < steps.count else { stop(); return }
        let s = steps[position]; position += 1
        switch (s[0].lowercased(), s.count) {
        case ("tap", 3...):
            guard let at = place(s[1], s[2]) else { break }
            down("tap", at)
            after(s.count > 3 ? Double(s[3]) ?? 50 : 50) { self.up("tap"); self.next() }
            return
        case ("wait", 2...): after(Double(s[1]) ?? 0) { self.next() }; return
        case ("swipe", 5...):
            guard let from = place(s[1], s[2]), let to = place(s[3], s[4]) else { break }
            let count = max(Int((s.count > 5 ? Double(s[5]) ?? 200 : 200) / 10), 1)
            down("swipe", from)
            func slide(_ i: Int) {
                move("swipe", (from.0 + (to.0 - from.0) * i / count, from.1 + (to.1 - from.1) * i / count))
                after(10) { if i < count { slide(i + 1) } else { self.up("swipe"); self.next() } }
            }
            slide(1); return
        case ("touchdown", 4...): if let at = place(s[2], s[3]) { down("t" + s[1], at) }
        case ("touchmove", 4...): if let at = place(s[2], s[3]) { move("t" + s[1], at) }
        case ("touchup", 2...): up("t" + s[1])
        case ("loop", 2...): loops.append((position, max(Int(s[1]) ?? 1, 1)))
        case ("loopend", _):
            if let last = loops.indices.last {
                loops[last].left -= 1
                if loops[last].left > 0 { position = loops[last].start } else { loops.removeLast() }
            }
        default: NSLog("Octothumb: script step not understood: %@", s.joined(separator: " "))
        }
        after(1) { self.next() } // never blocks, even in a loop with no waits
    }
}

// Decides whether a match is being played, by looking for buttons that only show then.
// Marks with the same name are alternatives: any one of them will do.
func isPlaying(_ pixels: UnsafeRawPointer, _ marks: [Layout.Mark]) -> Bool {
    if marks.contains(where: { $0.menu == true && similarity(pixels, $0) >= $0.match }) { return false }
    let groups = Dictionary(grouping: marks.filter { $0.menu != true }, by: \.name).values
    return !groups.isEmpty && groups.allSatisfy { $0.contains { similarity(pixels, $0) >= $0.match } }
}

// How alike a mark and the screen are, from -1 to 1. It ignores overall brightness,
// because the buttons are see-through and the scenery behind them changes.
// A mark that is much darker than it should be is behind an open menu, and counts as missing.
func similarity(_ pixels: UnsafeRawPointer, _ mark: Layout.Mark) -> Double {
    let grid = Int(Double(mark.pattern.count).squareRoot())
    guard grid > 0, grid * grid == mark.pattern.count else { return 0 }
    let bytes = pixels.assumingMemoryBound(to: UInt8.self)
    var seen = [Double](); seen.reserveCapacity(grid * grid)
    for gy in 0..<grid {
        for gx in 0..<grid {
            var sum = 0
            for k in 0..<4 { // average four pixels in each square
                let x = mark.x + (gx * 2 + k % 2) * mark.width / (grid * 2), y = mark.y + (gy * 2 + k / 2) * mark.height / (grid * 2)
                let spot = Emulator.pixel(x, y), at = (spot.y * Emulator.real.width + spot.x) * 4
                sum += Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2])
            }
            seen.append(Double(sum) / 12)
        }
    }
    func brightest(_ v: [Double]) -> Double { v.sorted().suffix(v.count / 10).reduce(0, +) }
    guard brightest(seen) > 0.6 * brightest(mark.pattern.map(Double.init)) else { return 0 }
    let n = Double(seen.count), a = seen.reduce(0, +) / n, b = Double(mark.pattern.reduce(0, +)) / n
    var both = 0.0, left = 0.0, right = 0.0
    for i in seen.indices {
        let p = seen[i] - a, q = Double(mark.pattern[i]) - b
        both += p * q; left += p * p; right += q * q
    }
    return left > 0 && right > 0 ? both / (left * right).squareRoot() : 0
}
