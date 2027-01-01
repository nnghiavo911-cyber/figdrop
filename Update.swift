import Foundation

/// Mỗi ngày hỏi GitHub một lần xem có bản mới không. Chỉ báo trong menu, không tự cài.
final class UpdateChecker {
    private(set) var newer: String?
    private var timer: Timer?
    private let repo = Bundle.main.object(forInfoDictionaryKey: "FigDropRepo") as? String ?? ""
    private let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    var page: URL? { repo.isEmpty ? nil : URL(string: "https://github.com/\(repo)/releases/latest") }

    func start() {
        guard !repo.isEmpty else { return }
        check()
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in self?.check() }
    }

    private func check() {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else { return }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.newer = Self.isNewer(version, than: self.current) ? version : nil
            }
        }.resume()
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}
