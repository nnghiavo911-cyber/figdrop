import Foundation

/// Một link Figma đã được đổi sang dạng mở thẳng trong app desktop.
struct FigmaLink: Equatable {
    let url: URL        // figma://design/KEY/Ten-file?node-id=1-2
    let name: String    // "Ten file"
    var kind = "Figma"
    var isWeb = false   // plugin, widget Community: mở trên trình duyệt
    var isCommunity: Bool { kind == "Community" }

    /// Nhận ra cùng một file dù link khác frame.
    var key: String { isCommunity ? url.absoluteString : url.pathComponents.dropFirst().first ?? url.absoluteString }
}

enum LinkResult: Equatable {
    case links([FigmaLink])
    case unsupported    // link Figma, nhưng là trang app desktop không mở được
    case none           // không có link Figma nào
}

enum LinkParser {
    static let fileKinds: Set<String> = [
        "design", "file", "board", "slides", "make", "proto", "buzz", "site", "deck", "spec",
    ]

    private static let labels = [
        "design": "Figma Design", "file": "Figma Design", "proto": "Figma Design", "board": "FigJam",
        "slides": "Figma Slides", "deck": "Figma Slides", "make": "Figma Make", "buzz": "Figma Buzz", "site": "Figma Sites",
    ]

    /// Các trang trung gian bọc link lại trước khi chuyển tiếp.
    private static let wrappers = [
        "larksuite.com", "larkoffice.com", "feishu.cn", "google.com", "slack-redir.net", "safelinks.protection.outlook.com",
        "l.facebook.com", "lm.facebook.com", "l.messenger.com", "l.instagram.com", "l.threads.com", "linkedin.com",
        "youtube.com", "statics.teams.cdn.office.net", "teams.microsoft.com", "urldefense.com", "out.reddit.com", "notion.so",
    ]

