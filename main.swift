import AppKit
import ServiceManagement

// MARK: - Màu, vị trí, trạng thái

enum Look {
    static let well = NSColor(srgbRed: 0.15, green: 0.15, blue: 0.16, alpha: 1)
    static let lime = NSColor(srgbRed: 0.80, green: 1.00, blue: 0.32, alpha: 1)
    static let coral = NSColor(srgbRed: 1.00, green: 0.45, blue: 0.33, alpha: 1)
    static let ink = NSColor(srgbRed: 0.09, green: 0.10, blue: 0.06, alpha: 1)
    static let text = NSColor(white: 1, alpha: 0.88)
}

enum Place: String {
    case island     // bung ra từ notch khi đang kéo link
    case corner     // ô nhỏ luôn nằm ở góc dưới bên phải
}

enum DropState {
    case idle, hover
    case hint(String)
    case offer(String)  // vừa copy link, chờ bấm để mở
    case success(String)
    case failure(String)
}

// MARK: - Ô thả link

final class DropView: NSView {
    var onText: ((String) -> Void)?
    var onClick: (() -> Void)?
    var onReset: (() -> Void)?
    var makeMenu: (() -> NSMenu)?

    /// Đang báo kết quả, chưa nên thu ô lại.
    private(set) var isReporting = false

    private let shape = CAShapeLayer()
    private let content = NSView()
    private let well = CALayer()
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var resetTimer: Timer?
    private var dragged = false

    static let cornerSize = NSSize(width: 104, height: 104)

