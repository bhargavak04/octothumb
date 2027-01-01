import Foundation

struct Finger { var id: Int; var x: Int; var y: Int; var down: Bool }

// Starts and stops Android, and sends it touches and keys.
final class Emulator {
    static let screen = (width: 1600, height: 900)
    let root: URL
    private var process: Process?
    private var grpc: GRPC?
    private var input: UInt32 = 0
    private(set) var pixels: UnsafeMutableRawPointer?
    let byteCount = Emulator.screen.width * Emulator.screen.height * 4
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
        p.arguments = ["-s", "emulator-5554"] + arguments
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
        if adb("get-state") == nil {
            let log = root.appending(path: "logs/emulator.log")
            try? FileManager.default.createDirectory(at: root.appending(path: "logs"), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let p = Process()
            p.executableURL = root.appending(path: ".sdk/emulator/emulator")
            p.arguments = ["-avd", "octo", "-port", "5554", "-gpu", "host", "-no-metrics", "-no-snapshot",
                           "-no-window", "-grpc", "8554", "-grpc-use-token"]
            p.environment = environment
            if let out = try? FileHandle(forWritingTo: log) { p.standardOutput = out; p.standardError = out }
            do { try p.run() } catch { return "Could not start Android: \(error.localizedDescription)" }
            process = p
        }
        // Keep asking "have you finished starting?" until yes, a crash, or ten minutes.
        let startedAt = Date()
        while adb("shell", "getprop", "sys.boot_completed") != "1" {
            if let p = process, !p.isRunning { return "Android stopped while starting. See logs/emulator.log" }
            if Date().timeIntervalSince(startedAt) > 600 { return "Android did not start. Quit and open Octothumb again, and click Allow if macOS asks about the folder." }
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
        guard let token = accessToken() else { return "Android is running without Octothumb's control channel. Close it and try again." }
        guard let g = GRPC(port: 8554, token: token) else { return "Could not connect to Android." }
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
            guard size.ints[3] == UInt64(Emulator.screen.width), size.ints[4] == UInt64(Emulator.screen.height) else { return }
            self?.onFrame?(image.ints[6] ?? 0)
        }
        g.send(pictures, format, last: true)
        input = g.open("streamInputEvent")
        return nil
    }

    // The emulator writes its secret token to a file only this user can read.
    private func accessToken() -> String? {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/TemporaryItems/avd/running")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "ini" {
            guard let pid = Int32(file.deletingPathExtension().lastPathComponent.dropFirst(4)), kill(pid, 0) == 0,
                  let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let lines = text.split(separator: "\n")
            guard lines.contains("port.serial=5554"), lines.contains("grpc.port=8554") else { continue }
            if let line = lines.first(where: { $0.hasPrefix("grpc.token=") }) { return String(line.dropFirst(11)) }
        }
        return nil
    }

    func touch(_ fingers: [Finger]) {
        guard let grpc, !fingers.isEmpty else { return }
        var event = Message()
        for f in fingers {
            var t = Message()
            t.int(1, min(max(f.x, 0), Emulator.screen.width - 1)); t.int(2, min(max(f.y, 0), Emulator.screen.height - 1))
            t.int(3, f.id); t.int(4, f.down ? 512 : 0); t.int(7, 1)
            event.message(1, t)
        }
        var wrapper = Message(); wrapper.message(2, event)
        grpc.send(input, wrapper)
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
        p.arguments = ["-s", "emulator-5554", "logcat", "-b", "events", "-v", "raw", "-T", "1", "-s", "wm_set_resumed_activity:I"]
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
