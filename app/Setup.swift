import SwiftUI
import CryptoKit

// Gets Android from Google the first time: download, check, unpack. Stopping is safe at any point,
// and the next try goes on where this one ended.
final class Setup: NSObject, ObservableObject, URLSessionDataDelegate {
    enum Step: Equatable { case ask, downloading, unpacking, failed(String), done }
    @Published private(set) var step = Step.ask
    @Published private(set) var got: Int64 = 0
    @Published private(set) var total: Int64 = 0
    @Published private(set) var perSecond = 0.0
    @Published private(set) var doing = ""
    static let terms = URL(string: "https://developer.android.com/studio/terms")!
    static let space: Int64 = 20 << 30
    let home: Home, source: URL
    var onDone: (() -> Void)?

    init(home: Home, source: URL = URL(string: "https://dl.google.com/android/repository/")!) {
        self.home = home; self.source = source
        super.init()
        total = home.missing.reduce(0) { $0 + $1.bytes }
    }

    private var downloads: URL { home.folder.appending(path: ".downloads") }
    private func zip(_ p: Home.Part) -> URL { downloads.appending(path: (p.path as NSString).lastPathComponent) }
    private static func size(_ url: URL) -> Int64 { ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int64) ?? 0 }

    func start() {
        guard step != .downloading, step != .unpacking else { return }
        do {
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
            let free = try home.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? .max
            if free < Self.space { step = .failed("Android and a game need about 20 GB, and this Mac has \(free >> 30) GB free. Make some room and try again."); return }
        } catch { step = .failed(error.localizedDescription); return }
        step = .downloading; tries = 0; finished = 0
        todo = home.missing; total = todo.reduce(0) { $0 + $1.bytes }
        next()
    }
    func stop() { task?.cancel(); task = nil; try? file?.close(); file = nil }

    // MARK: one file after another. Everything here runs on the main thread, except checking and unpacking.

    private var todo: [Home.Part] = [], finished: Int64 = 0, tries = 0
    private var task: URLSessionDataTask?, file: FileHandle?, refused: String?
    private var speedAt = Date(), speedFrom: Int64 = 0
    private lazy var session = URLSession(configuration: { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 30; c.waitsForConnectivity = false; return c }(), delegate: self, delegateQueue: .main)

    private func next() {
        guard let part = todo.first else { try? FileManager.default.removeItem(at: downloads); step = .done; onDone?(); return }
        step = .downloading; doing = part.name; refused = nil
        let to = zip(part), have = Self.size(to)
        got = finished + have; speedAt = Date(); speedFrom = got
        if have >= part.bytes { check(part); return }
        if !FileManager.default.fileExists(atPath: to.path) { FileManager.default.createFile(atPath: to.path, contents: nil) }
        do { file = try FileHandle(forWritingTo: to); try file!.seekToEnd() } catch { step = .failed(error.localizedDescription); return }
        var request = URLRequest(url: source.appending(path: part.path))
        if have > 0 { request.setValue("bytes=\(have)-", forHTTPHeaderField: "Range") }
        task = session.dataTask(with: request); task!.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard dataTask === task else { completionHandler(.cancel); return }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200 { try? file?.truncate(atOffset: 0); got = finished; speedFrom = got } // it sends the whole file again
        else if code != 206 { refused = "Google's server answered with error \(code)."; completionHandler(.cancel); return }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask === task, let part = todo.first else { return }
        do { try file?.write(contentsOf: data) } catch { refused = "Could not save the download: \(error.localizedDescription)"; dataTask.cancel(); return }
        got += Int64(data.count); tries = 0
        if got - finished > part.bytes { refused = "The download was larger than expected."; dataTask.cancel(); return }
        let time = Date().timeIntervalSince(speedAt)
        if time > 1 { perSecond = Double(got - speedFrom) / time; speedAt = Date(); speedFrom = got }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task === self.task, let part = todo.first else { return }
        try? file?.close(); file = nil; self.task = nil
        if let refused { if Self.size(zip(part)) > part.bytes { try? FileManager.default.removeItem(at: zip(part)) }; step = .failed(refused); return }
        if Self.size(zip(part)) == part.bytes { check(part); return }
        tries += 1
        guard tries <= 5 else { step = .failed("The download stopped: \(error?.localizedDescription ?? "the connection closed"). Nothing is lost. Check your internet and try again."); return }
        doing = "Reconnecting"
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(tries) * 2) { [weak self] in if self?.step == .downloading { self?.next() } }
    }

    private func check(_ part: Home.Part) {
        step = .unpacking; doing = part.name
        let from = zip(part), home = home.folder
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = Self.unpack(part, from, home)
            DispatchQueue.main.async {
                if let problem { self.step = .failed(problem); return }
                try? FileManager.default.removeItem(at: from)
                self.finished += part.bytes; self.todo.removeFirst(); self.next()
            }
        }
    }

    // Returns what went wrong, or nil. The files only get their final place once all of them are unpacked.
    static func unpack(_ part: Home.Part, _ zip: URL, _ home: URL) -> String? {
        let files = FileManager.default, target = home.appending(path: part.into), temporary = home.appending(path: ".downloads/unpacked")
        do {
            var hash = SHA256(); let f = try FileHandle(forReadingFrom: zip); defer { try? f.close() }
            while try autoreleasepool(invoking: { guard let d = try f.read(upToCount: 4 << 20), !d.isEmpty else { return false }; hash.update(data: d); return true }) {}
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == part.sha256 else {
                try files.removeItem(at: zip); return "\(part.name) arrived damaged, so it was thrown away. Try again."
            }
            try? files.removeItem(at: temporary); try files.createDirectory(at: temporary, withIntermediateDirectories: true)
            let p = Process(); p.executableURL = URL(filePath: "/usr/bin/ditto"); p.arguments = ["-x", "-k", zip.path, temporary.path]
            try p.run(); p.waitUntilExit()
            let inside = try files.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil).filter { $0.lastPathComponent == target.lastPathComponent }
            guard p.terminationStatus == 0, let folder = inside.first else { return "\(part.name) could not be unpacked. Is the disk full?" }
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? files.removeItem(at: target) // only ever a half-finished one: a whole one isn't downloaded again
            try files.moveItem(at: folder, to: target); try? files.removeItem(at: temporary)
            return nil
        } catch { return "\(part.name) could not be unpacked: \(error.localizedDescription)" }
    }
}