    init() {
        let size = DropView.cornerSize
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        shape.frame = bounds
        shape.fillColor = NSColor.black.cgColor
        shape.path = CGPath(roundedRect: bounds, cornerWidth: 28, cornerHeight: 28, transform: nil)
        layer?.addSublayer(shape)
        content.frame = bounds
        content.wantsLayer = true
        addSubview(content)
        well.cornerCurve = .continuous
        well.frame = bounds.insetBy(dx: 7, dy: 7)
        well.cornerRadius = 21
        content.layer?.addSublayer(well)
        icon.imageScaling = .scaleNone
        icon.unregisterDraggedTypes()
        icon.frame = NSRect(x: 0, y: 48, width: size.width, height: 34)
        content.addSubview(icon)
        label.frame = NSRect(x: 13, y: 15, width: size.width - 26, height: 30)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.alignment = .center
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        label.cell?.wraps = true
        label.cell?.truncatesLastVisibleLine = true
        content.addSubview(label)
        toolTip = "Thả link Figma vào đây, hoặc bấm để mở link vừa copy"
        registerForDraggedTypes([.URL, .string, .html, .fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Mở link Figma vừa copy")
        show(.idle)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ state: DropState) {
        resetTimer?.invalidate()
        resetTimer = nil
        isReporting = false

        let symbol: String, text: String, fill: NSColor, ink: NSColor
        switch state {
        case .idle:
            symbol = "link"; text = "Thả link"
            fill = Look.well; ink = Look.text
        case .hover:
            symbol = "arrow.down"; text = "Thả ra để mở"; fill = Look.lime; ink = Look.ink
        case .hint(let message):
            symbol = "link"; text = message; fill = Look.well; ink = Look.text
        case .offer(let name):
            symbol = "arrow.up.forward"
            text = "Mở \(name)"
            fill = Look.well; ink = Look.text
        case .success(let name):
            symbol = "checkmark"; text = name; fill = Look.lime; ink = Look.ink
        case .failure(let why):
            symbol = "exclamationmark"; text = why; fill = Look.coral; ink = Look.ink
        }

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.16)
        well.backgroundColor = fill.cgColor
        CATransaction.commit()

        let config = NSImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        if case .offer = state { icon.contentTintColor = Look.lime } else { icon.contentTintColor = ink }
        label.stringValue = text
        label.textColor = ink

        switch state {
        case .idle, .hover:
            break
        case .hint:
            scheduleReset(after: 3.5)
        case .offer:
            scheduleReset(after: 6.0)
        case .success:
            scheduleReset(after: 1.6)
        case .failure:
            if !reduceMotion { shake() }
            scheduleReset(after: 2.8)
        }
    }

    private func scheduleReset(after seconds: TimeInterval) {
        isReporting = true
        resetTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.isReporting else { return }
                self.isReporting = false
                self.show(.idle)
                self.onReset?()
            }
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func shake() {
        let move = CAKeyframeAnimation(keyPath: "transform.translation.x")
        move.values = [0, -6, 5, -3, 2, 0]
        move.duration = 0.32
        for target in [icon.layer, label.layer] { target?.add(move, forKey: "shake") }
    }

    // Kéo thả

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        show(.hover)
        return operation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        operation(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { show(.idle) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onText?(PasteboardReader.text(from: sender.draggingPasteboard))
        return true
    }

    private func operation(for sender: NSDraggingInfo) -> NSDragOperation {
        dragOperation(for: sender)
    }

    // Chuột: kéo để dời ô, bấm để mở link trong clipboard, chuột phải ra menu

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { dragged = false }

    override func mouseDragged(with event: NSEvent) {
        guard !dragged else { return }
        dragged = true
        window?.performDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if !dragged { onClick?() }
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }
}

// MARK: - Đọc nội dung được thả

enum PasteboardReader {
    /// Gom mọi dạng dữ liệu, ưu tiên dạng đầu tiên có link Figma.
    static func text(from board: NSPasteboard) -> String {
        var candidates: [String] = []
        let urls = (board.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL]) ?? []
        candidates.append(urls.compactMap { resolve($0 as URL) }.joined(separator: "\n"))
        candidates.append(board.string(forType: .string) ?? "")
        candidates.append(board.string(forType: .html) ?? "")
        for text in candidates where LinkParser.parse(text) != LinkResult.none { return text }
        return candidates.first { !$0.isEmpty } ?? ""
    }

    /// File .webloc hoặc .url kéo từ Finder thì lấy link bên trong.
    private static func resolve(_ url: URL) -> String? {
        guard url.isFileURL else { return url.absoluteString }
        guard ["webloc", "url"].contains(url.pathExtension.lowercased()),
              let data = try? Data(contentsOf: url) else { return nil }
        if let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let dict = plist as? [String: Any], let link = dict["URL"] as? String {
            return link
        }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - App

final class DropPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Cho phép nằm đè lên thanh menu và notch
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var panel: DropPanel?
    private var corner: DropView?
    private var island: IslandView?
    private var statusItem: NSStatusItem!
    private var monitors: [Any] = []
    private var watchTimer: Timer?
    private var releasedTicks = 0
    private var offered: [FigmaLink] = []
    private var copyTimer: Timer?
    private var copyCount = NSPasteboard.general.changeCount
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private var openedByLink = false
    private var guiding = false
    private var trying = false      // đang thử link mẫu trong hướng dẫn
    private let updates = UpdateChecker()
    private var offeredUpdate: UpdateChecker.Release?
    private var installing = false
    private var bounces: (key: String, count: Int, at: Date) = ("", 0, .distantPast)
    private let browserWatcher = BrowserWatcher()
    private let defaults = UserDefaults.standard

    private var place: Place {
        get { Place(rawValue: defaults.string(forKey: "place") ?? "") ?? .island }
        set { defaults.set(newValue.rawValue, forKey: "place") }
    }
    private var depth: GlassDepth {
        get { GlassDepth(rawValue: defaults.string(forKey: "depth") ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: "depth") }
    }
    private func flag(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "link.circle.fill",
                                           accessibilityDescription: "FigDrop")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        watchDrags()
        watchCopies()
        browserWatcher.onFigmaTab = { [weak self] in self?.foundOnWeb($0) ?? true }
        browserWatcher.onCommunityCopy = { [weak self] in self?.jumpFromCommunity($0) ?? true }
        let guided = defaults.bool(forKey: "guided")
        // Người mới thì đợi tới bước xin quyền trong hướng dẫn rồi mới đọc tab
        if guided, flag("asksOnWeb") { browserWatcher.start() }
        updates.onFound = { [weak self] in self?.announce($0) }
        updates.start()
        let before = defaults.string(forKey: "version")
        defaults.set(updates.current, forKey: "version")
        if openedByLink {
            if place == .corner { showCorner() }
        } else if guided, let before = before, before != updates.current {
            if place == .corner { showCorner() }
            finish("Đã cập nhật", "Bạn đang dùng FigDrop \(updates.current)", ok: true, at: nil)
        } else if guided {
            applyPlace()
        } else {
            showGuide(0)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // Mở lại app từ Spotlight hoặc Finder thì hiện ô ra
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !guiding { applyPlace() }
        return false
    }

    @objc private func screensChanged() {
        if place == .corner { showCorner() }
    }

    private func applyPlace() {
        switch place {
        case .island:
            offered = []
            readyIsland().offer(IslandFace(symbol: "link", title: "FigDrop đã sẵn sàng",
                                           detail: "Copy hoặc kéo link Figma lên đây"), seconds: 3.5)
        case .corner: showCorner()
        }
    }

    // MARK: Hiện ô

    private func makePanel(_ view: NSView, origin: NSPoint, level: NSWindow.Level, shadow: Bool) {
        panel?.orderOut(nil)
        let window = DropPanel(contentRect: NSRect(origin: origin, size: view.frame.size),
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        window.contentView = view
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = shadow
        window.level = level
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.orderFrontRegardless()
        panel = window
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        fill(menu)
        return menu
    }

    private func showCorner() {
        guard let area = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame else { return }
        let view = DropView()
        view.onText = { [weak self] in self?.handle($0, at: nil) }
        view.onClick = { [weak self] in self?.clicked() }
        view.onReset = { [weak self] in
            self?.offered = []
            self?.offeredUpdate = nil
        }
        view.makeMenu = { [weak self] in self?.contextMenu() ?? NSMenu() }
        corner = view
        island = nil
        makePanel(view, origin: NSPoint(x: area.maxX - view.frame.width - 14, y: area.minY + 14),
                  level: .floating, shadow: true)
    }

    /// Dùng lại island đang mở, hoặc dựng cái mới ở màn hình có con trỏ.
    private func readyIsland() -> IslandView {
        if let view = island, view.mode != .hidden, view.mode != .closing { return view }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        var notch = NSSize.zero
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = NSSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        }
        let view = IslandView(notch: notch, menuBar: screen.frame.maxY - screen.visibleFrame.maxY, depth: depth)
        view.onDrop = { [weak self] board, point in self?.handle(PasteboardReader.text(from: board), at: point) }
        view.onAccept = { [weak self] in self?.accept(at: $0) }
        view.onExpire = { [weak self] in
            guard let self = self else { return }
            self.offered = []
            self.offeredUpdate = nil
            if self.trying { self.trying = false; self.showGuide(0) }
        }
        view.onHidden = { [weak self, weak view] in
            guard let self = self, let view = view, self.island === view else { return }
            self.panel?.orderOut(nil)
            self.panel = nil
            self.island = nil
            self.guiding = false
            if self.place == .corner { self.showCorner() }
        }
        view.makeMenu = { [weak self] in self?.contextMenu() ?? NSMenu() }
        island = view
        corner = nil
        makePanel(view, origin: NSPoint(x: (screen.frame.midX - IslandView.size.width / 2).rounded(),
                                        y: screen.frame.maxY - IslandView.size.height),
                  level: .popUpMenu, shadow: false)
        return view
    }

    private func finish(_ title: String, _ detail: String, ok: Bool, web: Bool = false, at point: NSPoint?) {
        offered = []
        offeredUpdate = nil
        if place == .island {
            let symbol = ok ? (web ? "globe" : "checkmark") : "exclamationmark"
            readyIsland().finish(IslandFace(symbol: symbol, title: title, detail: detail), ok: ok, at: point)
        } else {
            if corner == nil { showCorner() }
            corner?.show(ok ? .success(detail) : .failure(title))
        }
    }

    // MARK: Cập nhật

    /// Báo một lần cho mỗi phiên bản. Đang bận việc khác thì đợi.
    private func announce(_ release: UpdateChecker.Release) {
        guard defaults.string(forKey: "announced") != release.version else { return }
        let busy = guiding || installing || watchTimer != nil || !(island == nil || island?.mode == .hidden)
        guard defaults.bool(forKey: "guided"), !busy else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.announce(release) }
            return
        }
        defaults.set(release.version, forKey: "announced")
        offer(release)
    }

