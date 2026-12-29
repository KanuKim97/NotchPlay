import Foundation

struct YouTubeLink: Equatable {
    let id: String
    let start: Int
    init?(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: text.contains("://") ? text : "https://" + text),
              ["http","https"].contains(url.scheme?.lowercased()), let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let path = url.path.split(separator: "/").map(String.init)
        func query(_ key: String) -> String? { url.queryItems?.first { $0.name == key }?.value }
        let value: String?
        switch host {
        case "youtu.be": value = path.count == 1 ? path[0] : nil
        case "youtube.com","www.youtube.com","m.youtube.com","music.youtube.com","www.youtube-nocookie.com":
            if path == ["watch"] { value = query("v") }
            else if path.count == 2, ["embed","shorts","live"].contains(path[0]) { value = path[1] }
            else { return nil }
        default: return nil
        }
        guard let value, value.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil, value.utf8.count == 11 else { return nil }
        id = value
        let time = query("t") ?? query("start") ?? ""
        var seconds = 0, n = 0
        for c in time.prefix(16) {
            if let digit = c.wholeNumberValue { n = min(864000, n*10 + digit) }
            else if "hms".contains(c) { seconds += n * (c == "h" ? 3600 : c == "m" ? 60 : 1); n = 0 }
            else { break }
        }
        start = min(seconds+n,864000)
    }
}
