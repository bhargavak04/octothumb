// Checks the key editor with pretend clicks and key presses.  Run: scripts/test.sh
import AppKit
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { failures += 1 } }
let layoutNow = try! JSONDecoder().decode(Layout.self, from: Data(contentsOf: URL(filePath: "controls/freefire.json")))
let folder = FileManager.default.temporaryDirectory.appending(path: "octothumb-\(UUID())")
try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
try! FileManager.default.copyItem(at: URL(filePath: "controls/freefire.json"), to: folder.appending(path: "freefire.json"))
let original = try! Data(contentsOf: folder.appending(path: "freefire.json"))
let settings = UserDefaults(suiteName: "octothumb-test")!; settings.removePersistentDomain(forName: "octothumb-test")
func make() -> Editor { Editor(profiles: try! Profiles(file: folder.appending(path: "freefire.json")), settings: settings) }
let editor = make(), view = KeysOverlay(editor: editor)
view.frame = NSRect(x: 0, y: 0, width: 1200, height: 675)
let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
window.contentView = view
var saved: Layout?, saves = 0
editor.onChange = { saved = $0; saves += 1 }; editor.start(true)
check(editor.profile == "Default" && ScriptRun.problem(["tap 1 2", "", "jump"]) != nil && ScriptRun.problem(["tap 1 2 30", "wait 5", "loop 2", "loopEnd"]) == nil, "starts with Default, and script mistakes are found")
func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double, _ clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: NSPoint(x: x * 0.75, y: 675 - y * 0.75), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
}
func click(_ x: Double, _ y: Double, _ clicks: Int = 1) { for n in 1...clicks { view.mouseDown(with: mouse(.leftMouseDown, x, y, n)); view.mouseUp(with: mouse(.leftMouseUp, x, y, n)) } }
func press(_ code: UInt16) { view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) }
func button(_ key: String) -> Layout.Button? { editor.layout.buttons.first { $0.key == key } }
let count = layoutNow.buttons.count, free: UInt16 = 40 // K
func picture(_ name: String) {
    guard CommandLine.arguments.count > 1 else { return }
    let r = view.bitmapImageRepForCachingDisplay(in: view.bounds)!; view.cacheDisplay(in: view.bounds, to: r)
    try! r.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1] + "/\(name).png"))
}
func panelPicture(_ name: String) {
    guard CommandLine.arguments.count > 1 else { return }
    let panel = EditorPanel(editor: editor, overlay: view) {}; panel.setContentSize(NSSize(width: 300, height: 760)); panel.appearance = NSAppearance(named: .darkAqua)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3)); let c = panel.contentView!; c.layoutSubtreeIfNeeded()
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(c.bounds.width) * 2, pixelsHigh: Int(c.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: r)!.cgContext; g.setFillColor(gray: 0.15, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: r.pixelsWide, height: r.pixelsHigh))
    g.translateBy(x: 0, y: CGFloat(r.pixelsHigh)); g.scaleBy(x: 2, y: -2); c.layer?.render(in: g)
    try! r.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1] + "/\(name).png"))
}
panelPicture("panel-add")

click(700, 400, 2); check(editor.layout.buttons.count == count + 1, "double-clicking the game adds a button")
let before = saves; click(700, 400); _ = before
click(720, 300, 2); press(13); check(button("?") != nil, "a new button refuses a key that is taken (W)")
press(free); check(button("K").map { $0.x == 720 && $0.y == 300 } == true && saved?.buttons.contains { $0.key == "K" } == true, "then takes a free one, in the right place, and saves")
check(button("?") == nil && editor.layout.buttons.count == count + 1, "a button left without a key is dropped")
click(720, 300); picture("editor"); panelPicture("panel-button")
click(720, 300); press(51); check(button("K") == nil && editor.layout.buttons.count == count, "Delete removes it")
let j = layoutNow.joystick
click(j.x, j.y - j.radius * 1.6); press(free); check(saved?.joystick.sprint == "K", "sprint can be changed")
let jump = layoutNow.buttons.first { $0.name == "Jump" }!, crouch = layoutNow.buttons.first { $0.name == "Crouch" }!
click(jump.x, jump.y); view.rightMouseDown(with: mouse(.rightMouseDown, 5, 5)); check(editor.layout.buttons.first { $0.name == "Jump" }!.key == "Mouse2" && editor.layout.buttons.first { $0.name == "Scope" }!.key == jump.key, "two existing keys swap")
view.mouseDown(with: mouse(.leftMouseDown, crouch.x, crouch.y)); view.mouseDragged(with: mouse(.leftMouseDragged, crouch.x - 40, crouch.y - 20)); view.mouseUp(with: mouse(.leftMouseUp, 0, 0))
check(saved!.buttons.first { $0.name == "Crouch" }!.x == crouch.x - 40, "dragging moves a button")
view.mouseDown(with: mouse(.leftMouseDown, j.x, j.y - j.radius * 0.7)); view.mouseDragged(with: mouse(.leftMouseDragged, j.x + 30, j.y - j.radius * 0.7)); view.mouseUp(with: mouse(.leftMouseUp, 0, 0))
check(abs(saved!.joystick.x - j.x - 30) < 1.5, "dragging W moves the whole joystick")
click(600, 250, 2); editor.start(false); check(button("?") == nil, "closing the editor drops an unfinished button")
check(saved!.buttons.first { $0.name == "Fire" }!.type == .drag, "fire still aims after editing")

