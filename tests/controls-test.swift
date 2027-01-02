// Checks which fingers the controls press, without Android.  Run: scripts/test.sh
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { failures += 1 } }
func wait(_ ms: Double) { RunLoop.main.run(until: Date().addingTimeInterval(ms / 1000)) }

var layout = Layout(app: "", joystick: .init(x: 200, y: 600, radius: 100, sprintRadius: 200, up: "W", left: "A", down: "S", right: "D", sprint: "Shift"),
                    aim: .init(x: 1100, y: 500, sensitivity: 2), buttons: [.init(name: "Fire", key: "Mouse1", x: 1300, y: 600, aims: true), .init(name: "Jump", key: "Space", x: 1500, y: 600)],
                    scripts: [.init(name: "Two taps", key: "G", run: ["tap 50 50 20", "wait 20", "loop 2", "tap 25 10 10", "loopEnd"]), .init(name: "Endless", key: "X", run: ["loop 99999", "touchDown 1 10 10", "wait 5", "loopEnd"])], playingMarks: [])
var sent: [Finger] = []
let controls = Controls(layout: layout) { sent += $0 }
func down() -> Int { // fingers still on the screen
    var state: [Int: Bool] = [:]; for f in sent { state[f.id] = f.down }; return state.values.filter { $0 }.count
}

controls.key("W", down: true)
check(sent.count == 1, "W lands first and waits a frame"); wait(60)
check(sent.count == 2 && sent[0].y == 600 && sent[1].y == 500 && sent[1].x == 200, "W lands in the middle, then slides up")
controls.key("D", down: true)
check(sent.last!.x == 271 && sent.last!.y == 529, "W+D goes diagonally at the same distance")
controls.key("Shift", down: true); check(sent.last!.x == 300 && sent.last!.y == 400, "Shift slides up to the running icon")
controls.look(dx: 1, dy: 0); controls.key("Mouse1", down: true); controls.look(dx: 10, dy: -5); controls.key("Space", down: true)
check(down() == 3, "move, fire and jump at once; the aim finger makes way for fire")
check(Set(sent.map(\.id)).count == 4, "each has its own finger")
check(sent[sent.count - 2].x == 1320 && sent[sent.count - 2].y == 590, "mouse movement is multiplied by the aim speed")
let before = sent.count; controls.key("Space", down: true); check(sent.count == before, "a repeated key press is ignored")
wait(80); check(down() == 2, "jump ends by itself while its key is still held")
for _ in 0..<200 { controls.look(dx: 20, dy: 0) }
check(sent.allSatisfy { $0.x <= 1580 } && down() == 2, "aim lifts and restarts at the edge")
controls.releaseAll(); wait(60); check(down() == 0, "releaseAll lifts everything")
sent = []; controls.key("G", down: true); controls.key("G", down: false); wait(250)
check(sent.filter(\.down).count == 3 && sent[0].x == 800 && sent[0].y == 450 && down() == 0, "script taps three times, once per press")
controls.key("X", down: true); wait(50); controls.releaseAll(); let after = sent.count; wait(60)
check(sent.count == after && down() == 0, "releaseAll stops a running script")
for _ in 0..<50 { for k in ["W", "Mouse1", "Space"] { controls.key(k, down: true); controls.key(k, down: false) } }
wait(150); check(down() == 0 && sent.allSatisfy { (1...9).contains($0.id) }, "fingers are always given back")

