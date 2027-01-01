// Checks the first-time download with a small pretend file and a server that hangs up half way.  Run: scripts/test.sh
import Foundation
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { failures += 1 } }
let a = CommandLine.arguments, server = URL(string: a[1])!, folder = URL(filePath: a[2]), size = Int64(a[3])!, hash = a[4]
func part(_ hash: String) -> Home.Part { .init(name: "Thing", path: "thing.zip", proof: ".sdk/a b/thing/file", into: ".sdk/a b/thing", sha256: hash, bytes: size) }
func run(_ home: Home, _ source: URL = server) -> Setup {
    let s = Setup(home: home, source: source); s.start(); let end = Date().addingTimeInterval(20)
    while Date() < end { if s.step == .done { break }; if case .failed = s.step { break }; RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    return s
}
let good = Home(folder: folder.appending(path: "My Home"), parts: [part(hash)])
check(good.missing.count == 1, "a new player has nothing yet")
var s = run(good); check(s.step == .done && good.missing.isEmpty, "the download goes on after the connection breaks (\(s.step))")
check((try? FileManager.default.attributesOfItem(atPath: good.folder.path + "/.sdk/a b/thing/file")[.size] as? Int) == 3_000_000, "and is unpacked whole")
check(!FileManager.default.fileExists(atPath: good.folder.path + "/.downloads"), "the zip is cleaned up")
let bad = Home(folder: folder.appending(path: "bad"), parts: [part(String(repeating: "0", count: 64))])
s = run(bad); if case .failed(let why) = s.step { check(why.contains("damaged") && !bad.missing.isEmpty, "a changed file is refused") } else { check(false, "a changed file is refused") }
s = run(Home(folder: folder.appending(path: "gone"), parts: [part(hash)]), server.appending(path: "missing")); if case .failed(let why) = s.step { check(why.contains("404"), "a missing file is reported") } else { check(false, "a missing file is reported") }
try! good.prepare(memory: 8 << 30); let ini = good.folder.path + "/.android/avd/octo.avd/config.ini", first = try! String(contentsOfFile: ini, encoding: .utf8)
check(first.contains("hw.ramSize=3072"), "an 8 GB Mac gives Android less memory")
try! good.prepare(memory: 16 << 30); check(try! String(contentsOfFile: ini, encoding: .utf8) == first, "a phone that exists is never changed")
let moved = Home(folder: folder.appending(path: "moved")); try! FileManager.default.moveItem(at: good.folder, to: moved.folder); try! moved.prepare()
check(try! String(contentsOfFile: moved.folder.path + "/.android/avd/octo.ini", encoding: .utf8).contains("/moved/.android/avd/octo.avd"), "after moving the folder, Android knows the new place")
exit(failures == 0 ? 0 : 1)
