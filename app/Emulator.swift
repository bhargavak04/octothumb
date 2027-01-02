import Foundation

struct Finger { var id: Int; var x: Int; var y: Int; var down: Bool }

// Starts and stops Android, and sends it touches and keys.
final class Emulator {
    // Keys, mouse and keymaps always count in this size, so they fit at every resolution.
    static let screen = (width: 1600, height: 900)
    // How many pixels Android really draws. connect() asks Android.
    static var real = screen
    let root: URL
    private var process: Process?
    private(set) var port = 5554, controlPort = 8554 // Android's usual ones; start() picks others if another app has them
    var memory: Int? // megabytes for Android; nil leaves the phone's own setting
    private var grpc: GRPC?
    private var input: UInt32 = 0
    private(set) var pixels: UnsafeMutableRawPointer?
    var onFrame: ((_ madeAtMicroseconds: UInt64) -> Void)?
    var onStopped: (() -> Void)?

    init(root: URL) { self.root = root }

    private var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["ANDROID_SDK_ROOT"] = root.path + "/.sdk"
        env["ANDROID_HOME"] = root.path + "/.sdk"
        env["ANDROID_USER_HOME"] = root.path + "/.android"
        env["ANDROID_EMULATOR_HOME"] = root.path + "/.android"
        env["ANDROID_AVD_HOME"] = root.path + "/.android/avd"
        env["ANDROID_EMU_VK_SELECT_ICD"] = nil // MoltenVK hides Free Fire's menus
        return env
    }

    @discardableResult
    func adb(_ arguments: String..., seconds: Double = 5) -> String? {
        let p = Process(), pipe = Pipe()
        p.executableURL = root.appending(path: ".sdk/platform-tools/adb")
        p.arguments = ["-s", "emulator-\(port)"] + arguments
        p.environment = environment
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timer)
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); timer.cancel()
        return p.terminationStatus == 0 ? String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    // Boots Android and connects. Runs on a background thread. Returns an error message, or nil when ready.
    func start() -> String? {
        if let mine = running() { // still open from last time
            port = mine.port; controlPort = mine.controlPort
        } else {
            // Another Android app may be using the usual ports. Then ours takes the next free ones.
            guard let pair = stride(from: 5554, through: 5584, by: 2).first(where: { !Self.taken($0) && !Self.taken($0 + 1) }),
                  let control = (8554...8600).first(where: { !Self.taken($0) }) else { return "Other Android apps are using all the connections Octothumb needs. Close them and open Octothumb again." }
            port = pair; controlPort = control
            let p = Process()
            p.executableURL = root.appending(path: ".sdk/emulator/emulator")
            p.arguments = ["-avd", "octo", "-port", "\(port)", "-gpu", "host", "-no-metrics", "-no-snapshot",
                           "-no-window", "-grpc", "\(controlPort)", "-grpc-use-token"] + (memory.map { ["-memory", "\($0)"] } ?? [])
            p.environment = environment
            // Stops grass from blinking black in Free Fire. See steady/steady.c.
            if let steady = Bundle.main.url(forResource: "steady", withExtension: "dylib") { p.environment?["DYLD_INSERT_LIBRARIES"] = steady.path }
            if let out = Logs(folder: root.appending(path: "logs")).fresh("emulator") { p.standardOutput = out; p.standardError = out }
            do { try p.run() } catch { return "Could not start Android: \(error.localizedDescription)" }
            process = p
        }
        // Keep asking "have you finished starting?" until yes, a crash, or ten minutes.
        let startedAt = Date()
        while adb("shell", "getprop", "sys.boot_completed") != "1" {
            if let p = process, !p.isRunning { return "Android stopped while starting. Quit and open Octothumb again. If it keeps happening, choose Help > Save Report." }
            if Date().timeIntervalSince(startedAt) > 600 { return "Android did not start in ten minutes. Quit and open Octothumb again" + (root.path.contains("/Downloads/") ? ", and click Allow if macOS asks about the folder." : ". If it happens again, restart the Mac.") }
            Thread.sleep(forTimeInterval: 0.5)
        }
        // Free Fire runs at 60 instead of 30 pictures a second without Android's extra graphics layer (ANGLE).
        if adb("shell", "settings get global angle_gl_driver_selection_pkgs") == "null" {
            adb("shell", "settings put global angle_gl_driver_selection_pkgs \(Home.freeFire); settings put global angle_gl_driver_selection_values native")
            // You type on the Mac's keyboard, so Android needs no keyboard on the screen and no stylus lesson.
            adb("shell", "settings put secure stylus_handwriting_enabled 0; settings put secure show_ime_with_hard_keyboard 0")
        }
        // Keep the screen landscape, even for apps that ask for portrait.
        adb("shell", "wm set-ignore-orientation-request true; wm user-rotation lock 0")
        return connect()
    }

    private func connect() -> String? {
        guard let token = running()?.token else { return "Android is running without Octothumb's control channel. Close it and try again." }
        guard let g = GRPC(port: UInt16(controlPort), token: token) else { return "Could not connect to Android." }
        // The phone may still be open from last time, with another resolution than the one chosen since.
        let said = (adb("shell", "wm size")?.split(whereSeparator: { !$0.isNumber }) ?? []).prefix(2).compactMap { Int($0) }
        guard said.count == 2, said[0] * 9 == said[1] * 16 else { return "Android's screen has a size Octothumb doesn't know. Quit and open Octothumb again." }
        Self.real = (said[0], said[1])
        let byteCount = Self.real.width * Self.real.height * 4
        // One block of memory both programs can see: Android writes pictures, we read them.
        let name = "/octothumb.\(getpid())" // must be exactly the same text on both sides
        let fd = octo_shm_open(name)
        guard fd >= 0, ftruncate(fd, off_t(byteCount)) == 0,
              let memory = mmap(nil, byteCount, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0), memory != MAP_FAILED else { return "Could not create shared memory." }
        Darwin.close(fd)
        pixels = memory
        g.onClose = { [weak self] in shm_unlink(name); self?.onStopped?() }
        grpc = g
        var transport = Message(); transport.int(1, 1); transport.text(2, name)
        var format = Message(); format.int(1, 1); format.message(6, transport)
        var named = true
        let pictures = g.open("streamScreenshot") { [weak self] reply in
            if named { named = false; shm_unlink(name) } // both sides have it open; drop the name
            let image = Fields(reply), size = Fields(image.blobs[1] ?? Data())
            guard size.ints[3] == UInt64(Emulator.real.width), size.ints[4] == UInt64(Emulator.real.height) else { return }
            self?.onFrame?(image.ints[6] ?? 0)
        }
        g.send(pictures, format, last: true)
        input = g.open("streamInputEvent")
        return nil
    }

    // Is an app on this Mac listening on this port?
    static func taken(_ port: Int) -> Bool {
        func answers(_ family: Int32, _ address: UnsafePointer<sockaddr>, _ size: Int) -> Bool {
            let s = socket(family, SOCK_STREAM, 0); defer { Darwin.close(s) }
            return Darwin.connect(s, address, socklen_t(size)) == 0
        }
        var four = sockaddr_in(); four.sin_family = sa_family_t(AF_INET); four.sin_port = in_port_t(port).bigEndian; four.sin_addr.s_addr = inet_addr("127.0.0.1")
        var six = sockaddr_in6(); six.sin6_family = sa_family_t(AF_INET6); six.sin6_port = in_port_t(port).bigEndian; six.sin6_addr = in6addr_loopback
        return withUnsafePointer(to: &four) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { answers(AF_INET, $0, MemoryLayout<sockaddr_in>.size) } }
            || withUnsafePointer(to: &six) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { answers(AF_INET6, $0, MemoryLayout<sockaddr_in6>.size) } }
    }

    // Our own Android, if it is running. The emulator writes its ports and its secret token to a file only this user can read.
    // Other apps' Androids have files there too, so the folder must be ours.
    private func running() -> (port: Int, controlPort: Int, token: String)? {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/TemporaryItems/avd/running")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "ini" {
            guard let pid = Int32(file.deletingPathExtension().lastPathComponent.dropFirst(4)), kill(pid, 0) == 0,
                  let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let lines = text.split(separator: "\n")
            func value(_ name: String) -> String? { lines.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) } }
            guard value("avd.dir") == root.path + "/.android/avd/octo.avd", let port = value("port.serial").flatMap({ Int($0) }),
                  let control = value("grpc.port").flatMap({ Int($0) }), let token = value("grpc.token") else { continue }
            return (port, control, token)
        }
        return nil
    }

    // The pixel Android really has at a place on the 1600x900 map.
    static func pixel(_ x: Int, _ y: Int) -> (x: Int, y: Int) {
        ((2 * x + 1) * real.width / (2 * screen.width), (2 * y + 1) * real.height / (2 * screen.height)) // from middle to middle
    }

    func touch(_ fingers: [Finger]) {
        guard let grpc, !fingers.isEmpty else { return }
        var event = Message()
        for f in fingers {
            var t = Message()
            let at = Self.pixel(min(max(f.x, 0), Self.screen.width - 1), min(max(f.y, 0), Self.screen.height - 1))
            t.int(1, at.x); t.int(2, at.y)
            t.int(3, f.id); t.int(4, f.down ? 512 : 0); t.int(7, 1)
            event.message(1, t)
        }
        var wrapper = Message(); wrapper.message(2, event)
        grpc.send(input, wrapper)
    }

    // Lets Android hear the Mac's microphone, or only silence. Android still asks before an app may listen.
    func microphone(_ on: Bool) {
        guard let grpc else { return }
        var state = Message(); state.int(1, on ? 1 : 0)
        grpc.send(grpc.open("setMicrophoneState"), state, last: true)
    }

    // Hands over Android's sound, as 48000 samples a second, left and right, 16 bits each. It is heard as usual meanwhile.
    private var hearing: UInt32?
    func listen(_ heard: ((_ samples: Data, _ madeAtMicroseconds: UInt64) -> Void)?) {
        guard let grpc else { return }
        if let hearing { grpc.cancel(hearing) }; hearing = nil
        guard let heard else { return }
        var format = Message(); format.int(1, 48000); format.int(2, 1); format.int(3, 1)
        let stream = grpc.open("streamAudio") { reply in let packet = Fields(reply); if let samples = packet.blobs[3], let at = packet.ints[2] { heard(samples, at) } }
        grpc.send(stream, format, last: true); hearing = stream
    }

    func type(_ text: String) { sendKey { $0.text(5, text) } }
    func press(_ key: String) { sendKey { $0.int(2, 2); $0.text(4, key) } }
    private func sendKey(_ fill: (inout Message) -> Void) {
        guard let grpc else { return }
        var key = Message(); fill(&key)
        var wrapper = Message(); wrapper.message(1, key)
        grpc.send(input, wrapper)
    }

    // Tells which app is in front, now and whenever it changes. Android's own event log reports it, so there is nothing to keep asking.
    private var watcher: Process?
    func watchApps(_ changed: @escaping (String) -> Void) {
        func name(_ text: Substring) -> String? { text.firstMatch(of: #/([A-Za-z]\w*(?:\.\w+)+)\/[\w.$]+/#).map { String($0.1) } }
        if let now = adb("shell", "dumpsys activity activities | grep -m1 topResumedActivity").flatMap({ name($0[...]) }) { changed(now) }
        let p = Process(), pipe = Pipe()
        p.executableURL = root.appending(path: ".sdk/platform-tools/adb")
        p.arguments = ["-s", "emulator-\(port)", "logcat", "-b", "events", "-v", "raw", "-T", "1", "-s", "wm_set_resumed_activity:I"]
        p.environment = environment; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        var rest = ""
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            rest += String(decoding: data, as: UTF8.self)
            let lines = rest.split(separator: "\n", omittingEmptySubsequences: false); rest = String(lines.last ?? "")
            if let app = lines.dropLast().compactMap(name).last { changed(app) }
        }
        if (try? p.run()) != nil { watcher = p }
    }

    // Saves Android's files and shuts it down, if we started it.
    func stop() {
        if watcher?.isRunning == true { watcher?.terminate() }
        guard let p = process, p.isRunning else { grpc?.close(); return }
        adb("shell", "sync")
        if adb("emu", "kill", seconds: 15) == nil { p.terminate() }
        for _ in 0..<60 where p.isRunning { Thread.sleep(forTimeInterval: 0.5) }
    }
}
