import SwiftUI
import UniformTypeIdentifiers

// The window next to the game while editing keys.
final class EditorPanel: NSPanel {
    private weak var overlay: KeysOverlay?
    init(editor: Editor, overlay: KeysOverlay, calibrate: @escaping () -> Void = {}, done: @escaping () -> Void) {
        self.overlay = overlay
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 640), styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        title = "Edit keys"
        becomesKeyOnlyIfNeeded = true; isFloatingPanel = true; hidesOnDeactivate = true; isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenAuxiliary]
        contentView = NSHostingView(rootView: EditorView(editor: editor, calibrate: calibrate, done: done))
        onClose = done
    }
    private var onClose: (() -> Void)?
    override func performClose(_ sender: Any?) { onClose?() }
    override func close() { orderOut(nil) }
    // A key pressed here is meant for the picked label, unless a text field has it.
    override func keyDown(with event: NSEvent) { overlay?.keyDown(with: event) }
    override func flagsChanged(with event: NSEvent) { overlay?.flagsChanged(with: event) }

    // The panel goes to the right edge of the screen, and the window gets smaller if they would overlap.
    // The left edge isn't used, because Stage Manager keeps it for itself.
    // A full-screen window can't be made smaller, so there the panel covers part of it. It can be dragged away.
    func place(nextTo window: NSWindow) {
        guard let space = window.screen?.visibleFrame else { return }
        let x = space.maxX - frame.width
        if !window.styleMask.contains(.fullScreen) && window.frame.maxX > x - 8 {
            var w = window.frame
            w.origin.x = min(w.minX, max(space.minX, x - 8 - w.width))
            if x - 8 - w.minX < 800 { w.origin.x = max(space.minX, x - 8 - 800) }
            let bar = w.height - window.contentLayoutRect.height, width = min(w.width, x - 8 - w.minX)
            let height = (width * window.contentLayoutRect.height / w.width).rounded()
            window.setFrame(NSRect(x: w.minX, y: w.maxY - height - bar, width: width, height: height + bar), display: true)
        }
        let height = min(max(window.frame.height, 720), space.height)
        setFrame(NSRect(x: x, y: max(min(window.frame.maxY, space.maxY) - height, space.minY), width: frame.width, height: height), display: true)
    }
}

