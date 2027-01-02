import Foundation

// The folder that holds Android, the player's games and login, and their own keymaps.
struct Home {
    let folder: URL
    var parts = Home.google
    static let freeFire = "com.dts.freefiremax"

    // Normally in Application Support. Somebody who built Octothumb may have it in the project folder instead.
    static func find() -> Home {
        if let test = ProcessInfo.processInfo.environment["OCTOTHUMB_HOME"] { return Home(folder: URL(filePath: test)) }
        let normal = Home(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Octothumb"))
        if !normal.missing.isEmpty, let built = Bundle.main.object(forInfoDictionaryKey: "OctothumbFolder") as? String {
            let project = Home(folder: URL(filePath: built))
            if project.missing.isEmpty { return project }
        }
        return normal
    }

    // What Android needs from Google. The versions are fixed, because a newer emulator can change how we talk to it.
    struct Part {
        let name, path, proof, into, sha256: String, bytes: Int64 // proof: a file that is there once it is unpacked
    }
    static let google = [
        Part(name: "Android tools", path: "platform-tools_r37.0.3-darwin.zip", proof: ".sdk/platform-tools/adb", into: ".sdk/platform-tools",
             sha256: "df21339b9371fef9b19264404338dc686f59a88a1dce634b963da344909001d6", bytes: 16_597_626),
        Part(name: "Android Emulator", path: "emulator-darwin_aarch64-16970787.zip", proof: ".sdk/emulator/emulator", into: ".sdk/emulator",
             sha256: "9824ef77c4319fe123e6446d9a8b88e49c51eea458ef85986f7fc309499ee3ac", bytes: 420_629_851),
        Part(name: "Android 16 with Play Store", path: "sys-img/google_apis_playstore/arm64-v8a-36_r07.zip", proof: ".sdk/" + image + "/system.img", into: ".sdk/" + image,
             sha256: "ddb0feff5c23db9f42ceabd28f6542e8ffec639abf818bf6831a2658e6cf7905", bytes: 1_886_527_965),
    ]
    private static let image = "system-images/android-36/google_apis_playstore/arm64-v8a"
    var missing: [Part] { parts.filter { !FileManager.default.fileExists(atPath: folder.appending(path: $0.proof).path) } }

    // How much of the Mac's memory Android may use, in megabytes.
    static let macMemory = ProcessInfo.processInfo.physicalMemory
    static func usualMemory(_ mac: UInt64 = macMemory) -> Int { mac >= 15 << 30 ? 4096 : 3072 }
    // The choices for this Mac. Android and the game need about as much again outside this, so half the Mac's memory is the most.
    static func memoryChoices(_ mac: UInt64 = macMemory) -> [Int] { [2048, 3072, 4096, 6144, 8192, 12288, 16384].filter { UInt64($0) << 20 <= mac / 2 } }

    // Android's picture height. Widths follow: every size is 16 to 9.
    static let heights = [720, 900, 1080]

    // Describes the pretend phone. Safe to call every time: it never changes a phone that is already there,
    // apart from its resolution, giving it a microphone, and telling Android where the folder is now, in case it was moved.
    func prepare(memory: UInt64 = Home.macMemory, height: Int = Emulator.screen.height) throws {
        // The density stays the same. When it changes, Google Play fetches its own apps again in other sizes and prepares them during the game.
        let screen = ["hw.lcd.width": height * 16 / 9, "hw.lcd.height": height, "hw.lcd.density": 320]
        let files = FileManager.default, avd = folder.appending(path: ".android/avd"), phone = avd.appending(path: "octo.avd")
        try files.createDirectory(at: phone, withIntermediateDirectories: true)
        try files.createDirectory(at: folder.appending(path: "logs"), withIntermediateDirectories: true)
        let place = "avd.ini.encoding=UTF-8\npath=\(phone.path)\npath.rel=avd/octo.avd\ntarget=android-36\n", ini = avd.appending(path: "octo.ini")
        if (try? String(contentsOf: ini, encoding: .utf8)) != place { try place.write(to: ini, atomically: true, encoding: .utf8) }
        let config = phone.appending(path: "config.ini")
        if let now = try? String(contentsOf: config, encoding: .utf8) {
            // Phones from before 0.4 had no microphone at all.
            let better = now.replacingOccurrences(of: "hw.audioInput=no\n", with: "hw.audioInput=yes\n").components(separatedBy: "\n").map { line in
                let name = String(line.prefix { $0 != "=" }); return screen[name].map { "\(name)=\($0)" } ?? line
            }.joined(separator: "\n")
            if better != now { try better.write(to: config, atomically: true, encoding: .utf8) }
            return
        }
        try """
        AvdId=octo
        avd.ini.displayname=Octothumb
        avd.ini.encoding=UTF-8
        PlayStore.enabled=true
        abi.type=arm64-v8a
        hw.cpu.arch=arm64
        hw.cpu.ncore=4
        hw.ramSize=\(Self.usualMemory(memory))
        vm.heapSize=512
        disk.dataPartition.size=32G
        hw.gpu.enabled=yes
        hw.gpu.mode=host
        hw.lcd.width=\(height * 16 / 9)
        hw.lcd.height=\(height)
        hw.lcd.density=320
        hw.lcd.vsync=60
        hw.keyboard=yes
        hw.mainKeys=no
        hw.audioOutput=yes
        hw.audioInput=yes
        hw.camera.back=none
        hw.camera.front=none
        hw.sdCard=no
        hw.initialOrientation=landscape
        hw.sensors.orientation=yes
        hw.accelerometer=yes
        fastboot.forceColdBoot=no
        image.sysdir.1=\(Self.image)/
        tag.id=google_apis_playstore
        tag.display=Google Play
        showDeviceFrame=no

        """.write(to: config, atomically: true, encoding: .utf8)
    }
}
