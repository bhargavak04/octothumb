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
try! first.replacingOccurrences(of: "hw.audioInput=yes", with: "hw.audioInput=no").write(toFile: ini, atomically: true, encoding: .utf8); try! good.prepare(memory: 16 << 30)
check(try! String(contentsOfFile: ini, encoding: .utf8) == first, "apart from getting a microphone if it had none")
try! good.prepare(memory: 16 << 30, height: 1080); let big = try! String(contentsOfFile: ini, encoding: .utf8)
check(big.contains("hw.lcd.width=1920\nhw.lcd.height=1080\nhw.lcd.density=320\n") && big.contains("hw.ramSize=3072"), "a new resolution changes only the screen")
try! good.prepare(memory: 16 << 30); check(try! String(contentsOfFile: ini, encoding: .utf8) == first, "and it can go back")
let moved = Home(folder: folder.appending(path: "moved")); try! FileManager.default.moveItem(at: good.folder, to: moved.folder); try! moved.prepare()
check(try! String(contentsOfFile: moved.folder.path + "/.android/avd/octo.ini", encoding: .utf8).contains("/moved/.android/avd/octo.avd"), "after moving the folder, Android knows the new place")
check(Home.memoryChoices(8 << 30) == [2048, 3072, 4096] && Home.memoryChoices(16 << 30).last == 8192, "Android can get at most half the Mac's memory")
check(Home.memoryChoices(8 << 30).contains(Home.usualMemory(8 << 30)) && Home.memoryChoices(16 << 30).contains(Home.usualMemory(16 << 30)), "the automatic amount is one of the choices")
// Another app listening on a port must be noticed, on both kinds of address.
func listen(_ six: Bool) -> (Int32, Int) {
    let s = socket(six ? AF_INET6 : AF_INET, SOCK_STREAM, 0); var a = sockaddr_in6(), n = socklen_t(six ? MemoryLayout<sockaddr_in6>.size : MemoryLayout<sockaddr_in>.size)
    withUnsafeMutablePointer(to: &a) { p in
        if six { p.pointee.sin6_family = sa_family_t(AF_INET6); p.pointee.sin6_addr = in6addr_loopback }
        else { p.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_family = sa_family_t(AF_INET); $0.pointee.sin_addr.s_addr = inet_addr("127.0.0.1") } }
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(s, $0, n); _ = Darwin.listen(s, 4); getsockname(s, $0, &n) }
    }
    return (s, Int(in_port_t(bigEndian: a.sin6_port))) // the port is at the same place in both kinds
}
for six in [false, true] {
    let (s, port) = listen(six); check(port > 0 && Emulator.taken(port), "a port another app uses is noticed (IPv\(six ? 6 : 4))")
    close(s); check(!Emulator.taken(port), "and is free again afterwards")
}
// Logs: each start keeps the earlier ones, up to a limit, and a report hides who the player is.
let logs = Logs(folder: folder.appending(path: "logs"))
try! FileManager.default.createDirectory(at: logs.folder, withIntermediateDirectories: true)
for day in 10...24 { try! "day \(day)".write(to: logs.folder.appending(path: "app 2026-01-\(day) 10.00.00.log"), atomically: true, encoding: .utf8) }
try! "mine".write(to: logs.folder.appending(path: "app notes.log"), atomically: true, encoding: .utf8)
logs.fresh("app")!.write(Data("first start".utf8)); logs.fresh("app")!.write(Data("second start".utf8))
check(logs.older("app").count == Logs.kept, "the last \(Logs.kept) logs are kept")
check((try? String(contentsOf: logs.older("app")[0], encoding: .utf8)) == "first start", "the log from last time is still there")
check(FileManager.default.fileExists(atPath: logs.folder.path + "/app notes.log"), "other files are left alone")
try! "INFO path \(NSHomeDirectory())/x\nandroidboot.qemu.adb.pubkey=QAAA\nSending adb public key [QAAAAB me@mac]\ngrpc.token=abc\nlast line".write(to: logs.folder.appending(path: "emulator.log"), atomically: true, encoding: .utf8)
let report = logs.report(about: ["Octothumb 9"])
check(report.contains("second start") && report.contains("first start") && report.contains("last line") && report.contains("Octothumb 9"), "a report has the last starts")
check(!report.contains(NSHomeDirectory()) && !report.contains(NSUserName()) && !report.contains("QAAA") && !report.contains("abc"), "but no name, folder or key")
check(Logs.clean("Sam Lee on Sams-Mac.local, sams-mac", home: "/Users/sam", user: "samlee", person: "Sam Lee", mac: "Sams-Mac.local") == "(removed) on (removed), (removed)", "and not the Mac's name")
// Updates
func answer(_ tag: String, _ mine: String) -> Updates.Answer { Updates.read(Data("{\"tag_name\":\"\(tag)\"}".utf8), mine: mine) }
check(answer("v0.3", "0.2") == .newer("0.3") && answer("v0.10", "0.9") == .newer("0.10") && answer("v1.0", "0.9") == .newer("1.0"), "a newer version is noticed")
check(answer("v0.2", "0.2") == .latest && answer("v0.1", "0.2") == .latest, "the same or an older one is not")
check(answer("nightly", "0.2") == .unknown && Updates.read(Data("oops".utf8), mine: "0.2") == .unknown, "a strange answer is ignored")
var got: Updates.Answer?; Updates.check(server.appending(path: "missing"), mine: "0.2") { got = $0 }
let until = Date().addingTimeInterval(10); while got == nil && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
check(got == .unknown, "no answer from GitHub does no harm")
exit(failures == 0 ? 0 : 1)
