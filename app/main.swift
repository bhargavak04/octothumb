import AppKit
import AVFoundation
import SwiftUI

// Text over the game that lets clicks through to it.
final class Caption: NSTextField { override func hitTest(_ point: NSPoint) -> NSView? { nil } }

// Keeps the picture 16:9 and centred, with black around it in full screen.
final class Stage: NSView {
    let screen = ScreenView(frame: .zero), keys: KeysOverlay
    let status = NSTextField(labelWithString: "Starting Android…"), spinner = NSProgressIndicator()
    let hint = Caption(labelWithString: "")
    let speed = Caption(labelWithString: ""), update = NSButton(title: "", target: nil, action: nil)
    let mascot = NSImageView(image: Bundle.main.image(forResource: "octothumb") ?? NSImage())

    init(editor: Editor) {
        keys = KeysOverlay(editor: editor)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        status.textColor = .white; status.font = .systemFont(ofSize: 17, weight: .medium)
        status.alignment = .center; status.maximumNumberOfLines = 3
        spinner.style = .spinning; spinner.appearance = NSAppearance(named: .darkAqua); spinner.startAnimation(nil)
        keys.isHidden = true; screen.isHidden = true
        hint.textColor = .white; hint.font = .systemFont(ofSize: 15, weight: .semibold); hint.alignment = .center; hint.isHidden = true
        hint.wantsLayer = true; hint.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor; hint.layer?.cornerRadius = 8
        speed.textColor = .white; speed.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium); speed.alignment = .center; speed.isHidden = true
        speed.wantsLayer = true; speed.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor; speed.layer?.cornerRadius = 4
        update.bezelStyle = .rounded; update.appearance = NSAppearance(named: .darkAqua); update.isHidden = true
        for view in [screen, keys, mascot, status, spinner, hint, speed, update] { addSubview(view) }
        mascot.wantsLayer = true
        let float = CABasicAnimation(keyPath: "transform.translation.y")
        float.fromValue = -6; float.toValue = 6; float.duration = 1.4; float.autoreverses = true; float.repeatCount = .infinity
        float.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        mascot.layer?.add(float, forKey: "float")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let ratio = CGFloat(Emulator.screen.width) / CGFloat(Emulator.screen.height)
        let width = min(bounds.width, bounds.height * ratio), height = width / ratio
        let box = NSRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2, width: width, height: height)
        screen.frame = box; keys.frame = box
        mascot.frame = NSRect(x: bounds.midX - 120, y: bounds.midY - 40, width: 240, height: 240)
        status.frame = NSRect(x: 40, y: bounds.midY - 120, width: bounds.width - 80, height: 60)
        hint.frame = NSRect(x: bounds.midX - 250, y: box.minY + box.height * 0.72, width: 500, height: 24)
        speed.frame = NSRect(x: box.maxX - 272, y: box.minY + 4, width: 268, height: 16)
        update.sizeToFit(); update.setFrameOrigin(NSPoint(x: bounds.midX - update.frame.width / 2, y: bounds.midY - 175))
        spinner.frame = NSRect(x: bounds.midX - 12, y: bounds.midY - 125, width: 24, height: 24)
    }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let place: Home
    private let emulator: Emulator
    private let controls: Controls
    private let editor: Editor
    private let stage: Stage
    private lazy var panel = EditorPanel(editor: editor, overlay: stage.keys, calibrate: { [weak self] in self?.calibrate() }) { [weak self] in if self?.editor.editing == true { self?.toggleEdit() } }
    private var window: NSWindow!
    private lazy var calibrator = Calibrator(controls: controls, pixels: { [weak self] in self?.emulator.pixels.map { UnsafeRawPointer($0) } }, canTurn: { [weak self] in self?.playing == true }) { [weak self] speed in
        guard let self else { return }
        if let speed { self.editor.edit { $0.aim.sensitivity = speed; $0.aim.raw = true; $0.aim.curve = Calibrator.curve } }
        self.lock(false)
        if speed != nil, self.autoLock, self.playing { self.lock(true) } else { self.released = true } // stopped: the mouse stays free
    }
    private var ready = false, quitting = false
    private var hints = 0
    private var locked = false                      // the mouse aims, and keys press buttons
    private var released = false                    // the player let go by hand; wait until the match screen goes away
    private var inMenu = false                      // a key that opens a menu freed the mouse
    private var autoLock = UserDefaults.standard.object(forKey: "autoLock") as? Bool ?? true
    private var memory = (UserDefaults.standard.object(forKey: "memory") as? Int).flatMap { Home.memoryChoices().contains($0) ? $0 : nil } // nil: automatic
    private var clicking = false
    private var frames = 0, sameAnswer = 0, playing = false
    private var activity: NSObjectProtocol?

    init(home: Home, editor: Editor) {
        place = home; self.editor = editor; stage = Stage(editor: editor)
        let emulator = Emulator(root: home.folder)
        self.emulator = emulator
        controls = Controls(layout: editor.layout) { emulator.touch($0) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        stage.update.target = self; stage.update.action = #selector(getUpdate)
        if checksUpdates { Updates.check(updateSource) { [weak self] in self?.updateFound($0) } }
        if UserDefaults.standard.bool(forKey: "showSpeed") { toggleSpeed() }
        stage.screen.sharper = UserDefaults.standard.bool(forKey: "sharper")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Octothumb"
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.minSize = NSSize(width: 640, height: 380)
        window.contentView = stage
        let card = CalibratorOverlay(rootView: CalibratorView(calibrator: calibrator)); card.sizingOptions = []; card.frame = stage.bounds; card.autoresizingMask = [.width, .height]; stage.addSubview(card)
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = .fullScreenPrimary
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center(); window.setFrameAutosaveName("main")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        calibrator.onStep = { [weak self] step in // only the steps that need the mouse take it
            guard let self, step != .off else { return }
            self.lock(step == .swipe || step == .feel); self.window.makeFirstResponder(self.stage.screen)
        }
        controls.sees = { [weak self] mark in self?.emulator.pixels.map { similarity(UnsafeRawPointer($0), mark) >= mark.match } ?? false }
        connectInput()
        editor.onChange = { [weak self] in self?.controls.layout = $0 }
        if place.missing.isEmpty { startAndroid() } else { setUp() }
    }

    // The first time, Android has to be downloaded.
    private var setup: Setup?
    private func setUp() {
        let mirror = ProcessInfo.processInfo.environment["OCTOTHUMB_SOURCE"].flatMap(URL.init) // for tests; the files are checked all the same
        let setup = mirror.map { Setup(home: place, source: $0) } ?? Setup(home: place); self.setup = setup
        let view = NSHostingView(rootView: SetupView(setup: setup)); view.sizingOptions = []; view.frame = stage.bounds; view.autoresizingMask = [.width, .height]
        stage.addSubview(view)
        setup.onDone = { [weak self] in view.removeFromSuperview(); self?.setup = nil; self?.startAndroid(first: true) }
    }

    private func startAndroid(first: Bool = false) {
        do { try place.prepare(height: height) } catch { started("Octothumb can't write in \(place.folder.path): \(error.localizedDescription)"); return }
        if first { stage.status.stringValue = "Starting Android for the first time. This takes a minute or two…" }
        controls.onFree = { [weak self] in guard let self, self.locked else { return }; self.lock(false); self.inMenu = true }

        // Otherwise macOS slows down the app, and Android with it, whenever another window is in front.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical], reason: "Playing")
        emulator.memory = memory ?? Home.usualMemory()
        emulator.onFrame = { [weak self] madeAt in self?.frame(madeAt) }
        emulator.onStopped = { [weak self] in DispatchQueue.main.async { self?.stopped() } }
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = self.emulator.start()
            DispatchQueue.main.async { self.started(problem) }
        }
        // macOS stops Android from starting until the player answers its question about the folder.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, !self.ready, !self.stage.spinner.isHidden, !self.quitting, self.place.folder.path.contains("/Downloads/") else { return }
            self.stage.status.stringValue = "Still starting. If macOS asks about the Downloads folder, click Allow."
        }
        // Keeps a small speed log in logs/app.log, one line every 5 seconds.
        out = logs.fresh("app")
        out?.write(Data((Date().formatted(date: .numeric, time: .standard) + "\n" + about.joined(separator: "\n") + "\n").utf8))
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.ready else { return }
            let time = Date().formatted(date: .omitted, time: .standard)
            self.out?.write(Data("\(time) \(self.stage.screen.stats.report()) | playing \(self.playing) locked \(self.locked) mouse \(Int(self.rawSum)) raw \(Int(self.fastSum)) sped up\(self.stage.screen.recorder?.soundStuck == true ? " | SOUND STUCK" : "")\n".utf8)); self.rawSum = 0; self.fastSum = 0
        }
    }

    private var out: FileHandle?
    private func started(_ problem: String?) {
        stage.spinner.isHidden = true
        out?.write(Data((problem ?? "connected").utf8 + [10]))
        if let problem { stage.status.stringValue = problem; return }
        ready = true
        if microphone { askForMicrophone() }
        if clips { record(true) }
        stage.status.isHidden = true; stage.mascot.isHidden = true; stage.update.isHidden = true // it stays in the menu
        stage.screen.isHidden = false
        window.makeFirstResponder(stage.screen)
        DispatchQueue.global().async {
            self.emulator.watchApps { app in DispatchQueue.main.async { self.inFront(app) } }
            self.openFirst()
        }
    }

    // Opens Free Fire if it is installed. A new player is taken to its Play Store page once; after that, Android's home screen.
    private func openFirst() {
        if emulator.adb("shell", "pm path \(Home.freeFire)") != nil { openGame(); return }
        guard !UserDefaults.standard.bool(forKey: "offeredGame") else { return }
        UserDefaults.standard.set(true, forKey: "offeredGame")
        emulator.adb("shell", "am start -a android.intent.action.VIEW -d 'market://details?id=\(Home.freeFire)' com.android.vending", seconds: 20)
    }

    // Every game has its own keymaps, so they change together.
    private func inFront(_ app: String) {
        guard ready, !quitting, app != editor.app else { return }
        out?.write(Data("in front: \(app)\n".utf8))
        if editor.editing { toggleEdit() }
        calibrator.cancel(); lock(false); endClick(at: nil); released = false; inMenu = false
        editor.show(app: app)
    }
    // Free Fire's match buttons tell when its keys should work. We can't see that in other games,
    // so there the mapped keys work all the time, and the rest of the keyboard types as usual.
    private var gameKeys = true
    private func isGameKey(_ name: String?) -> Bool { gameKeys && editor.layout.playingMarks.isEmpty && !editor.isEmpty && name.map(editor.uses) == true }
    @objc private func toggleGameKeys() { gameKeys.toggle(); controls.releaseAll() }

    private func stopped() {
        guard !quitting else { return }
        out?.write(Data("Android closed the connection\n".utf8))
        calibrator.cancel(); if editor.editing { toggleEdit() }
        lock(false); ready = false
        stage.screen.isHidden = true; stage.keys.isHidden = true
        stage.status.isHidden = false; stage.mascot.isHidden = false; stage.status.stringValue = "Android closed. Quit and open Octothumb again."
    }

    // Runs on the network thread, once per picture.
    private func frame(_ madeAt: UInt64) {
        guard let pixels = emulator.pixels else { return }
        stage.screen.show(pixels, madeAt: madeAt)
        frames += 1
        guard frames % 6 == 0 else { return } // look for the match buttons about ten times a second
        DispatchQueue.main.async { self.checkPlaying(pixels) }
    }

    private func checkPlaying(_ pixels: UnsafeRawPointer) {
        guard !quitting, ready else { return }
        let answer = isPlaying(pixels, controls.marksToCheck())
        sameAnswer = answer == playing ? 0 : sameAnswer + 1
        if sameAnswer >= (answer ? 3 : 2) { // must repeat, so a flash can't fool it
            playing = answer; sameAnswer = 0
            playingChanged(answer)
        }
    }

    private func playingChanged(_ now: Bool) {
        if !now { inMenu = false }
        if !now { // forget a release by hand only once the match screen has really gone
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !self.playing { self.released = false } }
        }
        guard autoLock, !editor.editing, !calibrator.on else { return }
        if now && !released && window.isKeyWindow { lock(true) }
        if !now { lock(false) }
    }

    // MARK: mouse lock

    private func lock(_ on: Bool) {
        guard on != locked, !on || (ready && !editor.editing) else { return }
        locked = on; if on { inMenu = false }
        controls.releaseAll()
        endClick(at: nil)
        if on {
            // Keep the hidden pointer in the middle of our window, so clicks always land here.
            let middle = window.convertPoint(toScreen: stage.convert(NSPoint(x: stage.bounds.midX, y: stage.bounds.midY), to: nil))
            CGWarpMouseCursorPosition(CGPoint(x: middle.x, y: NSScreen.screens[0].frame.height - middle.y))
            CGAssociateMouseAndMouseCursorPosition(0)
            NSCursor.hide()
            say("Mouse locked. Press \(calibrator.on ? "Esc" : shown(editor.lockKey)) to get it back.") // always say how
        } else {
            stage.hint.isHidden = true
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
        }
        window.title = on ? "Octothumb: mouse locked (press \(shown(editor.lockKey)) to release)" : "Octothumb"
    }
    @objc private func toggleLock() { if calibrator.on { calibrator.cancel(); return }; let on = !locked; released = !on; inMenu = false; lock(on) }

    // MARK: mouse and keys

    private func connectInput() {
        let screen = stage.screen
        NSEvent.isMouseCoalescingEnabled = false // every movement counts; moved() sends them on together
        screen.onMove = { [weak self] event in self?.moved(event) }
        screen.onMouseButton = { [weak self] button, down, at in
            guard let self, self.ready else { return }
            if self.calibrator.on { return }
            if self.locked { self.controls.key("Mouse\(button + 1)", down: down); return }
            if button > 0 { let name = "Mouse\(button + 1)"; if self.isGameKey(name) { self.controls.key(name, down: down) }; return }
            if down { self.clicking = true; self.emulator.touch([Finger(id: 0, x: Int(at.x), y: Int(at.y), down: true)]) } else { self.endClick(at: at) }
        }
        screen.onDrag = { [weak self] at in
            guard let self, self.clicking else { return }
            self.emulator.touch([Finger(id: 0, x: Int(at.x), y: Int(at.y), down: true)])
        }
        screen.onScroll = { [weak self] event, at in self?.calibrator.on == true ? () : self?.locked == true || self?.isGameKey("WheelUp") == true || self?.isGameKey("WheelDown") == true ? self?.wheel(event) : self?.scroll(event, at) }
        screen.onKey = { [weak self] event, down in self?.key(event, down) }
        // macOS turns keys into shortcuts while Command is down, and hides their release.
        // So while playing, a mapped Command is just a key: no shortcut can quit or hide the app.
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, self.locked, !self.calibrator.on, event.window === self.window, event.modifierFlags.contains(.command),
                  event.type == .keyUp || self.editor.uses("Command") else { return event }
            self.key(event, event.type == .keyDown)
            return nil
        }
        screen.onModifiers = { [weak self] event in
            guard let self, !self.calibrator.on, let name = keyName(event.keyCode), self.locked || self.isGameKey(name) else { return }
            self.controls.key(name, down: modifierDown(event) != nil)
        }
    }

    // macOS speeds the pointer up when the mouse moves fast, which makes aiming uneven. Once the mouse is
    // set up (aim.raw), we use its movement from before that.
    private var moveX = 0.0, moveY = 0.0, movedAt = 0.0, moveWaits = false, rawSum = 0.0, fastSum = 0.0
    private func moved(_ event: NSEvent) {
        guard locked else { return }
        let fast = (Double(event.deltaX), Double(event.deltaY)), raw = rawMove(event) ?? fast
        rawSum += abs(raw.0); fastSum += abs(fast.0)
        let use = calibrator.on || controls.layout.aim.raw == true ? raw : fast
        moveX += use.0; moveY += use.1
        let wait = 0.004 - (ProcessInfo.processInfo.systemUptime - movedAt) // at most 250 times a second
        if wait <= 0 { sendMove() } else if !moveWaits { moveWaits = true; DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.moveWaits = false; self?.sendMove() } }
    }
    private func sendMove() {
        let x = moveX, y = moveY; moveX = 0; moveY = 0; movedAt = ProcessInfo.processInfo.systemUptime
        guard locked, x != 0 || y != 0 else { return }
        calibrator.on ? calibrator.move(x, y) : controls.look(dx: x, dy: y)
    }

    private func endClick(at: CGPoint?) {
        guard clicking else { return }
        clicking = false
        emulator.touch([Finger(id: 0, x: Int(at?.x ?? 0), y: Int(at?.y ?? 0), down: false)])
    }

    private func key(_ event: NSEvent, _ down: Bool) {
        if down && event.modifierFlags.contains(.command) && (calibrator.on || !(locked && editor.uses("Command"))) { return }
        guard ready else { return }
        let name = keyName(event.keyCode)
        if calibrator.on { if down { name == editor.lockKey || name == "F1" ? calibrator.cancel() : calibrator.key(name) }; return }
        if name == editor.lockKey || name == "F1" { if down && !event.isARepeat { toggleLock() }; return }
        if locked, clips, name == clipKey, !editor.uses(clipKey) { if down && !event.isARepeat { saveClip() }; return }
        if locked { if let name, !event.isARepeat { controls.key(name, down: down) }; return }
        if isGameKey(name) { if let name, !event.isARepeat { controls.key(name, down: down) }; return }
        guard down else { return }
        // The key that opened a menu also locks the mouse again.
        if inMenu, let name, editor.layout.buttons.contains(where: { $0.key == name && $0.frees == true }) { lock(true); return }
        let special = ["Escape": "GoBack", "Return": "Enter", "Delete": "Backspace", "Tab": "Tab", "Left": "ArrowLeft", "Right": "ArrowRight", "Up": "ArrowUp", "Down": "ArrowDown"]
        if let name, let key = special[name] { emulator.press(key); return }
        if let text = event.characters, !text.isEmpty, text.allSatisfy({ $0.isASCII && !$0.isNewline }), text.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }) { emulator.type(text) }
    }

    // While playing, each notch of the wheel presses the WheelUp or WheelDown key.
    private var wheelSum = 0.0, wheelTime = 0.0
    private func wheel(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty, event.timestamp - wheelTime > 0.12 else { return } // one swipe on a trackpad is one notch or a few, not fifty
        wheelSum += wheelTurn(event)
        guard abs(wheelSum) >= 1 else { return }
        let name = wheelSum > 0 ? "WheelUp" : "WheelDown"
        wheelSum = 0; wheelTime = event.timestamp
        controls.key(name, down: true); controls.key(name, down: false)
    }

    // Scrolling drags a finger, like a thumb on a phone.
    private var scrollFinger: Finger?, scrollEnd: DispatchWorkItem?
    private func scroll(_ event: NSEvent, _ at: CGPoint) {
        guard ready, !clicking else { return }
        let step = event.hasPreciseScrollingDeltas ? 2.0 : 40.0
        if scrollFinger == nil {
            guard event.scrollingDeltaY != 0 || event.scrollingDeltaX != 0 else { return }
            scrollFinger = Finger(id: 0, x: Int(at.x), y: Int(at.y), down: true)
            emulator.touch([scrollFinger!])
        }
        scrollFinger!.x += Int(event.scrollingDeltaX * step); scrollFinger!.y += Int(event.scrollingDeltaY * step)
        emulator.touch([scrollFinger!])
        scrollEnd?.cancel()
        let end = DispatchWorkItem { [weak self] in
            guard let self, var f = self.scrollFinger else { return }
            f.down = false; self.emulator.touch([f]); self.scrollFinger = nil
        }
        scrollEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: end)
    }

    // MARK: menu

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(), menu = NSMenu(title: title)
            items.forEach(menu.addItem); holder.submenu = menu; bar.addItem(holder)
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mask: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.keyEquivalentModifierMask = mask; i.target = target; return i
        }
        updateItem = item("Check for Updates…", #selector(checkNow), target: self)
        menu("Octothumb", [item("About Octothumb", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), updateItem, item("Check When Opening", #selector(toggleChecks), target: self), .separator(), item("Hide Octothumb", #selector(NSApplication.hide(_:)), "h"), .separator(), item("Quit Octothumb", #selector(NSApplication.terminate(_:)), "q")])
        menu("Controls", [item("Lock or Release Mouse (F1)", #selector(toggleLock), target: self), item("Lock Automatically in Matches", #selector(toggleAuto), "l", target: self), .separator(),
                          item("Show Keys", #selector(toggleKeys), "k", target: self), item("Use Game Keys", #selector(toggleGameKeys), "j", target: self), item("Edit Keys", #selector(toggleEdit), "e", target: self), item("Undo Key Change", #selector(undo), "z", target: self), .separator(),
                          item("Set Up Mouse…", #selector(calibrate), "u", target: self), item("Aim Faster", #selector(faster), "=", target: self), item("Aim Slower", #selector(slower), "-", target: self)])
        let memoryItem = NSMenuItem(title: "Memory", action: nil, keyEquivalent: ""), choices = NSMenu(title: "Memory")
        for size in [0] + Home.memoryChoices() { // 0: automatic
            let i = item(size == 0 ? "Automatic (\(Home.usualMemory() / 1024) GB)" : "\(size / 1024) GB", #selector(chooseMemory), target: self); i.tag = size; choices.addItem(i)
        }
        memoryItem.submenu = choices
        let sizeItem = NSMenuItem(title: "Resolution", action: nil, keyEquivalent: ""), sizes = NSMenu(title: "Resolution")
        for (size, note) in zip(Home.heights, ["fastest", "usual", "sharpest"]) { let i = item("\(size)p (\(note))", #selector(chooseHeight), target: self); i.tag = size; sizes.addItem(i) }
        sizeItem.submenu = sizes
        menu("Android", [item("Open Free Fire", #selector(openGame), "g", target: self), item("Play Store", #selector(playStore), "p", target: self), item("Android Settings", #selector(androidSettings), ",", target: self), .separator(), item("Back", #selector(back), "[", target: self), item("Home", #selector(home), "h", [.command, .shift], target: self),
                         item("Recent Apps", #selector(recents), "r", target: self), .separator(), item("Louder", #selector(louder), "\u{F700}", target: self), item("Quieter", #selector(quieter), "\u{F701}", target: self), .separator(), item("Use Microphone", #selector(toggleMicrophone), target: self), sizeItem, memoryItem])
        menu("Clips", [item("Keep the Last 30 Seconds", #selector(toggleClips), target: self), item("Save Clip (\(clipKey) While Playing)", #selector(saveClip), "s", target: self), .separator(), item("Show Clips", #selector(showClips), target: self)])
        menu("Window", [item("Minimise", #selector(NSWindow.miniaturize(_:)), "m"), item("Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]), .separator(), item("Sharper Picture (MetalFX)", #selector(toggleSharper), target: self), item("Show Speed", #selector(toggleSpeed), "i", target: self)])
        menu("Help", [item("Save Report…", #selector(saveReport), target: self), item("Octothumb on GitHub", #selector(openGitHub), target: self)])
        NSApp.mainMenu = bar
    }
    @objc private func toggleAuto() { autoLock.toggle(); UserDefaults.standard.set(autoLock, forKey: "autoLock") }
    // MARK: clips

    private var clips = UserDefaults.standard.bool(forKey: "clips")
    private let clipKey = "B" // only while the mouse is locked, and only if the keymap doesn't use it
    private let clipFolder = (FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies")).appending(path: "Octothumb")
    private func record(_ on: Bool) {
        let recorder = stage.screen.recorder
        recorder?.turn(on)
        emulator.listen(on ? { recorder?.sound($0, at: $1) } : nil)
    }
    @objc private func toggleClips() {
        clips.toggle(); UserDefaults.standard.set(clips, forKey: "clips")
        if ready { record(clips) }
        say(clips ? "Recording. Press \(clipKey) in a match to save the last 30 seconds." : "Recording is off.")
    }
    @objc private func saveClip() {
        guard ready, clips, let recorder = stage.screen.recorder else { return }
        let stuck = recorder.soundStuck
        let file = clipFolder.appending(path: "Octothumb \(Logs.stamp(Date())).mp4")
        say("Saving the last 30 seconds…")
        recorder.save(to: file) { [weak self] problem in DispatchQueue.main.async { self?.say(problem.map(\.localizedDescription) ?? (stuck ? "Clip saved, but the game's sound is stuck. Leave the game for a few seconds to fix it." : "Clip saved. Find it under Clips > Show Clips.")) } }
    }
    @objc private func showClips() {
        lock(false); try? FileManager.default.createDirectory(at: clipFolder, withIntermediateDirectories: true); NSWorkspace.shared.open(clipFolder)
    }
    // A short message over the game.
    private func say(_ text: String) {
        hints += 1; let n = hints
        stage.hint.stringValue = text; stage.hint.isHidden = !ready
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.hints == n { self?.stage.hint.isHidden = true } }
    }

    // MARK: speed, reports and updates

    private var speedTimer: Timer?
    @objc private func toggleSpeed() {
        let on = speedTimer == nil
        UserDefaults.standard.set(on, forKey: "showSpeed")
        speedTimer?.invalidate(); speedTimer = nil
        stage.speed.isHidden = true
        guard on else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.stage.speed.isHidden = !self.ready
            if self.ready { self.stage.speed.stringValue = self.stage.screen.stats.live() }
        }
        RunLoop.main.add(timer, forMode: .common); speedTimer = timer
    }

    private lazy var logs = Logs(folder: place.folder.appending(path: "logs"))
    private var about: [String] {
        func system(_ name: String) -> String { var n = 0; sysctlbyname(name, nil, &n, nil, 0); guard n > 1 else { return "?" }; var c = [CChar](repeating: 0, count: n); sysctlbyname(name, &c, &n, nil, 0); return String(cString: c) }
        return ["Octothumb \(Updates.mine)", "\(system("hw.model")), \(system("machdep.cpu.brand_string")), \(Home.macMemory >> 30) GB, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
                "Android memory \(memory ?? Home.usualMemory()) MB\(memory == nil ? " (automatic)" : ""), \(height)p, sharper picture \(stage.screen.sharper ? "on" : "off"), clips \(clips ? "on" : "off")"]
    }
    @objc private func saveReport() {
        lock(false)
        let panel = NSSavePanel(); panel.preventsApplicationTerminationWhenModal = false
        panel.nameFieldStringValue = "Octothumb report \(Logs.stamp(Date())).txt"
        panel.message = "The report has Octothumb's logs: speed, errors, and the names of the apps you opened in Android. Your name and logins are not in it."
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard let self, answer == .OK, let file = panel.url else { return }
            do { try self.logs.report(about: self.about).write(to: file, atomically: true, encoding: .utf8); NSWorkspace.shared.activateFileViewerSelecting([file]) } catch { NSAlert(error: error).beginSheetModal(for: self.window) }
        }
    }
    @objc private func openGitHub() { NSWorkspace.shared.open(URL(string: "https://github.com/bhargavak04/octothumb")!) }

    private var updateItem: NSMenuItem!, newVersion: String?
    private let updateSource = ProcessInfo.processInfo.environment["OCTOTHUMB_UPDATES"].flatMap(URL.init) ?? Updates.question // another place for tests
    private var checksUpdates: Bool { UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true }
    @objc private func toggleChecks() { UserDefaults.standard.set(!checksUpdates, forKey: "checkUpdates") }
    // Shown on the starting screen and in the menu, never over a game.
    private func updateFound(_ answer: Updates.Answer) {
        guard case .newer(let version) = answer else { return }
        newVersion = version
        updateItem.title = "Get Octothumb \(version)…"
        stage.update.title = "Octothumb \(version) is out. See what's new"; stage.update.isHidden = ready; stage.needsLayout = true
    }
    @objc private func getUpdate() { lock(false); NSWorkspace.shared.open(Updates.page) }
    @objc private func checkNow() {
        if newVersion != nil { getUpdate(); return }
        lock(false)
        Updates.check(updateSource) { [weak self] answer in
            guard let self else { return }
            self.updateFound(answer)
            let alert = NSAlert()
            switch answer {
            case .newer(let version):
                alert.messageText = "Octothumb \(version) is out"; alert.informativeText = "You have \(Updates.mine). Your games, logins and keymaps stay when you replace the app."
                alert.addButton(withTitle: "See What's New"); alert.addButton(withTitle: "Later")
            case .latest: alert.messageText = "You have the newest version"; alert.informativeText = "Octothumb \(Updates.mine)"
            case .unknown: alert.messageText = "Couldn't check for updates"; alert.informativeText = "GitHub didn't answer. Try again later."
            }
            alert.beginSheetModal(for: self.window) { if case .newer = answer, $0 == .alertFirstButtonReturn { self.getUpdate() } }
        }
    }

    @objc private func toggleSharper() { stage.screen.sharper.toggle(); UserDefaults.standard.set(stage.screen.sharper, forKey: "sharper") }
    // Android gets its memory when it starts, so a new choice needs a restart.
    @objc private func chooseMemory(_ item: NSMenuItem) {
        let choice = item.tag == 0 ? nil : item.tag
        guard choice != memory else { return }
        memory = choice; UserDefaults.standard.set(choice, forKey: "memory")
        guard emulator.memory != nil, emulator.memory != choice ?? Home.usualMemory() else { return } // not started yet, or back to what it has now
        let size = (choice ?? Home.usualMemory()) / 1024
        offerRestart("Restart to give Android \(size) GB?", size * 4 > Int(Home.macMemory >> 30) ? "\n\nThis is a lot for this Mac. If everything gets slow, choose less." : "")
    }
    private var height = (UserDefaults.standard.object(forKey: "resolution") as? Int).flatMap { Home.heights.contains($0) ? $0 : nil } ?? Emulator.screen.height
    @objc private func chooseHeight(_ item: NSMenuItem) {
        guard item.tag != height else { return }
        height = item.tag; UserDefaults.standard.set(height, forKey: "resolution")
        guard ready, Emulator.real.height != height else { return } // not started yet, or back to what it has now
        offerRestart("Restart to play at \(height)p?", "")
    }
    private func offerRestart(_ question: String, _ more: String) {
        lock(false)
        let alert = NSAlert(); alert.messageText = question
        alert.informativeText = "This closes your game. If you choose Later, it changes the next time you open Octothumb." + more
        alert.addButton(withTitle: "Restart"); alert.addButton(withTitle: "Later")
        alert.beginSheetModal(for: window) { [weak self] answer in if answer == .alertFirstButtonReturn { self?.reopen = true; NSApp.terminate(nil) } }
    }
    // Games hear the Mac's microphone only when the player turns this on here and allows it in macOS and in Android.
    private var microphone = UserDefaults.standard.bool(forKey: "microphone")
    private func setMicrophone(_ on: Bool) { microphone = on; UserDefaults.standard.set(on, forKey: "microphone"); if ready { emulator.microphone(on) } }
    @objc private func toggleMicrophone() { if microphone { setMicrophone(false) } else { lock(false); askForMicrophone() } }
    private func askForMicrophone() {
        AVCaptureDevice.requestAccess(for: .audio) { allowed in DispatchQueue.main.async {
            self.setMicrophone(allowed)
            guard !allowed else { return }
            let alert = NSAlert(); alert.messageText = "macOS doesn't let Octothumb use the microphone"
            alert.informativeText = "In System Settings > Privacy & Security > Microphone, turn on Octothumb. Then choose Android > Use Microphone again."
            alert.addButton(withTitle: "Open Settings"); alert.addButton(withTitle: "Later")
            alert.beginSheetModal(for: self.window) { if $0 == .alertFirstButtonReturn { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) } }
        } }
    }
    private var reopen = false
    // Waits until this copy has quit, then opens the app again.
    func applicationWillTerminate(_ notification: Notification) {
        guard reopen else { return }
        let p = Process(); p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.2; done; open \"$1\"", "\(getpid())", Bundle.main.bundlePath]
        try? p.run()
    }
    @objc private func toggleKeys() { stage.keys.isHidden.toggle() }
    @objc private func toggleEdit() {
        guard ready else { return }
        calibrator.cancel()
        let on = !editor.editing
        if on { lock(false); keysShown = !stage.keys.isHidden; frameBefore = window.frame }
        editor.start(on); stage.keys.catchKeys(on)
        stage.keys.isHidden = !on && !keysShown
        if on { panel.place(nextTo: window); panel.orderFront(nil) } else {
            panel.orderOut(nil)
            if !window.styleMask.contains(.fullScreen) { window.setFrame(frameBefore, display: true) }
        }
        window.makeKey(); window.makeFirstResponder(on ? stage.keys : stage.screen)
        if !on && autoLock && playing && !released { lock(true) }
    }
    private var keysShown = false, frameBefore = NSRect.zero
    @objc private func undo() { if editor.editing { editor.undo() } }
    @objc private func calibrate() {
        guard ready, !calibrator.on else { return }
        if editor.editing { toggleEdit() }
        lock(false); calibrator.start()
    }
    @objc private func faster() { changeAim(1.1) }
    @objc private func slower() { changeAim(1 / 1.1) }
    private func changeAim(_ by: Double) {
        editor.edit("speed") { $0.aim.sensitivity = min(max($0.aim.sensitivity * by, 0.01), 50) }
    }
    private func open(_ command: String) { guard ready else { return }; DispatchQueue.global().async { self.emulator.adb("shell", command, seconds: 20) } }
    @objc private func playStore() { open("monkey -p com.android.vending -c android.intent.category.LAUNCHER 1") }
    @objc private func androidSettings() { open("am start -a android.settings.SETTINGS") }
    @objc private func openGame() { let app = Home.freeFire; DispatchQueue.global().async { self.emulator.adb("shell", "monkey -p \(app) -c android.intent.category.LAUNCHER 1") } }
    @objc private func back() { emulator.press("GoBack") }
    @objc private func home() { emulator.press("GoHome") }
    @objc private func recents() { emulator.press("AppSwitch") }
    @objc private func louder() { emulator.press("AudioVolumeUp") }
    @objc private func quieter() { emulator.press("AudioVolumeDown") }
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleAuto) { item.state = autoLock ? .on : .off }
        if item.action == #selector(toggleMicrophone) { item.state = microphone ? .on : .off }
        if item.action == #selector(toggleClips) { item.state = clips ? .on : .off }
        if item.action == #selector(saveClip) { return clips && ready }
        if item.action == #selector(toggleSpeed) { item.state = speedTimer == nil ? .off : .on }
        if item.action == #selector(toggleChecks) { item.state = checksUpdates ? .on : .off }
        if item.action == #selector(toggleSharper) { item.state = stage.screen.sharper ? .on : .off; return ScreenView.canSharpen }
        if item.action == #selector(chooseHeight) { item.state = item.tag == height ? .on : .off }
        if item.action == #selector(chooseMemory) { item.state = item.tag == (memory ?? 0) ? .on : .off }
        if item.action == #selector(toggleKeys) { item.state = stage.keys.isHidden ? .off : .on }
        if item.action == #selector(toggleGameKeys) { item.state = gameKeys ? .on : .off; return editor.layout.playingMarks.isEmpty && !editor.isEmpty }
        if item.action == #selector(toggleEdit) { item.state = editor.editing ? .on : .off }
        return true
    }

    // MARK: window and quitting

    func windowDidResignKey(_ notification: Notification) { calibrator.cancel(); lock(false); controls.releaseAll(); endClick(at: nil) }
    func windowDidBecomeKey(_ notification: Notification) { if autoLock && playing && !released && !inMenu { lock(true) } }
    func windowDidChangeOcclusionState(_ notification: Notification) { stage.screen.visible = window.occlusionState.contains(.visible) }
    func windowShouldClose(_ sender: NSWindow) -> Bool { NSApp.terminate(nil); return false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !quitting else { return .terminateLater }
        if editor.editing { toggleEdit() }
        setup?.stop(); lock(false); quitting = true; ready = false
        stage.screen.isHidden = true; stage.keys.isHidden = true; stage.spinner.isHidden = false
        stage.status.isHidden = false; stage.mascot.isHidden = false; stage.status.stringValue = "Shutting Android down…"
        DispatchQueue.global().async { self.emulator.stop(); RunLoop.main.perform(inModes: [.common, .modalPanel]) { NSApp.reply(toApplicationShouldTerminate: true) } }
        return .terminateLater
    }
}

func fail(_ message: String) -> Never {
    let alert = NSAlert(); alert.messageText = "Octothumb can't start"; alert.informativeText = message; alert.runModal(); exit(1)
}

let application = NSApplication.shared
application.setActivationPolicy(.regular)
let home = Home.find(), delegate: App
guard let file = Bundle.main.url(forResource: "freefire", withExtension: "json") else { fail("The app is incomplete. Download it again.") }
do { delegate = App(home: home, editor: Editor(profiles: try Profiles(file: file, mine: home.folder.appending(path: "controls/mine")))) } catch { fail("It can't read its keymap. Download the app again.\n\n\(error.localizedDescription)") }
application.delegate = delegate
signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
let signals = [SIGINT, SIGTERM].map { number in
    let s = DispatchSource.makeSignalSource(signal: number, queue: .main); s.setEventHandler { RunLoop.main.perform { application.terminate(nil) } }; s.resume(); return s
}
application.run()