    private func offer(_ release: UpdateChecker.Release) {
        offered = []
        offeredUpdate = release
        let title = "Có bản mới \(release.version)"
        if place == .island {
            readyIsland().offer(IslandFace(symbol: "arrow.down.circle", title: title,
                                           detail: "Bấm để cập nhật, app tự mở lại", accessory: .go), seconds: 10)
        } else {
            if corner == nil { showCorner() }
            corner?.show(.offer("bản mới \(release.version)"))
        }
    }

    private func install(_ release: UpdateChecker.Release) {
        guard !installing else { return }
        installing = true
        offeredUpdate = nil
        if place == .island {
            readyIsland().offer(IslandFace(symbol: "arrow.down.circle", title: "Đang tải bản \(release.version)",
                                           detail: "App sẽ tự mở lại sau giây lát"), seconds: 60)
        } else {
            corner?.show(.hint("Đang tải bản \(release.version)"))
        }
        updates.install(release) { [weak self] reason in
            guard let self = self else { return }
            self.installing = false
            switch reason {
            case .network: self.finish("Chưa tải được bản mới", "Kiểm tra mạng rồi thử lại", ok: false, at: nil)
            case .damaged: self.finish("File tải về không đúng", "Bản cũ vẫn giữ nguyên", ok: false, at: nil)
            case .place:
                self.finish("Chưa tự thay được app", "Mình mở trang tải để bạn cài tay", ok: false, at: nil)
                if let page = self.updates.page { LinkCatcher.openOnWeb([page]) }
            }
        }
    }

