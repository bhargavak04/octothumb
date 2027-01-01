import AppKit
import Combine

// The saved keymaps of one game at a time. Free Fire's Default is controls/freefire.json, and every other
// game's is empty. Neither is ever changed by the app. The player's own are files in controls/mine, and
// those of other games are in a folder with the game's Android name, such as controls/mine/com.example.game.
final class Profiles {
    static let original = "Default"
    private let mine: URL, freeFire: Layout
    private(set) var app: String
    init(file: URL, mine: URL? = nil) throws {
        self.mine = mine ?? file.deletingLastPathComponent().appending(path: "mine")
        var l = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: file)); l.tidy(); freeFire = l; app = l.app
    }
    var isFreeFire: Bool { app == freeFire.app }
    private var folder: URL { isFreeFire ? mine : mine.appending(path: app) }
    private var defaults: Layout { isFreeFire ? freeFire : .blank(app) }
    var blank: Layout { var l = Layout.blank(app); l.playingMarks = defaults.playingMarks; l.itemMark = defaults.itemMark; return l }
    // The name becomes a folder, so only a real Android name will do.
    func use(_ app: String) -> Bool { guard app.wholeMatch(of: #/[A-Za-z]\w*(\.[A-Za-z]\w*)+/#) != nil else { return false }; self.app = app; return true }
    private func url(_ name: String) -> URL { folder.appending(path: name + ".json") }
    var names: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return [Self.original] + files.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    // A name that is safe as a file name and not taken yet.
    func free(_ wanted: String, except: String? = nil) -> String {
        var clean = String(wanted.map { "/:\\".contains($0) || $0.isNewline ? "-" : $0 }.prefix(40)).trimmingCharacters(in: .whitespaces)
        while clean.hasPrefix(".") { clean.removeFirst() }
        if clean.isEmpty { clean = "My keys" }
        let taken = Set(names.filter { $0 != except }.map { $0.lowercased() })
        if !taken.contains(clean.lowercased()) { return clean }
        return (2...).lazy.map { "\(clean) \($0)" }.first { !taken.contains($0.lowercased()) }!
    }
    func read(_ url: URL) throws -> Layout {
        var l = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: url)); l.tidy()
        l.playingMarks = defaults.playingMarks; l.itemMark = defaults.itemMark; l.app = defaults.app // these belong to the game, not to the player's keys
        return l
    }
    func load(_ name: String) -> Layout? { name == Self.original ? defaults : try? read(url(name)) }
    func save(_ layout: Layout, as name: String) throws {
        guard name != Self.original else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try layout.encoded().write(to: url(name), options: .atomic)
    }
    func rename(_ old: String, to new: String) throws { try FileManager.default.moveItem(at: url(old), to: url(new)) }
    func trash(_ name: String) throws { try FileManager.default.trashItem(at: url(name), resultingItemURL: nil) }
}

extension Layout {
    func encoded() throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Keep each number pattern on one line, so the file stays readable.
        let text = String(decoding: try e.encode(self), as: UTF8.self)
        return Data(text.replacing(#/\[\s+(\d+(?:,\s+\d+)+)\s+\]/#) { "[" + $0.1.replacing(#/\s+/#, with: "") + "]" }.utf8)
    }
}

// Something the panel can add to the game.
struct Preset: Identifiable, Equatable {
    var id: String { name }
    let name: String, kind: Layout.Kind, symbol: String, help: String
    var frees = false
    static let all: [Preset] = [
        .init(name: "Tap", kind: .tap, symbol: "hand.tap", help: "One quick tap, however long you hold the key"),
        .init(name: "Hold", kind: .hold, symbol: "hand.point.down", help: "Stays pressed as long as the key"),
        .init(name: "Repeated tap", kind: .repeat, symbol: "repeat", help: "Keeps tapping while you hold the key"),
        .init(name: "Fire and aim", kind: .drag, symbol: "scope", help: "Stays pressed, and moving the mouse drags it. For fire buttons and gloo walls"),
        .init(name: "Free look", kind: .drag, symbol: "eye", help: "Put it on the eye button. Hold the key and move the mouse to look around"),
        .init(name: "Open a menu", kind: .tap, symbol: "cart", help: "Taps, then frees the mouse so you can click. The same key locks it again", frees: true),
        .init(name: "Swipe", kind: .swipe, symbol: "arrow.up.right", help: "Slides a finger from the label to the small circle"),
        .init(name: "Zoom in", kind: .zoomIn, symbol: "plus.magnifyingglass", help: "Two fingers move apart"),
        .init(name: "Zoom out", kind: .zoomOut, symbol: "minus.magnifyingglass", help: "Two fingers move together"),
        .init(name: "Script", kind: .script, symbol: "list.bullet", help: "A list of taps and swipes on one key"),
    ]
}

// Everything the key editor knows: the keymap, what is picked, and undo.
final class Editor: ObservableObject {
    @Published private(set) var layout: Layout
    @Published var picked: Int? { didSet { if picked != oldValue { note = nil; listening = false } } }
    @Published var listening = false     // the key box in the panel was clicked; the next key goes there
    @Published var note: String?         // why something was refused
    @Published var placing: Preset?      // chosen in the panel; the next click on the game puts it there
    @Published var addingSpot = false    // the next click adds a tap to the picked script
    @Published private(set) var profile: String
    @Published private(set) var names: [String]
    @Published var opacity: Double { didSet { settings.set(opacity, forKey: "keysOpacity") } }
    @Published private(set) var editing = false
    var onChange: ((Layout) -> Void)?
    private let profiles: Profiles, settings: UserDefaults
    private var past: [Layout] = [], lastGroup = "", lastTime = 0.0