struct EditorView: View {
    @ObservedObject var editor: Editor
    var calibrate: () -> Void = {}
    let done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    keymaps
                    Divider()
                    if editor.picked == nil { palette } else { picked }
                }.padding(14)
            }
            Divider()
            HStack {
                Button("Undo") { editor.undo() }.disabled(!editor.canUndo)
                Spacer()
                Text("Saved as you go").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: done).buttonStyle(.borderedProminent)
            }.padding(10)
        }.frame(minWidth: 280)
    }

    private var mine: Bool { editor.profile != Profiles.original }
    private var keymaps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Keymap for \(editor.gameName)").font(.headline)
            HStack {
                Picker("Keymap", selection: Binding(get: { editor.profile }, set: { editor.choose($0) })) { ForEach(editor.names, id: \.self) { Text($0) } }.labelsHidden()
                Menu {
                    Button("New Empty Keymap") { editor.newProfile() }
                    Button("Duplicate") { editor.copyProfile() }
                    Button("Rename…") { rename() }.disabled(!mine)
                    Button("Reset to Default") { editor.resetProfile() }.disabled(!mine)
                    Button("Move to Trash") { editor.deleteProfile() }.disabled(!mine)
                    Divider()
                    Button("Import…") { let p = NSOpenPanel(); p.allowedContentTypes = [.json]; if p.runModal() == .OK, let u = p.url { editor.importProfile(u) } }
                    Button("Export…") { let p = NSSavePanel(); p.allowedContentTypes = [.json]; p.nameFieldStringValue = editor.profile; if p.runModal() == .OK, let u = p.url { editor.exportProfile(u) } }
                } label: { Image(systemName: "ellipsis.circle") }.menuIndicator(.hidden).fixedSize()
            }
            if !mine { Text(editor.isFreeFire ? "Default never changes. Your first edit makes your own copy." : "This game has no keys yet. Add one below, and Octothumb remembers them for this game.").font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func rename() {
        let alert = NSAlert(), field = NSTextField(string: editor.profile); field.frame = NSRect(x: 0, y: 0, width: 220, height: 24)
        alert.messageText = "Rename keymap"; alert.accessoryView = field; alert.addButton(withTitle: "Rename"); alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { editor.renameProfile(field.stringValue) }
    }

    private var palette: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add").font(.headline)
            Text("Pick one, then click the game where it should go.").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(Preset.all) { p in
                    Button { editor.placing = editor.placing == p ? nil : p } label: {
                        VStack(spacing: 5) { Image(systemName: p.symbol).font(.title3); Text(p.name).font(.caption) }.frame(maxWidth: .infinity, minHeight: 50)
                    }.buttonStyle(.bordered).tint(editor.placing == p ? .orange : nil).help(p.help)
                }
            }
            if let p = editor.placing { Text(p.help).font(.caption).foregroundStyle(.orange) }
            Toggle("Joystick (W A S D)", isOn: Binding(get: { editor.hasStick }, set: { on in editor.edit { $0.noStick = on ? nil : true } })).font(.callout)
            if editor.hasStick { Text("Drag W to move it onto the game's joystick.").font(.caption).foregroundStyle(.secondary) }
            Divider().padding(.vertical, 4)
            Text("Mouse").font(.headline)
            aimSpeed
            Divider().padding(.vertical, 4)
            slider("Key labels while playing", value: Binding(get: { editor.opacity * 100 }, set: { editor.opacity = $0 / 100 }), 10...100, "%.0f%%")
            Text("Show or hide them with ⌘K.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func slider(_ title: String, value: Binding<Double>, _ range: ClosedRange<Double>, _ format: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(title); Spacer(); Text(String(format: format, value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary) }.font(.callout)
            Slider(value: value, in: range)
        }
    }
    private func speed(_ title: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Stepper(value: value, in: 0.05...50, step: 0.02) { HStack { Text(title); Spacer(); Text(String(format: "%.2f", value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary) } }.font(.callout)
            Slider(value: value, in: 0.05...max(2, value.wrappedValue))
        }
    }
    private func spot(_ title: String, _ value: Binding<Double>) -> some View {
        Stepper(value: value, step: 2) { Text("\(title) \(Int(value.wrappedValue))").monospacedDigit().font(.callout) }
    }
    private func field(_ group: String, _ path: WritableKeyPath<Layout, Double>) -> Binding<Double> {
        Binding(get: { editor.layout[keyPath: path] }, set: { v in editor.edit(group) { $0[keyPath: path] = v } })
    }
    private func part<T>(_ group: String, _ get: @escaping (Layout.Button) -> T, _ empty: T, _ set: @escaping (inout Layout.Button, T) -> Void) -> Binding<T> {
        Binding(get: { editor.button.map(get) ?? empty }, set: { v in editor.editButton(group) { set(&$0, v) } })
    }

    private var aimSpeed: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: calibrate) { Label("Set up mouse…", systemImage: "scope").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
            Text("Finds the right aim speed for your mouse and hand. Be in Training first.").font(.caption).foregroundStyle(.secondary)
            speed("X sensitivity (left and right)", field("speedX", \.aim.speedX))
            speed("Y sensitivity (up and down)", field("speedY", \.aim.speedY))
            Text("Both together: ⌘= faster, ⌘− slower.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var picked: some View {
        let i = editor.picked ?? 0
        HStack {
            Text(i < Editor.aim ? "Joystick" : editor.name(i)).font(.headline); Spacer()
            Button { editor.dropUnfinished(); editor.picked = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).help("Back to adding keys")
        }
        HStack {
            Text(i < Editor.aim ? "\(editor.name(i)) key" : i == Editor.aim ? "Locks the mouse" : "Key").font(.callout); Spacer()
            let waiting = editor.listening || editor.key(i) == Editor.unset
            Button(waiting ? "Press a key…" : shown(editor.key(i))) { editor.note = nil; editor.listening.toggle() }.buttonStyle(.bordered).tint(waiting ? .orange : nil)
            Menu { ForEach(["Mouse1", "Mouse2", "Mouse3", "Mouse4", "Mouse5", "WheelUp", "WheelDown", "Delete"], id: \.self) { k in Button(shown(k)) { editor.rebind(k) } } }
                label: { Image(systemName: "computermouse") }.fixedSize().help("Use a mouse button instead")
        }
        Text("Click the key, then press the new one.").font(.caption).foregroundStyle(.secondary)
        if let note = editor.note { Text(note).font(.caption).foregroundStyle(.orange) }
        if i < Editor.aim {
            slider("How far W, A, S and D slide", value: field("radius", \.joystick.radius), 40...250, "%.0f")
            slider("How far up sprint slides", value: field("sprint", \.joystick.sprintRadius), 60...500, "%.0f")
            Text("Sprint has to reach the running icon.").font(.caption).foregroundStyle(.secondary)
            spot("Left to right", field("jx", \.joystick.x)); spot("Top to bottom", field("jy", \.joystick.y))
        } else if i == Editor.aim {
            aimSpeed
            spot("Left to right", field("ax", \.aim.x)); spot("Top to bottom", field("ay", \.aim.y))
            Text("Aiming always starts in the right half. That's what keeps the joystick from getting stuck.").font(.caption).foregroundStyle(.secondary)
        } else if let b = editor.button { details(b) }
    }

    @ViewBuilder private func details(_ b: Layout.Button) -> some View {
        TextField("Name", text: part("name", { $0.name }, "", { $0.name = String($1.prefix(40)) })).textFieldStyle(.roundedBorder)
        Picker("What it does", selection: part("", { $0.type }, .tap, { b, kind in
            b.type = kind
            if kind == .swipe && b.x2 == nil { b.x2 = b.x; b.y2 = max(b.y - 200, 0) }
            if kind == .script && b.run == nil { b.run = ["tap \(editor.percent(b.x, 1600)) \(editor.percent(b.y, 900))"] }
        })) {
            ForEach(Layout.Kind.allCases, id: \.self) { k in Text(Preset.all.first { $0.kind == k }!.name).tag(k) }
        }
        Text(Preset.all.first { $0.kind == b.type && $0.frees == (b.frees == true && b.type == .tap) }?.help ?? Preset.all.first { $0.kind == b.type }!.help).font(.caption).foregroundStyle(.secondary)
        switch b.type {
        case .repeat: slider("Time between taps", value: part("ms", { $0.ms ?? 100 }, 100, { $0.ms = $1 }), 60...1000, "%.0f ms")
        case .swipe, .zoomIn, .zoomOut: slider("How long it takes", value: part("ms", { $0.ms ?? 200 }, 200, { $0.ms = $1 }), 50...1500, "%.0f ms")
        case .script: script(b)
        default: EmptyView()
        }
        if editor.isFreeFire, b.type == .tap || b.type == .drag {
            Toggle("Puts an item in the hand (gloo wall, grenade)", isOn: part("", { $0.hand == "item" }, false, { $0.hand = $1 ? "item" : nil })).font(.callout)
        }
        if editor.isFreeFire, b.type == .tap && b.hand != "item" {
            Toggle("After an item, tap the big weapon card instead", isOn: part("", { $0.x2 != nil }, false, { $0.x2 = $1 ? 1345 : nil; $0.y2 = $1 ? 105 : nil; $0.hand = $1 ? "weapon" : nil })).font(.callout)
        }
        Toggle("Opens a menu (frees the mouse)", isOn: part("", { $0.frees == true }, false, { $0.frees = $1 ? true : nil })).font(.callout)
        if b.type != .script { spot("Left to right", part("x", { $0.x }, 0, { $0.x = $1 })); spot("Top to bottom", part("y", { $0.y }, 0, { $0.y = $1 })) }
        HStack { Button("Duplicate") { editor.duplicate() }; Spacer(); Button("Remove", role: .destructive) { editor.remove() } }
    }

    @ViewBuilder private func script(_ b: Layout.Button) -> some View {
        TextEditor(text: part("script", { ($0.run ?? []).joined(separator: "\n") }, "", { $0.run = $1.components(separatedBy: "\n") }))
            .font(.system(.callout, design: .monospaced)).autocorrectionDisabled().frame(height: 150).border(.separator)
        if let problem = ScriptRun.problem(b.run ?? []) { Text(problem).font(.caption).foregroundStyle(.orange) }
        Button("Add a tap by clicking the game") { editor.addingSpot = true }
        Text("tap x y [ms] · wait ms · swipe x y x y [ms]\nloop n … loopEnd · touchDown n x y\ntouchMove n x y · touchUp n\nPositions are percentages of the screen.").font(.caption).foregroundStyle(.secondary)
    }
}