    @objc private func checkUpdate() {
        updates.check { [weak self] answer in
            guard let self = self else { return }
            switch answer {
            case .newer(let release): self.offer(release)
            case .latest: self.finish("Đang là bản mới nhất", "FigDrop \(self.updates.current)", ok: true, at: nil)
            case .failed: self.finish("Chưa kiểm tra được", "Thử lại khi có mạng", ok: false, at: nil)
            }
        }
    }

    // MARK: Hướng dẫn lần đầu

    private func showGuide(_ step: Int) {
        guiding = true
        trying = false
        offered = []
        let view = GuideView(step: step, states: [LinkCatcher.isOn, browserWatcher.isRunning,
                                                  SMAppService.mainApp.status == .enabled])
        view.onAction = { [weak self] in self?.guideAction($0, step: step) }
        readyIsland().guide(view)
    }

    private func guideAction(_ action: GuideView.Action, step: Int) {
        switch action {
        case .tryLink:
            trying = true
            offered = [FigmaLink(url: URL(string: "figma://design/link-mau")!, name: "Link mẫu", kind: "Figma Design")]
            readyIsland().offer(IslandFace(symbol: "square.and.pencil", title: "Link mẫu",
                                           detail: "Figma Design, bấm để mở", accessory: .go))
        case .later:
            if step == 2 { defaults.set(false, forKey: "asksOnWeb"); browserWatcher.stop() }
            showGuide(step + 1)
        case .allow where step == 1:
            if LinkCatcher.isOn { showGuide(2); return }
            LinkCatcher.turn(on: true) { [weak self] in
                if self?.guiding == true { self?.showGuide(2) }
            }
        case .allow:
            defaults.set(true, forKey: "asksOnWeb")
            browserWatcher.start()
            browserWatcher.askNow { [weak self] in
                if self?.guiding == true { self?.showGuide(3) }
            }
        case .toggle(0): toggleCatcher()
        case .toggle(1): toggleWeb()
        case .toggle: toggleLogin()
        case .done:
            defaults.set(true, forKey: "guided")
            guiding = false
            island?.close()
        }
    }

    @objc private func replayGuide() { showGuide(0) }

    private func ask(_ links: [FigmaLink], detail: String) {
        offered = links
        offeredUpdate = nil
        let one = links.count == 1 ? links[0] : nil
        let name = one?.name ?? "\(links.count) file Figma"
        if place == .island {
            let symbol = one?.isWeb == true ? "globe" : (one?.kind == "FigJam" ? "scribble.variable" : "square.and.pencil")
            readyIsland().offer(IslandFace(symbol: symbol, title: name, detail: detail, accessory: .go))
        } else {
            if corner == nil { showCorner() }
            corner?.show(.offer(name))
        }
    }

    // MARK: Nhận ra lúc đang kéo link