// Keymaps
check(editor.profile == "My keys" && editor.names == ["Default", "My keys"], "the first change makes a keymap of your own")
check(try! Data(contentsOf: folder.appending(path: "freefire.json")) == original, "Default is never written to")
let again = make(); check(again.profile == "My keys" && again.layout.buttons.count == editor.layout.buttons.count && again.layout.joystick.sprint == "K", "it is still there after a restart")
editor.copyProfile(); editor.renameProfile("Sniper: 1/2"); check(editor.profile == "Sniper- 1-2" && editor.names.count == 3, "copy and rename")
editor.choose("Default"); check(saved!.joystick.sprint == layoutNow.joystick.sprint, "switching changes the keys at once")
editor.choose("Sniper- 1-2"); editor.resetProfile(); check(saved!.joystick.sprint == layoutNow.joystick.sprint, "reset goes back to the default keys")
editor.undo(); check(saved!.joystick.sprint == "K", "and can be undone")
let file = folder.appending(path: "Shared.json"); editor.exportProfile(file); editor.choose("Default"); editor.importProfile(file)
check(editor.profile == "Shared" && editor.layout.joystick.sprint == "K", "export and import")
try! Data("{}".utf8).write(to: file); editor.importProfile(file); check(editor.note != nil && editor.profile == "Shared", "a file that isn't a keymap is refused")
// Every kind of key
editor.start(true); editor.choose("Default"); let keys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103] // F1 is refused
for (i, p) in Preset.all.enumerated() {
    editor.placing = p; click(600 + Double(i) * 60, 260); press(keys[0]); press(keys[i + 1])
    let b = editor.layout.buttons.last!; check(b.type == p.kind && b.key == keyName(keys[i + 1]) && (b.frees == true) == p.frees, "add: \(p.name)")
}
picture("kinds"); panelPicture("panel-script")
editor.addingSpot = true; click(800, 450); check(editor.button?.run?.suffix(2) == ["tap 50 50", "wait 100"], "clicking the game adds a step to a script")
let swipe = editor.layout.buttons.first { $0.type == .swipe }!
view.mouseDown(with: mouse(.leftMouseDown, swipe.x2!, swipe.y2!)); view.mouseDragged(with: mouse(.leftMouseDragged, 300, 500)); check(saved!.buttons.first { $0.type == .swipe }!.x2 == 300, "the end of a swipe can be dragged")
click(layoutNow.aim.x, layoutNow.aim.y); panelPicture("panel-aim"); press(99); check(editor.lockKey == "`" && editor.note != nil, "the lock key can't take a used key")
press(97); _ = editor.lockKey; press(50); check(editor.lockKey == "`", "the lock key can be set")
click(700, 120, 2); click(20, 20); let total = editor.layout.buttons.count; click(jump.x, jump.y); editor.remove(); editor.undo(); check(editor.layout.buttons.count == total, "undo brings back a removed key")
// Real key events while the panel has the keyboard
NSApplication.shared.setActivationPolicy(.accessory)
let panel = EditorPanel(editor: editor, overlay: view) {}
panel.setFrame(NSRect(x: -4000, y: 0, width: 300, height: 760), display: true); panel.orderFront(nil); panel.makeKey()
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func send(_ code: UInt16, _ text: String) { NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!); spin(0.1) }
func field(_ v: NSView) -> NSTextField? { (v as? NSTextField).flatMap { $0.isEditable ? $0 : nil } ?? v.subviews.lazy.compactMap(field).first }
func named(_ n: String) -> String { editor.layout.buttons.first { $0.name.hasPrefix(n) }?.key ?? "-" }
view.catchKeys(true); editor.choose("Default"); let wall = layoutNow.buttons.first { $0.name == "Gloo wall" }!
click(wall.x, wall.y); spin(0.3); send(12, "q"); check(named("Gloo wall") == "Q" && named("Skill") == "E", "gloo wall on Q, and the skill takes E")
view.mouseDown(with: mouse(.leftMouseDown, wall.x, wall.y)); view.mouseDragged(with: mouse(.leftMouseDragged, wall.x + 4, wall.y)); check(editor.button!.x == wall.x, "a shaky click doesn't move a label")
spin(0.2); panel.makeFirstResponder(field(panel.contentView!)); spin(0.1); send(7, "x")
check(editor.button!.key == "Q" && editor.button!.name.contains("x"), "typing a name doesn't change the key")
editor.listening = true; spin(0.1); send(7, "x"); check(editor.button!.key == "X" && !editor.listening, "after clicking the key box, the key counts even then")
editor.listening = true; send(53, ""); check(editor.button!.key == "X" && !editor.listening, "Esc cancels")
func flag(_ code: UInt16, _ on: Bool) { NSApp.sendEvent(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: on ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!); spin(0.05) }
editor.choose("Default"); panel.makeFirstResponder(nil); click(crouch.x, crouch.y); spin(0.1)
flag(55, true); check(named("Crouch") == "C", "Command waits until it is let go"); flag(55, false); check(named("Crouch") == "Command", "then it can be crouch")
click(jump.x, jump.y); spin(0.1); flag(55, true)
NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
flag(55, false); check(named("Jump") == "Space" && named("Lie") == "Z", "a shortcut such as undo changes no key")
func wheel(_ delta: Int32, natural: Bool) -> NSEvent {
    let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0)!
    e.setIntegerValueField(CGEventField(rawValue: 137)!, value: natural ? 1 : 0); return NSEvent(cgEvent: e)!
}
check(wheel(1, natural: true).isDirectionInvertedFromDevice && !wheel(1, natural: false).isDirectionInvertedFromDevice, "(test wheel events are marked as natural or not)")
check(wheelTurn(wheel(-1, natural: true)) >= 1 && wheelTurn(wheel(1, natural: true)) <= -1, "rolling up is wheel up with natural scrolling")
check(wheelTurn(wheel(1, natural: false)) >= 1 && wheelTurn(wheel(-1, natural: false)) <= -1, "and without it")
var seed: UInt64 = 7
let shade = (0..<1100).map { _ in seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double((seed >> 33) % 200) + 20 }
// The calibrator: a made-up room with a look-alike wall, turning round and round.
func room(_ angle: Double) -> UnsafeMutableRawPointer {
    let w = 1600, p = UnsafeMutableRawPointer.allocate(byteCount: w * 900 * 4, alignment: 4), b = p.assumingMemoryBound(to: UInt8.self)
    for y in 100..<420 { for x in 380..<1160 {
        var a = (angle + Double(x - 800) * 0.07 + 720).truncatingRemainder(dividingBy: 360); if a > 180 && a < 240 { a -= 180 } // two walls are the same
        let spot = a / 3, k = Int(spot), row = (y - 80) / 40, part = spot - Double(k)
        let c = UInt8(shade[(k % 120) * 9 + row] * (1 - part) + shade[((k + 1) % 120) * 9 + row] * part)
        for i in 0..<3 { b[(y * w + x) * 4 + i] = c } } }
    return p
}
func lap(_ step: Double, _ n: Int) -> Double? { Calibrator.lap((0..<n).map { let p = room(Double($0) * step); defer { p.deallocate() }; return Calibrator.view(p) }) }
if let g = lap(1.09, 460) { check(abs(g - 360 / 1.09) < 2, "the calibrator finds one full turn (\(g), really \(360 / 1.09))") } else { check(false, "the calibrator finds one full turn (it found none)") }
check(lap(0, 460) == nil && lap(0.1, 460) == nil, "and says so when the camera didn't go round")
check(Calibrator.speed(fullTurn: 4000, swipes: [900, 1000, 3000]) == 2, "the middle swipe sets the speed")