// Sprint: never lift the thumb up at the icon, or the game keeps running by itself.
controls.releaseAll(); wait(60); sent = []
controls.key("W", down: true); controls.key("Shift", down: true); wait(60); check(sent.last!.y == 400, "sprinting")
controls.key("W", down: false); check(sent.last!.y == 600 && down() == 1, "letting go slides back first"); wait(60); check(down() == 0 && sent.last!.y == 600, "then lifts")
controls.key("W", down: true); wait(60); controls.key("W", down: false); controls.key("W", down: true); wait(80); check(sent.last!.y == 500 && down() == 1, "a quick second press works")
controls.key("Shift", down: false); controls.key("Shift", down: true); controls.key("Shift", down: false); check(sent.last!.y == 400 && down() == 1, "letting go of Shift keeps sprinting")
controls.key("Shift", down: true); check(sent.last!.y == 500, "pressing it again goes back to a normal run")
controls.key("Shift", down: false); controls.key("W", down: false); wait(60); check(down() == 0, "and W still stops")
sent = []; controls.key("Shift", down: true); controls.key("Shift", down: false); wait(80)
check(sent.count == 2 && sent[0].x == 200 && sent[0].y == 400 && down() == 0, "standing still, Shift taps the sprint button")
controls.key("W", down: true); wait(60); check(sent.last!.y == 400, "W then carries on sprinting"); controls.key("W", down: false); wait(80)
sent = []; controls.key("Shift", down: true); controls.key("W", down: true); wait(60)
check(!sent[1].down && sent[2].down && sent.last!.y == 400 && down() == 1, "Shift and W together: the tap ends before the thumb lands")
controls.key("Shift", down: false); controls.key("W", down: false); wait(80)
controls.key("W", down: true); wait(60); check(sent.last!.y == 500, "the next walk is a normal one"); controls.key("W", down: false); wait(60)

// The stuck joystick: while firing, the aim finger must never come near the left half (x < 800).
sent = []; controls.key("Mouse1", down: true)
for _ in 0..<2000 { controls.look(dx: .random(in: -400...300), dy: .random(in: -200...200)) }
check(sent.allSatisfy { $0.x >= 880 } && down() == 1, "2000 wild flicks while firing never enter the movement side")
controls.layout.aim.x = 300; sent = []; controls.look(dx: -50, dy: 0)
check(sent.allSatisfy { $0.x >= 880 }, "not even if the layout puts the aim start there")
controls.layout.aim.x = 1100

// Only one finger may be on the right side when an aiming finger lands, or the camera freezes.
controls.releaseAll(); sent = []
controls.key("Space", down: true); controls.look(dx: 30, dy: 0); check(sent.count == 1, "aim waits while jump is being tapped")
wait(80); controls.look(dx: 1, dy: 0); check(sent.last!.x == 1162 && down() == 1, "then lands and catches up")
controls.key("Space", down: false); controls.key("Space", down: true); controls.key("Mouse1", down: true); controls.key("Mouse1", down: false)
wait(200); check(sent.contains { $0.x == 1300 && $0.y == 600 && $0.down } && down() == 0, "a quick shot during a jump still fires")
func landsAlone(_ list: [Finger]) -> Bool {
    var on: [Int: Bool] = [:]
    for f in list {
        if f.down && on[f.id] == nil { if (f.x == 1300 && f.y == 600 || f.x == 1100 && f.y == 500) && !on.isEmpty { return false }; on[f.id] = true }
        if !f.down { on[f.id] = nil }
    }
    return true
}
controls.releaseAll(); sent = []
for _ in 0..<400 {
    switch Int.random(in: 0..<6) {
    case 0: controls.key("Space", down: true)
    case 1: controls.key("Space", down: false)
    case 2: controls.key("Mouse1", down: true)
    case 3: controls.key("Mouse1", down: false)
    default: controls.look(dx: .random(in: -300...300), dy: .random(in: -90...90))
    }
    if Int.random(in: 0..<3) == 0 { wait(Double.random(in: 1...20)) }
}
check(landsAlone(sent) && sent.allSatisfy { $0.x >= 880 }, "400 random presses and flicks: an aiming finger always lands alone")
controls.key("Space", down: false); controls.key("Mouse1", down: false); wait(200); controls.releaseAll(); check(down() == 0, "and nothing stays pressed")

// Holding fire hides the fire button from the match check, but not the rest.
controls.layout.playingMarks = [.init(name: "fire button", x: 1240, y: 540, width: 120, height: 120, match: 0.6, pattern: []), .init(name: "gear", x: 270, y: 0, width: 50, height: 50, match: 0.6, pattern: [])]
wait(600); check(controls.marksToCheck().count == 2, "both marks are checked normally")
controls.key("Mouse1", down: true); check(controls.marksToCheck().map(\.name) == ["gear"], "only the gear while firing")
controls.key("Mouse1", down: false); check(controls.marksToCheck().count == 1, "and for a moment after")
wait(600); check(controls.marksToCheck().count == 2, "then both again")