    private func watchDrags() {
        let down = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.dragCount = NSPasteboard(name: .drag).changeCount
        }
        let moved = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            self?.dragMoved()
        }
        monitors = [down, moved].compactMap { $0 }
    }

    private func dragMoved() {
        guard place == .island, watchTimer == nil, !guiding else { return }
        let board = NSPasteboard(name: .drag)
        guard board.changeCount != dragCount else { return }
        // Chỉ xem loại dữ liệu, không đọc nội dung khi bạn chưa thả
        let types = board.types ?? []
        guard !types.contains(.fileURL), types.contains(.URL) || types.contains(.string) else { return }
        offered = []
        offeredUpdate = nil
        readyIsland().near()

        releasedTicks = 0
        watchTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.checkReleased() }
        }
    }

    /// Nhả chuột ở chỗ khác thì thu island lại.
    private func checkReleased() {
        guard watchTimer != nil else { return }
        releasedTicks = NSEvent.pressedMouseButtons & 1 == 0 ? releasedTicks + 1 : 0
        guard releasedTicks >= 4 else { return }
        dragCount = NSPasteboard(name: .drag).changeCount
        stopWatchingDrag()
        if let view = island, [.near, .box, .over].contains(view.mode) { view.close() }
    }

    private func stopWatchingDrag() {
        watchTimer?.invalidate()
        watchTimer = nil
    }

    // MARK: Nhận ra lúc vừa copy link

    private func watchCopies() {
        let timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.checkCopy() }
        }
        timer.tolerance = 0.1
        copyTimer = timer
    }

    private func checkCopy() {
        let board = NSPasteboard.general
        guard board.changeCount != copyCount else { return }
        copyCount = board.changeCount
        guard flag("asksOnCopy"), watchTimer == nil, !guiding else { return }

        // Copy từ chính Figma desktop là để gửi người khác, không hỏi
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        guard !front.hasPrefix("com.figma.") else { return }

        // Bỏ qua mật khẩu và dữ liệu tạm do app quản lý mật khẩu đánh dấu
        let types = (board.types ?? []).map { $0.rawValue }
        guard !types.contains("org.nspasteboard.ConcealedType"),
              !types.contains("org.nspasteboard.TransientType"),
              let text = board.string(forType: .string), text.utf16.count < 4000 else { return }
        if let short = ShortLinks.only(text) {
            let count = copyCount
            ShortLinks.expand(short) { [weak self] link in
                guard let self = self, let link = link, self.copyCount == count, self.watchTimer == nil, !self.guiding else { return }
                self.ask([link], detail: link.kind + ", bấm để mở")
            }
            return
        }
        guard case .links(let links) = LinkParser.parse(text), let first = links.first else { return }
        ask(links, detail: first.isWeb ? "Community, mở trên web" : first.kind + ", bấm để mở")
    }

    // MARK: Lỡ mở file Figma trên web

    private func foundOnWeb(_ link: FigmaLink) -> Bool {
        guard watchTimer == nil, !guiding else { return false }
        if let mode = island?.mode, mode != .hidden, mode != .closing { return false }
        ask([link], detail: "Đang mở trên web, chuyển sang Figma?")
        return true
    }

    /// Bạn vừa bấm Open in Figma ở trang Community: đưa bản sao vào app luôn, không hỏi.
    private func jumpFromCommunity(_ link: FigmaLink) -> Bool {
        guard !guiding else { return false }
        open([link], at: nil)
        return true
    }

    // MARK: Link được bấm ở app khác (khi FigDrop là trình duyệt mặc định)

    func application(_ application: NSApplication, open urls: [URL]) {
        openedByLink = true
        // Figma tự gọi trình duyệt (đăng nhập, mở trên web) thì không giành lại
        let sender = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value
        let from = sender.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier } ?? ""
        var figma: [FigmaLink] = [], rest: [URL] = []
        for url in urls {
            let fromFigma = from.hasPrefix("com.figma.")
            let mine = !fromFigma || LinkParser.bouncedByFigma(url)
            var decision = "web"
            if mine, figmaApp != nil, let link = LinkParser.clicked(url) {
                // Figma cứ đẩy trả liên tục: để web, không chuyền qua lại mãi
                let same = fromFigma && bounces.key == link.key && Date().timeIntervalSince(bounces.at) < 4
                bounces = (link.key, same ? bounces.count + 1 : 1, Date())
                if bounces.count > 3 { rest.append(url) } else { figma.append(link); decision = "figma" }
            } else if !fromFigma, figmaApp != nil, ShortLinks.isShort(url) {
                decision = "rút gọn"
                ShortLinks.expand(url) { [weak self] link in
                    if let link = link { self?.open([link], at: nil) } else { LinkCatcher.openOnWeb([url]) }
                }
            } else {
                rest.append(url)
            }
            // Chỉ ghi ai gửi và đi đâu, không ghi địa chỉ. Xem bằng --status
            let note = "\(from.isEmpty ? "?" : from) -> \(decision)"
            defaults.set(((defaults.stringArray(forKey: "clicks") ?? []) + [note]).suffix(5).map { $0 }, forKey: "clicks")
        }
        if !rest.isEmpty { LinkCatcher.openOnWeb(rest) }
        if !figma.isEmpty {
            guiding = false
            trying = false
            open(figma, at: nil)
        }
    }

    // MARK: Mở link

    private func busy(_ title: String, _ detail: String) {
        if place == .island {
            readyIsland().offer(IslandFace(symbol: "link", title: title, detail: detail), seconds: 6)
        } else {
            corner?.show(.hint(title))
        }
    }

    private func handle(_ text: String, at point: NSPoint?) {
        stopWatchingDrag()
        dragCount = NSPasteboard(name: .drag).changeCount
        if let short = ShortLinks.only(text) {
            busy("Đang xem link rút gọn", "Chờ một chút")
            ShortLinks.expand(short) { [weak self] link in
                if let link = link { self?.open([link], at: nil) } else { self?.finish("Không thấy link Figma", "Link rút gọn này dẫn đi nơi khác", ok: false, at: nil) }
            }
            return
        }
        switch LinkParser.parse(text) {
        case .none: finish("Không thấy link Figma", "Thử lại với link figma.com", ok: false, at: point)
        case .unsupported: finish("Link này chỉ mở được trên web", "Figma desktop không nhận link này", ok: false, at: point)
        case .links(let links): open(links, at: point)
        }
    }

    private func accept(at point: NSPoint) {
        if trying {     // link mẫu: chỉ cho thấy cảm giác, không mở gì thật
            trying = false
            offered = []
            readyIsland().finish(IslandFace(symbol: "checkmark", title: "Đang mở trong Figma", detail: "Link mẫu"), ok: true, at: point)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                if self?.guiding == true { self?.showGuide(1) }
            }
            return
        }
        if let release = offeredUpdate { install(release) } else if offered.isEmpty { island?.close() } else { open(offered, at: point) }
    }

    private func clicked() {
        if let release = offeredUpdate { install(release) } else if offered.isEmpty { openClipboard() } else { open(offered, at: nil) }
    }

    @objc private func openClipboard() {
        handle(PasteboardReader.text(from: NSPasteboard.general), at: nil)
    }

    private var figmaApp: URL? {
        let workspace = NSWorkspace.shared
        return workspace.urlForApplication(withBundleIdentifier: "com.figma.Desktop")
            ?? workspace.urlForApplication(withBundleIdentifier: "com.figma.DesktopBeta")
    }

    private func open(_ links: [FigmaLink], at point: NSPoint?) {
        let web = links.filter { $0.isWeb }, files = links.filter { !$0.isWeb }
        links.forEach { remember($0); browserWatcher.skip($0) }
        if !web.isEmpty { LinkCatcher.openOnWeb(web.map { $0.url }) }
        guard !files.isEmpty else {
            finish("Đang mở trên web", web[0].name, ok: true, web: true, at: point)
            return
        }
        guard let app = figmaApp else {
            finish("Chưa cài Figma desktop", "Cài app Figma rồi thử lại", ok: false, at: point)
            return
        }
        finish("Đang mở trong Figma", files.count == 1 ? files[0].name : "\(files.count) file", ok: true, at: point)
        for (index, link) in files.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.8) { [weak self] in
                NSWorkspace.shared.open([link.url], withApplicationAt: app,
                                        configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    guard error != nil else { return }
                    DispatchQueue.main.async {
                        self?.finish("Figma không mở được link", link.name, ok: false, at: nil)
                    }
                }
            }
        }
    }

    // MARK: Gần đây

    private var recents: [[String: String]] {
        (defaults.array(forKey: "recents") as? [[String: String]]) ?? []
    }

    private func remember(_ link: FigmaLink) {
        let entry = ["name": link.name, "url": link.url.absoluteString]
        let rest = recents.filter { $0["url"] != entry["url"] }
        defaults.set(Array(([entry] + rest).prefix(8)), forKey: "recents")
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? String { handle(url, at: nil) }
    }

    @objc private func clearRecents() { defaults.removeObject(forKey: "recents") }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    private func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        if let release = updates.newer {
            add("Cập nhật lên bản \(release.version)", #selector(getUpdate), to: menu)
            menu.addItem(.separator())
        }
        add("Mở link vừa copy", #selector(openClipboard), to: menu)

        let items = recents
        if !items.isEmpty {
            menu.addItem(.separator())
            let title = NSMenuItem(title: "Gần đây", action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            for entry in items {
                let item = add(entry["name"] ?? "File Figma", #selector(openRecent(_:)), to: menu)
                item.representedObject = entry["url"]
            }
            add("Xóa danh sách gần đây", #selector(clearRecents), to: menu)
        }

        menu.addItem(.separator())
        add("Bấm link là mở thẳng Figma", #selector(toggleCatcher), to: menu).state = LinkCatcher.isOn ? .on : .off
        add("Hỏi khi lỡ mở file trên web", #selector(toggleWeb), to: menu).state = flag("asksOnWeb") ? .on : .off
        add("Hỏi khi copy link Figma", #selector(toggleCopy), to: menu).state = flag("asksOnCopy") ? .on : .off

        menu.addItem(.separator())
        add("Hiện ở Dynamic Island", #selector(useIsland), to: menu).state = place == .island ? .on : .off
        add("Hiện ở góc dưới bên phải", #selector(useCorner), to: menu).state = place == .corner ? .on : .off
        let glass = NSMenuItem(title: "Độ trong của kính", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for option in GlassDepth.allCases {
            let item = add(option.title, #selector(pickDepth(_:)), to: choices)
            item.representedObject = option.rawValue
            item.state = option == depth ? .on : .off
        }
        glass.submenu = choices
        menu.addItem(glass)

        menu.addItem(.separator())
        add("Tự chạy khi mở máy", #selector(toggleLogin), to: menu).state = SMAppService.mainApp.status == .enabled ? .on : .off
        add("Xem lại hướng dẫn", #selector(replayGuide), to: menu)
        if updates.isReady { add("Kiểm tra bản mới (đang dùng \(updates.current))", #selector(checkUpdate), to: menu) }
        add("Thoát", #selector(quit), to: menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func toggleCatcher() {
        let on = !LinkCatcher.isOn
        LinkCatcher.turn(on: on) { [weak self] in
            if self?.guiding == true { self?.showGuide(3); return }
            if on, LinkCatcher.isOn {
                self?.finish("Đã bật", "Bấm link Figma là mở thẳng app", ok: true, at: nil)
            }
        }
    }

    @objc private func toggleWeb() {
        let on = !flag("asksOnWeb")
        defaults.set(on, forKey: "asksOnWeb")
        if on { browserWatcher.start() } else { browserWatcher.stop() }
    }

    @objc private func toggleCopy() { defaults.set(!flag("asksOnCopy"), forKey: "asksOnCopy") }

    @objc private func pickDepth(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let option = GlassDepth(rawValue: raw) else { return }
        depth = option
        if place == .island { change(to: .island) }
    }

    @objc private func useIsland() { change(to: .island) }
    @objc private func useCorner() { change(to: .corner) }

    private func change(to new: Place) {
        panel?.orderOut(nil)
        panel = nil
        island = nil
        corner = nil
        stopWatchingDrag()
        place = new
        applyPlace()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            finish("Chưa bật được tự chạy", "Thử trong Cài đặt hệ thống, mục Đăng nhập", ok: false, at: nil)
        }
    }

    @objc private func getUpdate() {
        if let release = updates.newer { install(release) }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

// MARK: - Chạy

if CommandLine.arguments.contains("--test") {
    let links = runLinkTests(), update = UpdateChecker.selfTest(), tabs = TabWatch.selfTest()
    exit(links && update && tabs ? 0 : 1)
}

if CommandLine.arguments.contains("--status") {
    print("Bắt link khi bấm: " + (LinkCatcher.isOn ? "đang bật" : "đang tắt"))
    print("Link gần đây: " + (UserDefaults.standard.stringArray(forKey: "clicks") ?? []).joined(separator: ", "))
    exit(0)
}

if CommandLine.arguments.contains("--update") { UpdateChecker.runFromTerminal() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
