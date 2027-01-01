import AppKit
import CryptoKit

/// Hỏi GitHub xem có bản mới không. Chỉ tải và thay app khi người dùng bấm đồng ý.
final class UpdateChecker {
    struct Release {
        let version: String
        let file: URL
        let sha256: String
    }
    enum Answer { case newer(Release), latest, failed }
    enum Failure: Error { case network, damaged, place }

    private(set) var newer: Release?
    var onFound: ((Release) -> Void)?
    private var timer: Timer?
    private let repo = Bundle.main.object(forInfoDictionaryKey: "FigDropRepo") as? String ?? ""
    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    var isReady: Bool { !repo.isEmpty }
    var page: URL? { isReady ? URL(string: "https://github.com/\(repo)/releases/latest") : nil }

    func start() {
        guard isReady else { return }
        let look: () -> Void = { [weak self] in
            self?.check { answer in
                if case .newer(let release) = answer { self?.onFound?(release) }
            }
        }
        look()
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { _ in look() }
    }

    func check(_ done: @escaping (Answer) -> Void) {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { done(.failed); return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard let data = data, let release = Self.read(data, repo: self.repo) else { done(.failed); return }
                self.newer = Self.isNewer(release.version, than: self.current) ? release : nil
                done(self.newer.map { .newer($0) } ?? .latest)
            }
        }.resume()
    }

    static func read(_ data: Data, repo: String) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String, let assets = json["assets"] as? [[String: Any]],
              let asset = assets.first(where: { $0["name"] as? String == "FigDrop-mac.zip" }),
              let link = asset["browser_download_url"] as? String,
              link.hasPrefix("https://github.com/\(repo)/releases/download/"), let file = URL(string: link),
              let digest = asset["digest"] as? String, digest.hasPrefix("sha256:") else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !version.isEmpty, version.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return Release(version: version, file: file, sha256: String(digest.dropFirst(7)).lowercased())
    }

    /// Tải, đối chiếu mã kiểm tra, thay app rồi mở lại. Lỗi ở bước nào thì bản cũ vẫn nguyên.
    func install(_ release: Release, done: @escaping (URL) -> Void = UpdateChecker.reopen, failed: @escaping (Failure) -> Void) {
        let target = Bundle.main.bundleURL
        let stop: (Failure) -> Void = { reason in DispatchQueue.main.async { failed(reason) } }
        // App chạy thẳng từ thư mục Tải về thì macOS đặt nó ở chỗ tạm, không thay được
        guard !target.path.contains("/AppTranslocation/"),
              FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else { stop(.place); return }

        URLSession.shared.downloadTask(with: release.file) { temp, response, _ in
            guard let temp = temp, (response as? HTTPURLResponse)?.statusCode == 200,
                  let data = try? Data(contentsOf: temp) else { stop(.network); return }
            guard Self.sha256(data) == release.sha256 else { stop(.damaged); return }
            let files = FileManager.default
            do {
                let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
                defer { try? files.removeItem(at: folder) }
                let zip = folder.appendingPathComponent("new.zip")
                try data.write(to: zip)
                let app = folder.appendingPathComponent("FigDrop.app")
                guard Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path]),
                      Self.run("/usr/bin/codesign", ["--verify", "--deep", app.path]),
                      let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
                      info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                      info["CFBundleShortVersionString"] as? String == release.version else { stop(.damaged); return }
                _ = try files.replaceItemAt(target, withItemAt: app)
            } catch {
                stop(.place)
                return
            }
            DispatchQueue.main.async { done(target) }
        }.resume()
    }

    static func reopen(_ app: URL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
                          "figdrop", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? task.run()
        NSApp.terminate(nil)
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return false }
        task.waitUntilExit()
        return task.terminationStatus == 0
    }

    /// `FigDrop --update`: cập nhật không cần giao diện, dùng để kiểm tra.
    static func runFromTerminal() -> Never {
        let updates = UpdateChecker()
        updates.check { answer in
            switch answer {
            case .failed: print("Chưa hỏi được GitHub"); exit(1)
            case .latest: print("Đang là bản mới nhất: \(updates.current)"); exit(0)
            case .newer(let release):
                print("Có bản mới \(release.version), đang dùng \(updates.current)")
                updates.install(release, done: { _ in print("Đã thay app"); exit(0) },
                                failed: { print("Lỗi: \($0)"); exit(1) })
            }
        }
        RunLoop.main.run()
        exit(1)
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    static func selfTest() -> Bool {
        func json(_ link: String, _ digest: String) -> Data {
            Data("{\"tag_name\":\"v2.3\",\"assets\":[{\"name\":\"FigDrop.exe\"},{\"name\":\"FigDrop-mac.zip\",\"digest\":\"\(digest)\",\"browser_download_url\":\"\(link)\"}]}".utf8)
        }
        let good = "https://github.com/a/b/releases/download/v2.3/FigDrop-mac.zip"
        let ok = isNewer("2.10", than: "2.9") && isNewer("2.3", than: "2.2.9") && !isNewer("2.3", than: "2.3") && !isNewer("2.2", than: "2.3")
            && read(json(good, "sha256:AB"), repo: "a/b")?.sha256 == "ab"
            && read(json("https://example.com/FigDrop-mac.zip", "sha256:ab"), repo: "a/b") == nil
            && read(json(good, ""), repo: "a/b") == nil
            && sha256(Data("abc".utf8)).hasPrefix("ba7816bf")
        print(ok ? "Kiểm tra cập nhật: đạt" : "Kiểm tra cập nhật: có lỗi")
        return ok
    }
}