// The other kinds of key.
func only(_ b: Layout.Button) { controls.releaseAll(); wait(60); controls.layout.buttons = [b]; sent = [] }
only(.init(name: "r", key: "F", x: 300, y: 300, kind: "repeat", ms: 80))
controls.key("F", down: true); wait(420); controls.key("F", down: false); wait(150)
let taps = sent.filter(\.down).count; check((4...6).contains(taps) && down() == 0, "repeated taps while held (\(taps) in 0.42 s)")
sent = []; wait(200); check(sent.isEmpty, "and none after letting go")
only(.init(name: "h", key: "F", x: 1400, y: 300, kind: "hold"))
controls.key("F", down: true); check(sent.count == 1 && sent[0].x == 1100, "a hold puts the aim finger down first"); wait(60)
check(sent.last!.x == 1400 && down() == 2, "then holds the button"); wait(300); check(down() == 2, "for as long as the key is down")
for _ in 0..<50 { controls.look(dx: -40, dy: 0) }; check(down() == 2 && sent.allSatisfy { $0.x >= 880 }, "aiming still works and stays out of the movement side")
controls.key("F", down: false); check(down() == 1, "letting go lifts the button")
only(.init(name: "h", key: "F", x: 1400, y: 300, kind: "hold")); controls.key("F", down: true); controls.key("F", down: false); wait(150)
check(sent.contains { $0.x == 1400 && $0.down }, "a very short hold still presses"); controls.releaseAll(); check(down() == 0, "and lets go")
func settle() { wait(350); for _ in 0..<100 where down() != 0 { wait(50) } } // a slow Mac may need longer
only(.init(name: "s", key: "F", x: 400, y: 800, kind: "swipe", ms: 100, x2: 500, y2: 200))
controls.key("F", down: true); settle(); check(sent.first!.x == 400 && sent.first!.y == 800 && sent.last!.x == 500 && sent.last!.y == 200 && down() == 0, "a swipe goes from start to end")
only(.init(name: "z", key: "F", x: 800, y: 450, kind: "zoomIn", ms: 100))
controls.key("F", down: true); settle(); check(Set(sent.map(\.id)).count == 2 && sent.map(\.x).min()! == 550 && sent.map(\.x).max()! == 1050 && down() == 0, "zoom moves two fingers apart")
var freed = 0; controls.onFree = { freed += 1 }
only(.init(name: "m", key: "F", x: 800, y: 450, frees: true)); controls.key("F", down: true); wait(120); check(freed == 1 && down() == 0, "a menu key taps and then frees the mouse")
do { var l = layout; l.scripts = []; l.buttons = [.init(name: "Gloo", key: "Q", x: 1159, y: 688, kind: "drag", hand: "item"), .init(name: "Gun", key: "WheelUp", x: 1345, y: 195, x2: 1345, y2: 105, hand: "weapon"), .init(name: "Melee", key: "WheelDown", x: 1550, y: 195, hand: "weapon"), .init(name: "Fire", key: "Mouse1", x: 1325, y: 620, kind: "drag")]; controls.layout = l
    func press(_ k: String) -> Int { sent = []; controls.key(k, down: true); controls.key(k, down: false); wait(120); return sent.first?.y ?? -1 }
    check(press("WheelUp") == 195, "the gun key taps the small box"); _ = press("Q"); _ = press("Mouse1"); _ = press("Mouse1")
    check(press("WheelUp") == 105, "after a gloo wall it taps the big card, however many walls were placed"); check(press("WheelUp") == 195, "and the small box again after that")
    _ = press("Q"); _ = press("WheelDown"); check(press("WheelUp") == 195, "gloo wall, melee, gun: the small box")
    controls.layout.itemMark = .init(name: "item", x: 0, y: 0, width: 1, height: 1, match: 1, pattern: [1]); var shows = false; controls.sees = { _ in shows }
    func cards() -> Int { sent.filter { $0.down && $0.y == 105 }.count }
    _ = press("Q"); shows = true; sent = []; controls.key("WheelUp", down: true); controls.key("WheelUp", down: false); for _ in 0..<300 where cards() < 3 { wait(10) }; check(cards() == 3, "it taps again while the game still shows the wall"); shows = false; wait(300); check(cards() == 3, "and stops once the gun is back")
    _ = press("Q"); shows = true; wait(600); shows = false; check(press("WheelUp") == 195, "when the game gave the gun back by itself, wheel up does not reload")
    _ = press("Q"); shows = true; controls.key("WheelUp", down: true); controls.key("WheelUp", down: false); wait(60); sent = []; _ = press("Q"); wait(500); check(cards() == 0, "taking out another wall stops the tapping"); controls.sees = nil }
