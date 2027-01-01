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
exit(failures == 0 ? 0 : 1)
