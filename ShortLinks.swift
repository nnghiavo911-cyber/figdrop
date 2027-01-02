import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Link rút gọn (bit.ly, tinyurl...): hỏi dịch vụ xem nó dẫn đi đâu.
/// Chỉ gọi tới các dịch vụ trong danh sách, dừng ngay khi thấy địa chỉ Figma, không tải trang nào khác.
enum ShortLinks {
    static var hosts: Set<String> = [
        "bit.ly", "bitly.com", "j.mp", "tinyurl.com", "t.co", "lnkd.in", "rebrand.ly", "cutt.ly", "is.gd", "v.gd",
        "ow.ly", "buff.ly", "shorturl.at", "rb.gy", "t.ly", "tiny.cc", "dub.sh", "s.id", "bom.so", "by.com.vn",
        "goo.gl", "gg.gg", "short.gy", "shorten.asia", "fb.me", "figma.fun",
    ]

    static func isShort(_ url: URL) -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.path.count > 1,
              var host = url.host?.lowercased() else { return false }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        return hosts.contains(host)
    }

    /// Đoạn chữ chỉ gồm đúng một link rút gọn.
    static func only(_ text: String) -> URL? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.utf16.count < 300, !clean.contains(where: { $0.isWhitespace }) else { return nil }
        guard let url = URL(string: clean.contains("://") ? clean : "https://" + clean), isShort(url) else { return nil }
        return url
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        config.httpShouldSetCookies = false
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    /// Trả về link Figma, hoặc nil nếu dẫn đi nơi khác hay không hỏi được.
    static func expand(_ url: URL, hops: Int = 5, _ done: @escaping (FigmaLink?) -> Void) {
        let finish: (FigmaLink?) -> Void = { link in DispatchQueue.main.async { done(link) } }
        guard hops > 0, isShort(url) else { finish(nil); return }
        session.dataTask(with: url) { data, response, _ in
            guard let http = response as? HTTPURLResponse else { finish(nil); return }
            let location = http.allHeaderFields.first { ($0.key as? String)?.lowercased() == "location" }?.value as? String
            if let location = location, let next = URL(string: location, relativeTo: url)?.absoluteURL {
                if let link = LinkParser.clicked(next) { finish(link) } else { expand(next, hops: hops - 1, done) }
                return
            }
            // t.co, lnkd.in trả về một trang nhỏ có ghi sẵn địa chỉ thật
            guard http.statusCode == 200, let data = data, data.count < 300_000,
                  case .links(let links) = LinkParser.parse(String(decoding: data, as: UTF8.self)),
                  links.count == 1, !links[0].isWeb else { finish(nil); return }
            finish(links[0])
        }.resume()
    }
}