    static let unset = "?" // a new button that has no key yet
    static let moves: [(name: String, key: WritableKeyPath<Layout.Stick, String>)] = [("Forward", \.up), ("Left", \.left), ("Back", \.down), ("Right", \.right), ("Sprint", \.sprint)]
    static let aim = 5, first = 6 // labels 0 to 4 are the joystick, 5 is the aim, and the rest are buttons

    init(profiles: Profiles, settings: UserDefaults = .standard) {
        self.profiles = profiles; self.settings = settings
        opacity = settings.object(forKey: "keysOpacity") as? Double ?? 0.45
        let wanted = settings.string(forKey: Self.setting(profiles)) ?? Profiles.original
        let found = profiles.load(wanted)
        profile = found == nil ? Profiles.original : wanted
        layout = found ?? profiles.load(Profiles.original)!
        names = profiles.names
    }

    private static func setting(_ p: Profiles) -> String { p.isFreeFire ? "keymap" : "keymap." + p.app }
    private func remember(_ name: String) { settings.set(name, forKey: Self.setting(profiles)) }

    // Another game came to the front: use the keymap it had last time.
    func show(app: String) {
        guard app != profiles.app else { return }
        dropUnfinished()
        guard profiles.use(app) else { return }
        let wanted = settings.string(forKey: Self.setting(profiles)) ?? Profiles.original, found = profiles.load(wanted)
        open(found ?? profiles.load(Profiles.original)!, found == nil ? Profiles.original : wanted)
    }
    var app: String { profiles.app }
    var isFreeFire: Bool { profiles.isFreeFire }
    var gameName: String {
        if isFreeFire { return "Free Fire MAX" }
        let parts = app.split(separator: ".").map(String.init), dull = ["android", "app", "apps", "game", "games", "main", "mobile"]
        return (parts.dropFirst().last { !dull.contains($0.lowercased()) } ?? app).capitalized
    }
    var hasStick: Bool { layout.noStick != true }
    // Nothing is mapped yet, so keys should simply type.
    var isEmpty: Bool { layout.buttons.isEmpty && !hasStick }

    var button: Layout.Button? { picked.flatMap { $0 >= Self.first && $0 - Self.first < layout.buttons.count ? layout.buttons[$0 - Self.first] : nil } }
    var canUndo: Bool { !past.isEmpty }
    var lockKey: String { layout.aim.lockKey ?? "`" }
    func uses(_ key: String) -> Bool { (0..<Self.first + layout.buttons.count).contains { self.key($0) == key } }
    func name(_ i: Int) -> String { i < Self.aim ? Self.moves[i].name : i == Self.aim ? "Aim" : layout.buttons[i - Self.first].name }
    func key(_ i: Int) -> String { i < Self.aim ? (hasStick ? layout.joystick[keyPath: Self.moves[i].key] : "") : i == Self.aim ? lockKey : layout.buttons[i - Self.first].key }

    func start(_ on: Bool) { dropUnfinished(); picked = nil; placing = nil; addingSpot = false; note = nil; editing = on }

    // MARK: changes

    // Edits with the same group shortly after each other, such as one drag, are undone together.
    func edit(_ group: String = "", _ change: (inout Layout) -> Void) {
        let now = ProcessInfo.processInfo.systemUptime
        if group.isEmpty || group != lastGroup || now - lastTime > 1.5 {
            if !layout.buttons.contains(where: { $0.key == Self.unset }) { past.append(layout); if past.count > 100 { past.removeFirst() } }
        }
        lastGroup = group; lastTime = now
        var l = layout; change(&l); l.tidy(); layout = l
        store()
    }
    func editButton(_ group: String = "", _ change: (inout Layout.Button) -> Void) {
        guard let i = picked, button != nil else { return }
        edit(group.isEmpty ? "" : "\(group)\(i)") { change(&$0.buttons[i - Self.first]) }
    }
    func undo() {
        guard let l = past.popLast() else { NSSound.beep(); return }
        layout = l; picked = nil; lastGroup = ""; store()
    }
    // Saves, unless a new button is still waiting for its key.
    private func store() {
        guard !layout.buttons.contains(where: { $0.key == Self.unset }) else { return }
        if profile == Profiles.original { profile = profiles.free("My keys") } // the default stays as it is
        write(); onChange?(layout)
    }
    private func write() {
        do { try profiles.save(layout, as: profile) } catch { note = "Could not save: \(error.localizedDescription)" }
        names = profiles.names; remember(profile)
    }
    func dropUnfinished() {
        guard layout.buttons.contains(where: { $0.key == Self.unset }) else { return }
        layout = past.popLast() ?? layout; picked = nil // as it was before adding
    }

