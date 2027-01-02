import AppKit

/// Nhìn tab đang mở trong trình duyệt. Chỉ đọc địa chỉ tab, chỉ khi trình duyệt đang ở trước mặt.
final class BrowserWatcher {
    var onFigmaTab: ((FigmaLink) -> Bool)?      // trả về false nếu đang bận, chưa hỏi được
    var onCommunityCopy: ((FigmaLink) -> Bool)?

    private static let chromeLike: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "com.brave.Browser",
        "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "company.thebrowser.Browser", "company.thebrowser.dia",
        "com.coccoc.Coccoc", "com.operasoftware.Opera", "com.operasoftware.OperaGX", "com.google.Chrome.dev",
        "com.brave.Browser.beta", "com.brave.Browser.nightly", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev",
        "com.microsoft.edgemac.Canary", "org.chromium.Chromium", "ru.yandex.desktop.yandex-browser",
        "com.naver.Whale", "ai.perplexity.comet", "com.openai.atlas", "net.imput.helium",
    ]
    private static let safariLike: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.kagi.kagimacOS"]

    private enum Access { case asking, allowed, denied }
    private var access: [String: Access] = [:]
    private var scripts: [String: NSAppleScript] = [:]
    private var timer: Timer?
    private var tabs = TabWatch()

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in self?.look() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        access.removeAll()
        tabs.forgetTab()
    }

    /// File vừa được mở bằng cách khác thì không hỏi lại.
    func skip(_ link: FigmaLink) { tabs.skip(link) }

    private func look() {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
              Self.chromeLike.contains(id) || Self.safariLike.contains(id) else { return }
        switch access[id] {
        case .allowed: break
        case .asking, .denied: return
        case nil: ask(id); return
        }
        switch tabs.step(activeTab(id)) {
        case .nothing: break
        case .ask(let link): if onFigmaTab?(link) == false { tabs.retry(link) }
        case .jump(let link): if onCommunityCopy?(link) == true { closeCopy(link.key, in: id, tries: 15) }
        }
    }

    /// Xin quyền ngay với trình duyệt đang chạy, để hộp thoại hiện đúng lúc hướng dẫn nói tới nó.
    func askNow(_ done: @escaping () -> Void) {
        let running = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }
        let main = LinkCatcher.browser.flatMap { Bundle(url: $0)?.bundleIdentifier }
        let known = running.filter { Self.chromeLike.contains($0) || Self.safariLike.contains($0) }
        guard let id = known.first(where: { $0 == main }) ?? known.first, access[id] != .allowed else { done(); return }
        ask(id, done)
    }

    /// macOS hỏi bạn một lần cho mỗi trình duyệt. Chạy nền vì lời gọi này đợi tới khi bạn trả lời.
    private func ask(_ id: String, _ done: (() -> Void)? = nil) {
        access[id] = .asking
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let target = NSAppleEventDescriptor(bundleIdentifier: id)
            var status = OSStatus(-1)
            if let desc = target.aeDesc {
                status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, true)
            }
            let ok = status == noErr
            DispatchQueue.main.async {
                self?.access[id] = ok ? .allowed : .denied
                done?()
            }
        }
    }

    /// Bản sao đã sang app thì dọn tab web của nó. Chỉ đóng khi Figma desktop đã ở trước mặt,
    /// tab đó vẫn đang là bản sao, và cửa sổ còn tab khác. Không thì để nguyên.
    private func closeCopy(_ key: String, in id: String, tries: Int) {
        guard tries > 0, !key.isEmpty, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
            guard front.hasPrefix("com.figma.") else { self?.closeCopy(key, in: id, tries: tries - 1); return }
            let tab = Self.safariLike.contains(id) ? "current tab" : "active tab"
            var error: NSDictionary?
            NSAppleScript(source: """
            with timeout of 2 seconds
              tell application id "\(id)"
                repeat with w in windows
                  if (count of tabs of w) > 1 and (URL of \(tab) of w) contains "figma.com/" and (URL of \(tab) of w) contains "/\(key)" then
                    close \(tab) of w
                    return
                  end if
                end repeat
              end tell
            end timeout
            """)?.executeAndReturnError(&error)
        }
    }

    private func activeTab(_ id: String) -> String? {
        let script: NSAppleScript
        if let ready = scripts[id] {
            script = ready
        } else {
            let tab = Self.safariLike.contains(id) ? "current tab" : "active tab"
            guard let made = NSAppleScript(source: """
            with timeout of 1 second
              tell application id "\(id)"
                if (count of windows) is 0 then return ""
                return URL of \(tab) of front window
              end tell
            end timeout
            """) else { return nil }
            scripts[id] = made
            script = made
        }
        var error: NSDictionary?
        return script.executeAndReturnError(&error).stringValue
    }
}

/// Nhận link bạn bấm ở app khác (Lark, Slack, Mail...). Link Figma vào Figma, link khác về trình duyệt cũ.
enum LinkCatcher {
    private static let savedKey = "browserBeforeUs"
    private static let probe = URL(string: "https://example.com")!

    private static var currentDefault: URL? { NSWorkspace.shared.urlForApplication(toOpen: probe) }
    private static func id(_ url: URL?) -> String? { url.flatMap { Bundle(url: $0)?.bundleIdentifier } }

    static var isOn: Bool { id(currentDefault) == Bundle.main.bundleIdentifier }

    /// Trình duyệt thật để mở trang web.
    static var browser: URL? {
        let workspace = NSWorkspace.shared
        if let url = currentDefault, id(url) != Bundle.main.bundleIdentifier { return url }
        let names = [UserDefaults.standard.string(forKey: savedKey), "com.google.Chrome", "com.apple.Safari"]
        return names.compactMap { $0 }.compactMap { workspace.urlForApplication(withBundleIdentifier: $0) }.first
    }

    static func openOnWeb(_ urls: [URL]) {
        guard let app = browser else { return }
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// macOS tự hiện hộp thoại để bạn xác nhận đổi trình duyệt mặc định.
    static func turn(on: Bool, done: @escaping () -> Void) {
        let target: URL?
        if on {
            if let now = id(currentDefault), now != Bundle.main.bundleIdentifier {
                UserDefaults.standard.set(now, forKey: savedKey)
            }
            target = Bundle.main.bundleURL
        } else {
            target = browser
        }
        guard let app = target else { done(); return }
        NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http") { _ in
            NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https") { _ in
                DispatchQueue.main.async { done() }
            }
        }
    }
}