only(.init(name: "a", key: "F", x: 1000, y: 450)); controls.layout.aim.vertical = 0.5; controls.look(dx: 10, dy: 20); check(sent.last!.x == 1120 && sent.last!.y == 520, "up and down can have its own speed")
Emulator.real = (1920, 1080); controls.releaseAll(); controls.look(dx: 30, dy: 0); let far = sent.last!.x; Emulator.real = Emulator.screen
controls.releaseAll(); controls.look(dx: 30, dy: 0); check(far == sent.last!.x, "a game without a measured curve keeps its aim at every resolution")
do { var a = Layout.Aim(x: 0, y: 0, sensitivity: 0.5); func near(_ p: Double, _ q: Double) -> Bool { abs(p - q) < 1e-9 }
    check(near(a.speedX, 0.5) && near(a.speedY, 0.5), "X and Y start the same"); a.speedX = 0.6; check(near(a.speedX, 0.6) && near(a.speedY, 0.5), "changing X leaves Y alone")
    a.speedY = 0.8; check(near(a.speedX, 0.6) && near(a.speedY, 0.8), "changing Y leaves X alone"); a.sensitivity *= 1.1; check(near(a.speedX, 0.66) && near(a.speedY, 0.88), "faster changes both") }
var odd = layout; odd.buttons = [.init(name: "x", key: "Q", x: .infinity, y: 99999, x2: -5)]; odd.tidy(); check(odd.buttons[0].x < 1600 && odd.buttons[0].y == 899 && odd.buttons[0].x2 == 0 && odd.buttons.count == 3, "a broken keymap file is made safe, and old scripts are kept")
// Telling a match from a menu, on a made-up screen.
let size = 1920 * 1080 * 4, screen = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
func draw(_ m: Layout.Mark) { // the button as it looks at Android's resolution
    let r = Emulator.real
    for py in 0..<r.height { let y = (2 * py + 1) * 450 / r.height - m.y; guard (0..<m.height).contains(y) else { continue }
        for px in 0..<r.width { let x = (2 * px + 1) * 800 / r.width - m.x; guard (0..<m.width).contains(x) else { continue }
            for c in 0..<3 { screen[(py * r.width + px) * 4 + c] = UInt8(m.pattern[y * 24 / m.height * 24 + x * 24 / m.width]) } } }
}
let real = try! JSONDecoder().decode(Layout.self, from: Data(contentsOf: URL(filePath: "controls/freefire.json"))).playingMarks
func see(_ names: [String]) -> Bool { screen.update(repeating: 20, count: size); for n in names { draw(real.first { $0.name == n }!) }; return isPlaying(screen, real) }
for r in [(1600, 900), (1280, 720), (1920, 1080)] { Emulator.real = r
    check(see(["fire button", "settings gear", "quick chat"]), "gear, fire and chat buttons together mean playing")
    check(!see(["fire button", "settings gear"]), "a menu over the middle of the screen counts as a menu")
    check(!see(["fire button", "settings gear", "quick chat close"]), "so does the open chat panel")
}
Emulator.real = (1280, 720); check(Emulator.pixel(1599, 899) == (1279, 719) && Emulator.pixel(800, 450) == (640, 360), "touches land on the same spot at every resolution")
Emulator.real = Emulator.screen
// Even aiming. This is how Free Fire turns, as measured: a finger lands where the game first sees it, its first
// 15 pixels do nothing if it goes slowly, and then each pixel turns more the further the finger is from where it landed.
// The game here draws 30 pictures a second.
final class Game {
    var turned = 0.0, home = 0, at = 0, id = -1, awake = false
    let small = 900 / Double(Emulator.real.height) // it counts in real pixels
    func picture(_ fingers: [Finger]) {
        for f in fingers where !f.down && f.id == id { id = -1 }
        guard let f = fingers.last(where: { $0.down }) else { return }
        if f.id != id || fingers.contains(where: { !$0.down && $0.id == f.id }) { id = f.id; home = f.x; at = f.x; awake = false; return }
        func even(_ x: Int) -> Double { let d = Double(x - home); return d + d * abs(d) / 190 / small }
        if !awake { guard Double(abs(f.x - home)) > 15 * small else { at = f.x; return }; awake = true }
        turned += even(f.x) - even(at); at = f.x
    }
}
func play(_ dx: Double, _ frames: Int, fire: Bool = false) -> Double { // what the camera does
    let game = Game(); sent = []; var seen = 0; if fire { controls.key("Mouse1", down: true) }
    let start = Date(), end = Double(frames) / 60 + 0.4; var given = 0, pictures = 0
    while -start.timeIntervalSinceNow < end {
        let now = -start.timeIntervalSinceNow
        if given < frames, now * 60 >= Double(given) { given += 1; controls.look(dx: dx, dy: 0) }
        if now * 30 >= Double(pictures) { pictures += 1; game.picture(Array(sent[seen...])); seen = sent.count }
        RunLoop.main.run(until: Date().addingTimeInterval(0.001))
    }
    controls.releaseAll(); return game.turned
}
controls.releaseAll(); wait(60)
controls.layout = Layout(app: "", joystick: layout.joystick, aim: .init(x: 1205, y: 500, sensitivity: 1, curve: 95), buttons: [.init(name: "Fire", key: "Mouse1", x: 1325, y: 620, kind: "drag")], scripts: [], playingMarks: [])
for (dx, n) in [(1.0, 5), (2.0, 60), (20.0, 60), (-20.0, 60), (150.0, 10), (-150.0, 10)] {
    let t = play(dx, n), want = dx * Double(n)
    check(abs(t - want) < abs(want) * 0.04 + 5, "\(Int(dx)) a frame turns evenly: wanted \(Int(want)), got \(Int(t))")
}
for r in [(1280, 720), (1920, 1080)] { Emulator.real = r // the game turns by real pixels
    for (dx, n) in [(1.0, 5), (2.0, 60), (20.0, 60), (-20.0, 60)] { let t = play(dx, n) * Double(r.1) / 900, want = dx * Double(n)
        check(abs(t - want) < abs(want) * 0.04 + 5, "\(Int(dx)) a frame is as fast at \(r.1)p as at 900p: wanted \(Int(want)), got \(Int(t))") } }
Emulator.real = Emulator.screen
let firing = play(20, 30, fire: true); check(abs(firing - 600) < 24, "and while firing: wanted 600, got \(Int(firing))")
sent = []; for _ in 0..<12 { controls.look(dx: 50, dy: 0); wait(5) }; wait(300)
check(down() == 1 && abs(sent.last!.x - 1205) <= 24, "a resting finger goes back to its start"); controls.releaseAll(); wait(60)
sent = []; for _ in 0..<1500 { controls.look(dx: .random(in: -400...400), dy: .random(in: -200...200)); if Int.random(in: 0..<20) == 0 { wait(5) } }
check(sent.allSatisfy { $0.x >= 880 && $0.x <= 1580 }, "wild flicks stay in the right half"); controls.releaseAll(); check(down() == 0, "and every finger is lifted")
exit(failures == 0 ? 0 : 1)