    private static func hosted(_ url: URL, by domain: String) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == domain || host.hasSuffix("." + domain)
    }

    /// Link vừa được bấm: file Figma mở được trong app desktop thì trả về, còn lại để trình duyệt lo.
    static func clicked(_ url: URL) -> FigmaLink? {
        if hosted(url, by: "figma.com") {
            if isCommunityPage(url.absoluteString) { return convert(url.absoluteString).flatMap { $0.isWeb ? nil : $0 } }
            return fileOnWeb(url.absoluteString)
        }
        let host = url.host?.lowercased() ?? ""
        guard !host.hasPrefix("accounts."), wrappers.contains(where: { hosted(url, by: $0) }),
              case .links(let links) = parse(url.absoluteString), let first = links.first,
              !first.isWeb, !url.absoluteString.lowercased().contains("figma.com%2fproto"),
              !url.absoluteString.lowercased().contains("figma.com/proto") else { return nil }
        return first
    }

    /// Địa chỉ đúng là một file Figma trên web. Bản chiếu prototype thì bỏ qua vì xem trên web mới đúng.
    static func fileOnWeb(_ text: String) -> FigmaLink? {
        guard let url = URL(string: text), hosted(url, by: "figma.com"),
              url.pathComponents.count > 2 || url.path.lowercased() == "/embed", url.pathComponents[1].lowercased() != "proto",
              let link = convert(text), !link.isCommunity else { return nil }
        return link
    }

    /// macOS đưa link bạn bấm cho app Figma trước, Figma gắn đuôi này rồi đẩy ra trình duyệt.
    static func bouncedByFigma(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .contains { $0.name == "desktop-link-click-timestamp" } == true
    }

    static func isCommunityPage(_ text: String) -> Bool {
        guard let url = URL(string: text), hosted(url, by: "figma.com") else { return false }
        return url.pathComponents.count > 2 && url.pathComponents[1].lowercased() == "community"
    }

    private static let pattern = try! NSRegularExpression(
        pattern: #"(?<![\w.\-])(?:(?:https?://)?(?:(?:www|embed)\.)?figma\.com/|figma://)[^\s"'<>()\[\]]+"#,
        options: [.caseInsensitive])

    static func parse(_ raw: String) -> LinkResult {
        let text = raw.replacingOccurrences(of: "&amp;", with: "&")
        var found = matches(in: text)
        // Link bị bọc trong trang chuyển hướng (Google, Outlook...)
        // Mở từng phần giữa các dấu & để tham số của trang bọc không dính vào link
        if found.isEmpty {
            found = text.split(separator: "&").flatMap { matches(in: $0.removingPercentEncoding ?? "") }
        }
        if found.isEmpty { return .none }

        var links: [FigmaLink] = []
        for item in found {
            if let link = convert(item), !links.contains(where: { $0.url == link.url }) {
                links.append(link)
            }
        }
        return links.isEmpty ? .unsupported : .links(links)
    }

    private static func matches(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return pattern.matches(in: text, options: [], range: range).compactMap {
            guard let r = Range($0.range, in: text) else { return nil }
            return String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!"))
        }
    }

    private static func convert(_ string: String) -> FigmaLink? {
        // Link nhúng (Notion, Jira...): link thật nằm trong tham số url
        if string.lowercased().contains("figma.com/embed?"), let inner = URLComponents(string: string)?.queryItems?.first(where: { $0.name == "url" })?.value,
           !inner.lowercased().contains("figma.com/embed") {
            return convert(inner)
        }
        // urldefense bọc link giữa hai dấu __
        let string = string.components(separatedBy: "__;")[0]
        // Bỏ phần đầu để link web và link figma:// đi chung một đường
        var rest = string
        if let r = rest.range(of: "figma.com/", options: .caseInsensitive) {
            rest = String(rest[r.upperBound...])
        } else if let r = rest.range(of: "figma://", options: .caseInsensitive) {
            rest = String(rest[r.upperBound...])
        }
        guard let parts = URLComponents(string: "https://www.figma.com/" + rest) else { return nil }
        var path = parts.percentEncodedPath.split(separator: "/").map(String.init)
        guard path.count >= 2 else { return nil }
        if path[0].lowercased() == "community", path.count >= 3, let url = parts.url {
            let name = title(path.count > 3 ? path[3] : "", "Trang Community")
            // App desktop mở thẳng được trang của file Community, tạo bản sao ngay trong app
            if path[1].lowercased() == "file", let inApp = URL(string: "figma://" + path.joined(separator: "/")) {
                return FigmaLink(url: inApp, name: name, kind: "Community")
            }
            return FigmaLink(url: url, name: name, kind: "Community", isWeb: true)
        }
        let kind = path[0].lowercased()
        guard fileKinds.contains(kind) else { return nil }

        // Bỏ tham số theo dõi mà Figma desktop gắn vào khi copy link
        var query = (parts.percentEncodedQueryItems ?? []).filter { !$0.name.hasPrefix("desktop-") && $0.name != "embed-host" && $0.name != "embed_host" }

        // App desktop không mở link prototype: mở file gốc, đúng frame đó
        if path[0].lowercased() == "proto" {
            path[0] = "design"
            query = query.filter { $0.name == "node-id" }
        }

        var result = "figma://" + path.joined(separator: "/")
        if !query.isEmpty {
            result += "?" + query.map { $0.name + ($0.value.map { "=" + $0 } ?? "") }.joined(separator: "&")
        }
        guard let url = URL(string: result) else { return nil }

        let slug = path.count > 2 ? path[path.count - 1] : ""
        return FigmaLink(url: url, name: title(slug, "File Figma"), kind: labels[kind] ?? "Figma")
    }

    private static func title(_ slug: String, _ fallback: String) -> String {
        let name = (slug.removingPercentEncoding ?? slug)
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").joined(separator: " ")
        return name.isEmpty ? fallback : name
    }
}

/// Theo dõi tab trình duyệt. Vừa xem trang Community rồi hiện ra một bản sao "(Community)" mới
/// nghĩa là bạn vừa bấm Open in Figma: nhảy thẳng vào app. File khác thì hỏi.
struct TabWatch {
    enum Step: Equatable { case nothing, ask(FigmaLink), jump(FigmaLink) }
    private var current = ""
    private var communityAt: Date?
    private var waiting: (key: String, since: Date)?
    private var seen: [String: Date] = [:]

