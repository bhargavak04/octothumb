import AppKit
import Combine

// Draws the key labels over the game, and lets you move and change them while editing.
final class KeysOverlay: NSView {
    let editor: Editor
    private var watch: AnyCancellable?
    private var monitor: Any?, pressedAt = CGPoint.zero, moving = false
    private var grab = CGPoint.zero, grabbed = false, grabbedEnd = false

    init(editor: Editor) {
        self.editor = editor
        super.init(frame: .zero)
        watch = editor.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.needsDisplay = true } }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { editor.editing }
    override func hitTest(_ point: NSPoint) -> NSView? { editor.editing ? super.hitTest(point) : nil } // clicks go to the game

    // While editing, keys go to the picked label wherever the last click was, in the game or in the panel.
    // Only a text field that is being typed in keeps them.
    func catchKeys(_ on: Bool) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = !on ? nil : NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self.editor.picked != nil || self.editor.placing != nil,
                  let window = NSApp.keyWindow, window === self.window || window is EditorPanel else { return event }
            if event.type == .keyDown && event.modifierFlags.contains(.command) { self.commandAlone = false; return event } // a shortcut, such as undo
            if window.firstResponder is NSTextView && !self.editor.listening { return event }
            event.type == .keyDown ? self.keyDown(with: event) : self.flagsChanged(with: event)
            return nil
        }
    }

    private var scale: CGFloat { bounds.width / CGFloat(Emulator.screen.width) }

    // Every label, in the editor's order: the joystick, the aim point, then the buttons.
    private var labels: [(text: String, at: CGPoint)] {
        let l = editor.layout, j = l.joystick, r = j.radius * 0.7
        let around = [(0, -r), (-r, 0), (0, r), (r, 0), (0, -j.radius * 1.6)]
        return zip(Editor.moves, around).map { (j[keyPath: $0.key], CGPoint(x: j.x + $1.0, y: j.y + $1.1)) }
            + [("Aim", CGPoint(x: l.aim.x, y: l.aim.y))] + l.buttons.map { (shown($0.key), CGPoint(x: $0.x, y: $0.y)) }
    }

    private func shows(_ i: Int) -> Bool { i >= Editor.aim || editor.hasStick }

    private var help: String {
        if let p = editor.placing { return "Click the game where \(p.name) should go. Esc to cancel" }
        if editor.addingSpot { return "Click the spot this script should tap. Esc to cancel" }
        if let note = editor.note { return note }
        guard let i = editor.picked else { return "Click a label to change it. Double-click the game to add a key" }
        if editor.key(i) == Editor.unset { return "Now press the key you want for \(editor.name(i))" }
        if i == Editor.aim { return "Aim: drag to move. Press a key to change the one that locks the mouse (\(shown(editor.lockKey)))" }
        return "\(editor.name(i)): press a key to change it, or drag to move"
    }

    override func draw(_ dirtyRect: NSRect) {
        let editing = editor.editing, all = labels, l = editor.layout
        if editing { NSColor.black.withAlphaComponent(0.35).setFill(); bounds.fill() }
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale, y: p.y * scale) }
        if editing {
            NSColor.white.withAlphaComponent(0.5).setStroke()
            if editor.hasStick {
                let c = point(CGPoint(x: l.joystick.x, y: l.joystick.y)), r = l.joystick.radius * scale
                let ring = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)); ring.lineWidth = 1.5; ring.stroke()
            }
            for b in l.buttons where b.type == .swipe {
                let from = point(CGPoint(x: b.x, y: b.y)), to = point(CGPoint(x: b.x2 ?? b.x, y: b.y2 ?? b.y))
                let line = NSBezierPath(); line.move(to: from); line.line(to: to); line.lineWidth = 3; NSColor.systemOrange.setStroke(); line.stroke()
                NSColor.systemOrange.setFill(); NSBezierPath(ovalIn: NSRect(x: to.x - 8, y: to.y - 8, width: 16, height: 16)).fill()
            }
        }
        for (i, label) in all.enumerated() where shows(i) {
            let alpha = editing ? 1 : editor.opacity
            let text = NSAttributedString(string: label.text, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: NSColor.white.withAlphaComponent(min(alpha + 0.3, 1))])
            let size = text.size(), c = point(label.at)
            let box = NSRect(x: c.x - max(size.width + 12, 24) / 2, y: c.y - 12, width: max(size.width + 12, 24), height: 24)
            (i == editor.picked ? NSColor.systemOrange : NSColor.black.withAlphaComponent(editing ? 0.8 : alpha)).setFill()
            NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12).fill()
            text.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2))
        }
        guard editing else { return }
        let text = NSAttributedString(string: help, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.white])
        let at = CGPoint(x: (bounds.width - text.size().width) / 2, y: bounds.height - 40)
        NSColor.black.withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: NSRect(x: at.x - 14, y: at.y - 6, width: text.size().width + 28, height: text.size().height + 12), xRadius: 10, yRadius: 10).fill()
        text.draw(at: at)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let x = Double((p.x / scale).rounded()), y = Double((p.y / scale).rounded())
        grabbed = false; grabbedEnd = false; pressedAt = p; moving = false
        if let preset = editor.placing { editor.add(preset, x: x, y: y); return }
        if editor.addingSpot { editor.addSpot(x: x, y: y); return }
        editor.dropUnfinished()
        editor.note = nil
        func far(_ a: CGPoint) -> CGFloat { hypot(a.x * scale - p.x, a.y * scale - p.y) }
        for (i, b) in editor.layout.buttons.enumerated() where b.type == .swipe && far(CGPoint(x: b.x2 ?? b.x, y: b.y2 ?? b.y)) < 14 {
            editor.picked = Editor.first + i; grabbedEnd = true; grab = .zero; return
        }
        let all = labels
        if let near = all.indices.filter(shows).min(by: { far(all[$0].at) < far(all[$1].at) }), far(all[near].at) < 20 {
            editor.picked = near; grabbed = true
            grab = CGPoint(x: all[near].at.x - p.x / scale, y: all[near].at.y - p.y / scale)
        } else if event.clickCount == 2 { editor.add(Preset.all[0], x: x, y: y) } else { editor.picked = nil }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let i = editor.picked, grabbed || grabbedEnd else { return }
        let p = convert(event.locationInWindow, from: nil), was = labels[i].at
        if !moving && hypot(p.x - pressedAt.x, p.y - pressedAt.y) < 5 { return } // a shaky click isn't a drag
        moving = true
        let x = Double((p.x / scale + grab.x).rounded()), y = Double((p.y / scale + grab.y).rounded())
        editor.edit("drag\(i)") { l in
            if grabbedEnd { l.buttons[i - Editor.first].x2 = x; l.buttons[i - Editor.first].y2 = y }
            else if i < Editor.aim { l.joystick.x += x - Double(was.x); l.joystick.y += y - Double(was.y) }
            else if i == Editor.aim { l.aim.x = x; l.aim.y = y }
            else { l.buttons[i - Editor.first].x = x; l.buttons[i - Editor.first].y = y }
        }
    }
    override func rightMouseDown(with event: NSEvent) { editor.rebind("Mouse2") }
    override func otherMouseDown(with event: NSEvent) { editor.rebind("Mouse\(event.buttonNumber + 1)") }
    override func keyDown(with event: NSEvent) {
        guard !event.isARepeat, !event.modifierFlags.contains(.command), let name = keyName(event.keyCode) else { return }
        if name == "Escape", editor.listening { editor.listening = false; return }
        if name == "Escape", editor.placing != nil || editor.addingSpot { editor.placing = nil; editor.addingSpot = false; return }
        name == "Delete" ? editor.remove() : editor.rebind(name)
    }
    // Command counts when it is let go without another key, so that shortcuts such as undo still work.
    private var commandAlone = false
    override func flagsChanged(with event: NSEvent) {
        let name = modifierDown(event)
        if keyName(event.keyCode) == "Command" {
            if name == nil && commandAlone { editor.rebind("Command") }
            commandAlone = name != nil
        } else if let name { commandAlone = false; editor.rebind(name) }
    }
}