// The first screen a new player sees.
struct SetupView: View {
    @ObservedObject var setup: Setup
    @State private var agreed = false
    private func gb(_ b: Int64) -> String { String(format: "%.2f GB", Double(b) / 1e9) }

    var body: some View {
        VStack(spacing: 18) {
            if let image = Bundle.main.image(forResource: "octothumb") { Image(nsImage: image).resizable().frame(width: 130, height: 130) }
            switch setup.step {
            case .ask:
                Text("Let's set up Android").font(.title.bold())
                Text("Octothumb downloads Android from Google, \(gb(setup.total)) in all. It happens once.\nWith a game it needs about 20 GB of space.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Android comes with Google's own terms. They say it is meant for developing apps, so read them and decide for yourself.").font(.callout)
                    Link("Read Google's terms", destination: Setup.terms)
                    Toggle("I have read Google's terms and accept them", isOn: $agreed)
                }.padding(14).frame(width: 440, alignment: .leading).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                Button("Download Android") { setup.start() }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!agreed)
            case .downloading, .done:
                Text("Downloading Android").font(.title.bold())
                ProgressView(value: Double(min(setup.got, setup.total)), total: Double(max(setup.total, 1))).frame(width: 440)
                Text("\(gb(setup.got)) of \(gb(setup.total))\(left)").monospacedDigit()
                Text(setup.doing).font(.callout).foregroundStyle(.secondary)
                Text("You can quit and come back later. It goes on where it stopped.").font(.callout).foregroundStyle(.secondary)
            case .unpacking:
                Text("Downloading Android").font(.title.bold())
                ProgressView().controlSize(.small)
                Text("Checking and unpacking \(setup.doing)…")
            case .failed(let why):
                Text("That didn't work").font(.title.bold())
                Text(why).multilineTextAlignment(.center).frame(width: 440)
                Button("Try Again") { setup.start() }.buttonStyle(.borderedProminent).controlSize(.large)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black).environment(\.colorScheme, .dark)
    }
    private var left: String {
        guard setup.perSecond > 1000 else { return "" }
        let s = Double(setup.total - setup.got) / setup.perSecond
        return s > 90 ? ", about \(Int((s / 60).rounded())) minutes left" : ", less than 2 minutes left"
    }
}