    func add(_ p: Preset, x: Double, y: Double) {
        dropUnfinished()
        var b = Layout.Button(name: p.name, key: Self.unset, x: x, y: y)
        let same = layout.buttons.filter { $0.name.hasPrefix(p.name) }.count
        if same > 0 { b.name += " \(same + 1)" }
        b.type = p.kind; if p.frees { b.frees = true }
        switch p.kind {
        case .repeat: b.ms = 100
        case .swipe: b.ms = 200; b.x2 = x; b.y2 = max(y - 200, 0)
        case .zoomIn, .zoomOut: b.ms = 200
        case .script: b.run = ["tap \(percent(x, 1600)) \(percent(y, 900))"]
        default: break
        }
        past.append(layout); layout.buttons.append(b); picked = Self.first + layout.buttons.count - 1; placing = nil
    }
    func percent(_ v: Double, _ of: Double) -> String { String(format: "%g", (v / of * 1000).rounded() / 10) }
    func addSpot(x: Double, y: Double) {
        addingSpot = false
        editButton { $0.run = ($0.run ?? []).filter { !$0.isEmpty } + ["tap \(percent(x, 1600)) \(percent(y, 900))", "wait 100"] }
    }
    func duplicate() {
        guard var b = button, b.key != Self.unset else { return }
        past.append(layout); b.key = Self.unset; b.x = min(b.x + 60, 1599); b.name += " copy"
        layout.buttons.append(b); picked = Self.first + layout.buttons.count - 1
    }
    func remove() {
        guard let i = picked, button != nil else { NSSound.beep(); return }
        if button!.key == Self.unset { dropUnfinished(); return }
        picked = nil; edit { $0.buttons.remove(at: i - Self.first) }
    }

    func rebind(_ key: String) {
        guard let i = picked else { return }
        func refuse(_ why: String) { note = why; NSSound.beep() }
        note = nil
        let old = self.key(i)
        guard key != old else { listening = false; return }
        if ["F1", "Escape"].contains(key) || (i != Self.aim && key == lockKey) { return refuse("\(shown(key)) is used by Octothumb itself. Press another key") }
        let other = (0..<Self.first + layout.buttons.count).first { $0 != i && $0 != Self.aim && self.key($0) == key }
        // An existing key swaps with this one. A new button has nothing to swap, so it has to pick a free key.
        if let other, old == Self.unset || i == Self.aim { return refuse("\(shown(key)) is already \(name(other)). Press another key") }
        edit { l in
            func set(_ n: Int, _ k: String) {
                if n < Self.aim { l.joystick[keyPath: Self.moves[n].key] = k } else if n == Self.aim { l.aim.lockKey = k } else { l.buttons[n - Self.first].key = k }
            }
            if let other { set(other, old) }
            set(i, key)
        }
        listening = false
        if let other { note = "Swapped with \(name(other)), which is now \(shown(old))" }
    }

    // MARK: saved keymaps

    private func open(_ l: Layout, _ name: String) {
        layout = l; profile = name; past = []; picked = nil; placing = nil; note = nil
        names = profiles.names; remember(name); onChange?(l)
    }
    func choose(_ name: String) { dropUnfinished(); if let l = profiles.load(name) { open(l, name) } else { note = "Could not read \(name)" } }
    func copyProfile() { dropUnfinished(); let l = layout, name = profiles.free(profile == Profiles.original ? "My keys" : profile + " copy"); profile = name; write(); open(l, name) }
    func newProfile() { dropUnfinished(); let l = profiles.blank, name = profiles.free("New keymap"); layout = l; profile = name; write(); open(l, name) }
    func renameProfile(_ wanted: String) {
        guard profile != Profiles.original, wanted != profile else { return }
        let new = profiles.free(wanted, except: profile)
        do { try profiles.rename(profile, to: new); profile = new; names = profiles.names; remember(new) } catch { note = "Could not rename it: \(error.localizedDescription)" }
    }
    func deleteProfile() {
        guard profile != Profiles.original else { return }
        do { try profiles.trash(profile); choose(Profiles.original) } catch { note = "Could not delete it: \(error.localizedDescription)" }
    }
    func resetProfile() { dropUnfinished(); picked = nil; if profile != Profiles.original, let l = profiles.load(Profiles.original) { edit { $0 = l } } }
    func importProfile(_ url: URL) {
        do {
            let l = try profiles.read(url), name = profiles.free(url.deletingPathExtension().lastPathComponent)
            try profiles.save(l, as: name); open(l, name)
        } catch { note = "That file isn't an Octothumb keymap" }
    }
    func exportProfile(_ url: URL) { do { try layout.encoded().write(to: url, options: .atomic) } catch { note = "Could not export it: \(error.localizedDescription)" } }
}

// Key names as the player sees them.
func shown(_ key: String) -> String { ["Mouse1": "Left click", "Mouse2": "Right click", "Mouse3": "Middle click", "WheelUp": "Wheel up", "WheelDown": "Wheel down", "Command": "⌘ Command"][key] ?? key }