// Names by position on the keyboard, so they work in every language layout.
private let names: [UInt16: String] = [
    0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
    18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I",
    35: "P", 36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space",
    50: "`", 10: "`", 51: "Delete", 53: "Escape", 56: "Shift", 60: "Shift", 58: "Option", 61: "Option", 59: "Control", 62: "Control", 55: "Command", 54: "Command",
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    82: "Num0", 83: "Num1", 84: "Num2", 85: "Num3", 86: "Num4", 87: "Num5", 88: "Num6", 89: "Num7", 91: "Num8", 92: "Num9", 123: "Left", 124: "Right", 125: "Down", 126: "Up"]
func keyName(_ code: UInt16) -> String? { names[code] }

// How far the wheel really turned, in notches; up is positive. Natural scrolling, which is
// on by default on a Mac, reports the opposite direction, so that is undone here.
func wheelTurn(_ event: NSEvent) -> Double {
    let turn = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 30 : event.scrollingDeltaY * 10
    return event.isDirectionInvertedFromDevice ? -turn : turn
}

// For Shift, Control, Option and Command: the name if the key went down, nil if it went up.
func modifierDown(_ event: NSEvent) -> String? {
    guard let name = keyName(event.keyCode) else { return nil }
    let flag: NSEvent.ModifierFlags = name == "Shift" ? .shift : name == "Control" ? .control : name == "Option" ? .option : name == "Command" ? .command : []
    return !flag.isEmpty && event.modifierFlags.contains(flag) ? name : nil
}
