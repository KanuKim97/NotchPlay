import Foundation
@main struct Tests {
    static func main() {
        let id = "M7lc1UVf-VE"
        for (raw,start) in [("youtu.be/\(id)?t=1m20s",80),("https://www.youtube.com/watch?v=\(id)&t=35",35),("youtube.com/embed/\(id)?start=12",12),("https://m.youtube.com/shorts/\(id)",0),("youtube.com/live/\(id)",0)] {
            let link = YouTubeLink(raw)
            precondition(link?.id == id && link?.start == start)
        }
        for raw in ["https://youtube.com.example.org/watch?v=\(id)","youtu.be/123","https://youtube.com@bad.org/watch?v=\(id)","file:///example","https://youtube.com/watch?v=abcdefghij%27"] {
            precondition(YouTubeLink(raw) == nil)
        }
        print("10 link checks passed")
    }
}
