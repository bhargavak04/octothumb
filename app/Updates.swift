import Foundation

// Asks GitHub for the newest version's number. Nothing about the player or the Mac is sent, and nothing is downloaded.
enum Updates {
    static let page = URL(string: "https://github.com/bhargavak04/octothumb/releases/latest")!
    static let question = URL(string: "https://api.github.com/repos/bhargavak04/octothumb/releases/latest")!
    static var mine: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    enum Answer: Equatable { case newer(String), latest, unknown }

    static func read(_ data: Data, mine: String) -> Answer {
        guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = reply["tag_name"] as? String,
              let number = tag.wholeMatch(of: #/v?(\d+(?:\.\d+){0,3})/#)?.1 else { return .unknown }
        return String(number).compare(mine, options: .numeric) == .orderedDescending ? .newer(String(number)) : .latest
    }

    static func check(_ from: URL = question, mine: String = mine, _ done: @escaping (Answer) -> Void) {
        var request = URLRequest(url: from, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Octothumb", forHTTPHeaderField: "User-Agent")
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, reply, _ in
            let good = (reply as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async { done(good ? read(data ?? Data(), mine: mine) : .unknown) }
        }.resume()
    }
}