// A keymap for each game
editor.choose("Default"); editor.copyProfile(); let fireName = editor.profile, fireButtons = editor.layout.buttons.count
editor.show(app: "com.example.racing"); check(editor.profile == "Default" && editor.isEmpty && saved!.playingMarks.isEmpty && editor.names == ["Default"] && editor.gameName == "Racing", "another game starts with an empty keymap of its own")
check(!editor.uses("W") && !editor.uses("Shift"), "and W A S D are free there")
editor.start(true); click(400, 300, 2); press(13); check(saved!.buttons.count == 1 && saved!.buttons[0].key == "W" && editor.profile == "My keys", "its first key makes a keymap for that game")
editor.edit { $0.noStick = nil }; check(editor.key(0) == "W", "a joystick can be added"); editor.edit { $0.noStick = true }
editor.start(false); editor.show(app: "com.dts.freefiremax"); check(editor.profile == fireName && editor.layout.buttons.count == fireButtons && !editor.layout.playingMarks.isEmpty, "going back to Free Fire brings its keymap back")
editor.show(app: "com.example.racing"); check(editor.profile == "My keys" && editor.layout.buttons.count == 1 && !editor.names.contains(fireName), "and each game remembers its own")
check(make().profile == fireName, "also after a restart")
editor.show(app: "../../evil"); check(editor.app == "com.example.racing", "an odd app name can't reach other folders")
editor.show(app: "com.dts.freefiremax"); editor.newProfile(); check(editor.layout.buttons.isEmpty && !editor.hasStick && !editor.layout.playingMarks.isEmpty && editor.names.contains("New keymap"), "a new empty keymap for Free Fire still knows when a match is on")

view.catchKeys(false)
try! FileManager.default.removeItem(at: folder); settings.removePersistentDomain(forName: "octothumb-test")
exit(failures == 0 ? 0 : 1)