    mutating func step(_ text: String?, now: Date = Date()) -> Step {
        guard let text = text, let link = LinkParser.fileOnWeb(text) else {
            current = ""
            if let text = text, LinkParser.isCommunityPage(text) { communityAt = now }
            return .nothing
        }
        guard link.key != current else { return .nothing }
        let fromCommunity = seen[link.key] == nil && communityAt.map { now.timeIntervalSince($0) < 120 } == true
        if fromCommunity {
            let path = link.url.path.split(separator: "/")
            if path.count < 2 {
                // Tab vừa mở, địa chỉ chưa có tên file: đợi thêm chút
                if waiting?.key != link.key { waiting = (link.key, now) }
                if let since = waiting?.since, now.timeIntervalSince(since) < 5 { return .nothing }
            } else if path[path.count - 1].lowercased().contains("community") || link.url.query?.contains("is-community-duplicate=1") == true {
                mark(link, now)
                communityAt = nil
                return .jump(link)
            }
        }
        let before = seen[link.key]
        mark(link, now)
        if let before = before, now.timeIntervalSince(before) < 300 { return .nothing }
        return .ask(link)
    }

    private mutating func mark(_ link: FigmaLink, _ now: Date) {
        current = link.key
        seen[link.key] = now
        waiting = nil
    }

    /// Đã mở bằng cách khác: không hỏi lại.
    mutating func skip(_ link: FigmaLink, now: Date = Date()) { seen[link.key] = now }
    /// Lúc đó giọt kính đang bận: lần nhìn sau hỏi lại.
    mutating func retry(_ link: FigmaLink) { seen[link.key] = nil; current = "" }
    mutating func forgetTab() { current = "" }

    static func selfTest() -> Bool {
        let page = "https://www.figma.com/community/file/1/icons", t = Date()
        func run(_ steps: [(Double, String)]) -> [String] {
            var watch = TabWatch()
            return steps.map {
                switch watch.step($0.1, now: t.addingTimeInterval($0.0)) {
                case .nothing: return "-"
                case .ask: return "hỏi"
                case .jump: return "nhảy"
                }
            }
        }
        let copy = "https://www.figma.com/design/K/Icons--Community-?node-id=0-1", own = "https://www.figma.com/design/M/App"
        let ok = run([(0, page), (1, copy), (2, copy)]) == ["-", "nhảy", "-"]
            && run([(0, page), (1, "https://www.figma.com/design/K"), (2, copy)]) == ["-", "-", "nhảy"]
            && run([(0, page), (1, own)]) == ["-", "hỏi"]
            && run([(0, copy), (1, page), (2, copy)]) == ["hỏi", "-", "-"]
            && run([(0, page), (200, copy)]) == ["-", "hỏi"]
            && run([(0, own), (1, page), (2, own), (400, page), (401, own)]) == ["hỏi", "-", "-", "-", "hỏi"]
        print(ok ? "Kiểm tra bản sao Community: đạt" : "Kiểm tra bản sao Community: có lỗi")
        return ok
    }
}

