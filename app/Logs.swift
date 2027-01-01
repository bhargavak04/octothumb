import Foundation

// The log files in Octothumb's folder. Each start gets new ones, and the last few are kept.
struct Logs {
    let folder: URL
    static let kept = 10

    // Makes an empty "name.log". The one from last time is renamed to when it was started, like "name 2027-01-01 20.37.04.log".
    func fresh(_ name: String) -> FileHandle? {
        let files = FileManager.default, log = folder.appending(path: name + ".log")
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        if let about = try? files.attributesOfItem(atPath: log.path), (about[.size] as? Int ?? 0) > 0, let made = about[.creationDate] as? Date {
            let old = folder.appending(path: "\(name) \(Self.stamp(made)).log")
            try? files.removeItem(at: old); try? files.moveItem(at: log, to: old)
        }
        for old in older(name).dropFirst(Self.kept) { try? files.removeItem(at: old) }
        try? files.removeItem(at: log) // so the new file gets its own date
        files.createFile(atPath: log.path, contents: nil)
        return try? FileHandle(forWritingTo: log)
    }

    // Logs from earlier starts, newest first.
    func older(_ name: String) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.wholeMatch(of: #/(\w+) \d{4}-\d\d-\d\d \d\d\.\d\d\.\d\d\.log/#)?.1 == name[...] }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func stamp(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f.string(from: date)
    }

    // One text file to send when something goes wrong: this start and the two before it.
    func report(about: [String]) -> String {
        var text = "Octothumb report\n" + about.joined(separator: "\n") + "\n"
        for name in ["app", "emulator"] {
            for file in [folder.appending(path: name + ".log")] + older(name).prefix(2) {
                guard let data = try? Data(contentsOf: file) else { continue }
                let most = 300_000 // the end matters most
                text += "\n===== \(file.lastPathComponent)\(data.count > most ? " (the end of it)" : "") =====\n" + String(decoding: data.suffix(most), as: UTF8.self)
            }
        }
        return Self.clean(text)
    }

    // Takes out what could tell who the player is, and keys that open a connection to Android.
    static func clean(_ text: String, home: String = NSHomeDirectory(), user: String = NSUserName(), person: String = NSFullUserName(), mac: String = ProcessInfo.processInfo.hostName) -> String {
        var t = text.split(separator: "\n", omittingEmptySubsequences: false).filter { line in !["pubkey", "public key", "private key", "token=", "QAAAA"].contains { line.localizedCaseInsensitiveContains($0) } }.joined(separator: "\n")
        t = t.replacingOccurrences(of: home, with: "~")
        for name in [mac, mac.replacingOccurrences(of: ".local", with: ""), person, user] where name.count > 2 { t = t.replacingOccurrences(of: name, with: "(removed)", options: .caseInsensitive) }
        return t
    }
}