/// Chạy bằng `FigDrop --test`, trình cài đặt gọi trước khi cài.
func runLinkTests() -> Bool {
    let cases: [(String, [String]?)] = [
        ("https://www.figma.com/design/AbC123/My-File?node-id=1-2&t=xyz", ["figma://design/AbC123/My-File?node-id=1-2&t=xyz"]),
        ("figma.com/file/K/Old", ["figma://file/K/Old"]),
        ("Xem giúp mình: https://www.figma.com/board/K/Jam. Cảm ơn", ["figma://board/K/Jam"]),
        ("https://figma.com/proto/K/App?page-id=0%3A1&node-id=96-22&scaling=min-zoom", ["figma://design/K/App?node-id=96-22"]),
        ("https://www.figma.com/design/K/A?node-id=1-2&desktop-ul-exp-bucket=3", ["figma://design/K/A?node-id=1-2"]),
        ("https://www.figma.com/design/K/branch/B/Name?node-id=3-4", ["figma://design/K/branch/B/Name?node-id=3-4"]),
        ("https://www.google.com/url?q=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FDoc", ["figma://design/K/Doc"]),
        ("<a href=\"https://www.figma.com/design/K/A?node-id=1-2&amp;m=dev\">x</a>", ["figma://design/K/A?node-id=1-2&m=dev"]),
        ("figma://design/K/A?node-id=1-2", ["figma://design/K/A?node-id=1-2"]),
        ("https://www.figma.com/design/K/%E1%BB%A8ng-d%E1%BB%A5ng", ["figma://design/K/%E1%BB%A8ng-d%E1%BB%A5ng"]),
        ("https://www.figma.com/design/A/1\nhttps://www.figma.com/design/B/2\nhttps://www.figma.com/design/A/1", ["figma://design/A/1", "figma://design/B/2"]),
        ("https://www.figma.com/community/file/123/activity-widget", ["figma://community/file/123/activity-widget"]),
        ("https://www.figma.com/community/plugin/5/tool", ["https://www.figma.com/community/plugin/5/tool"]),
        ("https://www.figma.com/files/team/1", []),
        ("https://evil-figma.com/design/K/A", nil),
        ("https://figma.com.evil.io/design/K/A", nil),
        ("https://dribbble.com/shots", nil),
    ]
    var ok = true
    for (input, expected) in cases {
        let want: LinkResult
        if let expected {
            want = expected.isEmpty ? .unsupported : .links(expected.map { FigmaLink(url: URL(string: $0)!, name: "") })
        } else {
            want = .none
        }
        var got = LinkParser.parse(input)
        if case .links(let l) = got { got = .links(l.map { FigmaLink(url: $0.url, name: "") }) }
        if got != want {
            ok = false
            print("SAI: \(input)\n  cần  \(want)\n  được \(got)")
        }
    }

    let clicks: [(String, String?)] = [
        ("https://www.figma.com/design/K/app_mau_ios?node-id=1-2", "figma://design/K/app_mau_ios?node-id=1-2"),
        ("https://www.figma.com/board/K/Jam", "figma://board/K/Jam"),
        ("https://www.figma.com/proto/K/App?node-id=1-2", nil),
        ("https://www.figma.com/community/file/1/a", "figma://community/file/1/a"),
        ("https://www.figma.com/community/plugin/5/tool", nil),
        ("https://security.larksuite.com/link/safety?target=https%3A%2F%2Fwww.figma.com%2Fcommunity%2Ffile%2F1%2Fa&lang=vi-VN&scene=messenger&logParams=%7B%22a%22%7D", "figma://community/file/1/a"),
        ("https://www.figma.com/design/K/A?node-id=1-2&desktop-link-click-timestamp=17", "figma://design/K/A?node-id=1-2"),
        ("https://www.figma.com/login?redirect=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA", nil),
        ("https://accounts.google.com/o?continue=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA", nil),
        ("https://security.larksuite.com/link/safety?target=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA%3Fnode-id%3D1-2", "figma://design/K/A?node-id=1-2"),
        ("https://www.google.com/url?q=https%3A%2F%2Fwww.figma.com%2Fproto%2FK%2FA", nil),
        ("https://blog.vidu.com/?u=https://www.figma.com/design/K/A", nil),
        ("https://notfigma.com/design/K/A", nil),
        ("https://l.messenger.com/l.php?u=https%3A%2F%2Fwww.figma.com%2Fboard%2FK%2FA&h=AT0", "figma://board/K/A"),
        ("https://www.linkedin.com/redir/redirect?url=https%3A%2F%2Fwww%2Efigma%2Ecom%2Fdesign%2FK%2FA&urlhash=x", "figma://design/K/A"),
        ("https://urldefense.com/v3/__https://www.figma.com/design/K/A?node-id=1-2__;!!abc$", "figma://design/K/A?node-id=1-2"),
        ("https://embed.figma.com/design/K/A?node-id=1-2&embed-host=notion", "figma://design/K/A?node-id=1-2"),
        ("https://www.figma.com/embed?embed_host=notion&url=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA%3Fnode-id%3D1-2", "figma://design/K/A?node-id=1-2"),
        ("https://www.linkedin.com/in/someone", nil),
    ]
    for (input, want) in [("https://www.figma.com/design/K/A?node-id=1-2&desktop-link-click-timestamp=17", true), ("https://www.figma.com/design/K/A?node-id=1-2", false)]
    where LinkParser.bouncedByFigma(URL(string: input)!) != want { ok = false; print("SAI khi Figma đẩy link: \(input)") }
    for (input, want) in clicks {
        let got = LinkParser.clicked(URL(string: input)!)?.url.absoluteString
        if got != want { ok = false; print("SAI khi bấm: \(input)\n  cần  \(want ?? "trình duyệt")\n  được \(got ?? "trình duyệt")") }
    }
    let total = cases.count + clicks.count
    print(ok ? "Kiểm tra link: đạt \(total)/\(total)" : "Kiểm tra link: có lỗi")
    return ok
}
