import AppKit
import QuartzCore

// Giọt kính: một giọt nhỏ xuống từ notch, đứt ra rồi dàn thành ô.
// Mọi tọa độ trong file này tính từ mép trên xuống (view lật).

struct Spring {
    var v: CGFloat, t: CGFloat, d: CGFloat = 0
    let f: CGFloat, z: CGFloat
    init(_ v: CGFloat, _ f: CGFloat, _ z: CGFloat) { self.v = v; t = v; self.f = f; self.z = z }
    mutating func step(_ dt: CGFloat, calm: Bool) {
        let w = 2 * CGFloat.pi * f, damp = calm ? 1 : z
        d += (w * w * (t - v) - 2 * damp * w * d) * dt
        v += d * dt
    }
    mutating func set(_ x: CGFloat) { v = x; t = x; d = 0 }
    var resting: Bool { abs(t - v) < 0.02 && abs(d) < 0.05 }
}

enum GlassDepth: String, CaseIterable {
    case clear, medium, deep
    var title: String {
        switch self {
        case .clear: return "Trong"
        case .medium: return "Vừa"
        case .deep: return "Đậm"
        }
    }
}

struct IslandFace {
    enum Accessory { case none, go }
    var symbol: String
    var title: String
    var detail: String
    var onColor = false     // chữ tối, dùng khi ô đang sáng màu
    var accessory = Accessory.none
}

// MARK: - Nội dung trong ô

final class RingView: NSView {
    var progress: CGFloat = 1 { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let c = NSPoint(x: bounds.midX, y: bounds.midY)
        Look.lime.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 5, dy: 5)).fill()
        guard progress > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(withCenter: c, radius: bounds.width / 2 - 1.5,
                      startAngle: -90, endAngle: -90 + 360 * progress)
        arc.lineWidth = 2
        arc.lineCapStyle = .round
        Look.lime.setStroke()
        arc.stroke()
    }
}

final class FaceView: NSView {
    let ring: RingView?
    override var isFlipped: Bool { true }

    init(_ face: IslandFace, size: NSSize) {
        ring = face.accessory == .go ? RingView(frame: NSRect(x: size.width - 56, y: size.height / 2 - 22, width: 44, height: 44)) : nil
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        let ink = face.onColor ? Look.ink : NSColor.white
        let mid = size.height / 2

        let tile = NSView(frame: NSRect(x: 12, y: mid - 22, width: 44, height: 44))
        tile.wantsLayer = true
        tile.layer?.cornerRadius = 13
        tile.layer?.cornerCurve = .continuous
        tile.layer?.backgroundColor = (face.onColor ? NSColor(white: 0, alpha: 0.10) : NSColor(white: 1, alpha: 0.15)).cgColor
        addSubview(tile)
        tile.addSubview(Self.symbol(face.symbol, 19, ink, tile.bounds))

        let width = size.width - 68 - (ring == nil ? 16 : 64)
        addSubview(Self.label(face.title, .systemFont(ofSize: 15, weight: .semibold), ink,
                              NSRect(x: 68, y: mid - 20, width: width, height: 20)))
        addSubview(Self.label(face.detail, .systemFont(ofSize: 13), ink.withAlphaComponent(0.84),
                              NSRect(x: 68, y: mid, width: width, height: 18)))
        if let ring = ring {
            addSubview(ring)
            ring.addSubview(Self.symbol("arrow.up.forward", 15, Look.ink, ring.bounds))
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor, _ frame: NSRect) -> NSImageView {
        let view = NSImageView(frame: frame)
        view.unregisterDraggedTypes()
        view.imageScaling = .scaleNone
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
        view.contentTintColor = color
        return view
    }

    private static func label(_ text: String, _ font: NSFont, _ color: NSColor, _ frame: NSRect) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.frame = frame
        return field
    }
}

/// Màu sáng lan ra từ đúng điểm thả.
final class FillView: NSView {
    var color = Look.lime
    var amount: CGFloat = 0
    var wave: CGFloat = 0
    var from = NSPoint.zero
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let far = hypot(max(from.x, bounds.width - from.x), max(from.y, bounds.height - from.y)) + 30
        if amount > 0.01 {
            let r = far * min(1, amount * 1.15)
            color.withAlphaComponent(0.96).setFill()
            NSBezierPath(ovalIn: NSRect(x: from.x - r, y: from.y - r, width: r * 2, height: r * 2)).fill()
        }
        if wave > 0, wave < 1 {
            let r = wave * far
            NSColor(white: 1, alpha: 0.45 * (1 - wave)).setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: from.x - r, y: from.y - r, width: r * 2, height: r * 2))
            ring.lineWidth = 22
            ring.stroke()
        }
    }
}

/// Phần đen: notch phồng lên và cổ giọt nối xuống kính.
final class InkView: NSView {
    var notch = NSSize.zero     // bề ngang và chiều cao hiện tại
    var drop = NSRect.zero
    var neck: CGFloat = 0
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let cx = bounds.midX, w = notch.width / 2, h = notch.height
        if h > 1 {
            let r = min(11, h / 2), s = min(7, h / 3)
            let p = NSBezierPath()
            p.move(to: NSPoint(x: cx - w - s, y: -1))
            p.curve(to: NSPoint(x: cx - w, y: s), controlPoint1: NSPoint(x: cx - w, y: -1), controlPoint2: NSPoint(x: cx - w, y: 0))
            p.line(to: NSPoint(x: cx - w, y: h - r))
            p.curve(to: NSPoint(x: cx - w + r, y: h), controlPoint1: NSPoint(x: cx - w, y: h - r * 0.4), controlPoint2: NSPoint(x: cx - w + r * 0.4, y: h))
            p.line(to: NSPoint(x: cx + w - r, y: h))
            p.curve(to: NSPoint(x: cx + w, y: h - r), controlPoint1: NSPoint(x: cx + w - r * 0.4, y: h), controlPoint2: NSPoint(x: cx + w, y: h - r * 0.4))
            p.line(to: NSPoint(x: cx + w, y: s))
            p.curve(to: NSPoint(x: cx + w + s, y: -1), controlPoint1: NSPoint(x: cx + w, y: 0), controlPoint2: NSPoint(x: cx + w, y: -1))
            p.close()
            NSColor.black.setFill()
            p.fill()
        }

        let top = max(0, h - 1), end = drop.minY + 12
        guard neck > 0.03, end > top + 2 else { return }
        let gap = max(0, drop.minY - h)
        let a = min(w - 10, drop.width / 2 + 14 * neck)
        let b = min(drop.width / 2 - 3, a)
        let waist = min(a, b) * neck * max(0, 1 - gap / 34)
        guard a > 1, b > 1, waist > 1 else { return }
        let dx = drop.midX, my = (top + end) / 2
        let n = NSBezierPath()
        n.move(to: NSPoint(x: cx - a, y: top))
        n.curve(to: NSPoint(x: (cx + dx) / 2 - waist, y: my), controlPoint1: NSPoint(x: cx - waist, y: top), controlPoint2: NSPoint(x: (cx + dx) / 2 - waist, y: top + (my - top) * 0.5))
        n.curve(to: NSPoint(x: dx - b, y: end), controlPoint1: NSPoint(x: (cx + dx) / 2 - waist, y: my + (end - my) * 0.5), controlPoint2: NSPoint(x: dx - waist, y: end))
        n.line(to: NSPoint(x: dx + b, y: end))
        n.curve(to: NSPoint(x: (cx + dx) / 2 + waist, y: my), controlPoint1: NSPoint(x: dx + waist, y: end), controlPoint2: NSPoint(x: (cx + dx) / 2 + waist, y: my + (end - my) * 0.5))
        n.curve(to: NSPoint(x: cx + a, y: top), controlPoint1: NSPoint(x: (cx + dx) / 2 + waist, y: top + (my - top) * 0.5), controlPoint2: NSPoint(x: cx + waist, y: top))
        n.close()
        NSGraphicsContext.saveGraphicsState()
        n.addClip()
        NSGradient(colors: [.black, .black, NSColor(white: 0, alpha: 0)], atLocations: [0, 0.45, 1], colorSpace: .sRGB)?
            .draw(from: NSPoint(x: dx, y: top), to: NSPoint(x: dx, y: end), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class FlipView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Cả cái island

final class IslandView: NSView {
    enum Mode { case hidden, near, box, over, offer, done, guide, closing }

    var onDrop: ((NSPasteboard, NSPoint) -> Void)?
    var onAccept: ((NSPoint) -> Void)?
    var onExpire: (() -> Void)?
    var onHidden: (() -> Void)?
    var makeMenu: (() -> NSMenu)?

    private(set) var mode = Mode.hidden
    static let size = NSSize(width: 480, height: 400)

    private let rest: NSSize        // notch thật, cao bằng 0 nếu màn hình không có notch
    private let base: CGFloat       // ô treo dưới mốc này
    private var glass = NSView()
    private let holder = FlipView()
    private let fill = FillView()
    private let ink = InkView()
    private var face: NSView?

    private var x = Spring(0, 3.4, 0.72), y = Spring(10, 3.5, 0.62)
    private var w = Spring(20, 3.1, 0.60), h = Spring(9, 4.0, 0.58)
    private var k = Spring(0, 4.0, 1), lit = Spring(0, 3.4, 1), zoom = Spring(1, 5, 0.55)
    private var nw: Spring, nh: Spring
    private var wave: CGFloat = 0
    private var left: CGFloat = 0, span: CGFloat = 6
    private var clock: TimeInterval = 0, last: CFTimeInterval = 0
    private var queue: [(TimeInterval, () -> Void)] = []
    private var timer: Timer?
    private var pressed = false

    override var isFlipped: Bool { true }

    init(notch: NSSize, menuBar: CGFloat, depth: GlassDepth) {
        rest = notch.height > 0 ? NSSize(width: notch.width, height: notch.height) : NSSize(width: 150, height: 0)
        base = notch.height > 0 ? notch.height : max(menuBar, 4)
        nw = Spring(rest.width, 3.6, 0.55)
        nh = Spring(rest.height, 3.6, 0.50)
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)

        holder.wantsLayer = true
        holder.layer?.masksToBounds = true
        holder.layer?.cornerCurve = .continuous
        holder.layerUsesCoreImageFilters = true
        fill.autoresizingMask = [.width, .height]
        holder.addSubview(fill)
        buildGlass(depth)
        ink.frame = bounds
        addSubview(ink)
        glass.isHidden = true

        registerForDraggedTypes([.URL, .string, .html, .fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func buildGlass(_ depth: GlassDepth) {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let view = NSGlassEffectView()
            switch depth {
            case .clear: view.style = .clear; view.tintColor = NSColor(white: 0, alpha: 0.38)
            case .medium: view.style = .regular; view.tintColor = NSColor(white: 0, alpha: 0.22)
            case .deep: view.style = .regular; view.tintColor = NSColor(white: 0, alpha: 0.55)
            }
            view.contentView = holder
            glass = view
            addSubview(view)
            return
        }
        #endif
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.layer?.cornerCurve = .continuous
        view.addSubview(holder)
        glass = view
        addSubview(view)
    }

    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: Kịch bản

    private func at(_ delay: TimeInterval, _ run: @escaping () -> Void) { queue.append((clock + delay, run)) }

    private func pose(_ width: CGFloat, _ height: CGFloat) {
        x.t = 0
        w.t = width / 2
        h.t = height / 2
        y.t = base + 14 + height / 2
    }

    private func open(_ width: CGFloat, _ height: CGFloat, fresh: Bool) {
        if fresh {
            nh.t = rest.height + 9
            nw.t = rest.width + 10
            k.set(1)
            w.t = 26; h.t = 17; y.t = base + 22
            at(0.13) { [weak self] in
                guard let self = self else { return }
                self.pose(width, height)
                self.nh.t = self.rest.height
                self.nw.t = self.rest.width
            }
            at(0.27) { [weak self] in self?.k.t = 0 }
        } else {
            pose(width, height)
            nh.t = rest.height
            nw.t = rest.width
            k.t = 0
        }
    }

    /// Đưa giọt về trong notch trước khi bắt đầu một lượt mới.
    private func wake() -> Bool {
        queue.removeAll()
        let fresh = mode == .hidden || mode == .closing
        if mode == .hidden {
            x.set(0); y.set(max(8, base - 18)); w.set(20); h.set(9); lit.set(0); zoom.set(1); wave = 0
        }
        glass.isHidden = false
        start()
        return fresh
    }

    func offer(_ content: IslandFace, seconds: CGFloat = 6) {
        let fresh = wake()
        mode = .offer
        lit.t = 0; zoom.t = 1
        left = seconds; span = seconds
        open(380, 68, fresh: fresh)
        show(content, NSSize(width: 380, height: 68), delay: fresh ? 0.24 : 0.06)
    }

    func guide(_ view: GuideView) {
        let fresh = wake()
        mode = .guide
        lit.t = 0; zoom.t = 1
        open(view.frame.width, view.frame.height, fresh: fresh)
        swap(view, label: nil, delay: fresh ? 0.26 : 0.1)
    }

    /// Đang kéo link: notch nhú ra chờ.
    func near() {
        _ = wake()
        mode = .near
        dropFace()
        nh.t = rest.height + 8; nw.t = rest.width + 20
        k.set(1)
        w.t = 34; h.t = 15; y.t = base + 12; x.t = 0; lit.t = 0; zoom.t = 1
    }

    private func box() {
        mode = .box
        lit.t = 0; zoom.t = 1
        open(330, 92, fresh: false)
        show(IslandFace(symbol: "arrow.down.to.line", title: "Thả link vào đây", detail: "Mở thẳng trong Figma desktop"),
             NSSize(width: 330, height: 92), delay: 0.12)
    }

    private func light(_ on: Bool, at point: NSPoint) {
        guard on != (mode == .over) else { return }
        mode = on ? .over : .box
        if on { fill.from = holder.convert(point, from: self); fill.color = Look.lime }
        lit.t = on ? 1 : 0
        zoom.t = on ? 1.03 : 1
        show(IslandFace(symbol: "arrow.down.to.line", title: on ? "Thả ra để mở" : "Thả link vào đây",
                        detail: "Mở thẳng trong Figma desktop", onColor: on),
             NSSize(width: 330, height: 92), delay: 0)
    }

    /// Báo kết quả rồi tự thu lại. `point` là chỗ vừa bấm hoặc thả.
    func finish(_ content: IslandFace, ok: Bool, at point: NSPoint?) {
        let fresh = wake()
        mode = .done
        var content = content
        content.onColor = true
        let size = NSSize(width: 310, height: 68)
        open(size.width, size.height, fresh: fresh)
        fill.color = ok ? Look.lime : Look.coral
        fill.from = point.map { holder.convert($0, from: self) } ?? NSPoint(x: w.t, y: h.t)
        lit.t = 1
        wave = 0.001
        zoom.t = 1
        if !fresh { zoom.d = -1.6 }
        show(content, size, delay: fresh ? 0.22 : 0.05)
        if !ok, !calm {
            at(fresh ? 0.35 : 0.12) { [weak self] in
                let move = CAKeyframeAnimation(keyPath: "transform.translation.x")
                move.values = [0, -7, 6, -4, 2, 0]
                move.duration = 0.34
                self?.face?.layer?.add(move, forKey: "shake")
            }
        }
        at(ok ? (fresh ? 1.5 : 1.15) : 2.3) { [weak self] in self?.close() }
    }

    func close() {
        guard mode != .hidden, mode != .closing else { return }
        mode = .closing
        queue.removeAll()
        dropFace()
        k.t = 1; zoom.t = 1
        at(0.07) { [weak self] in
            guard let self = self else { return }
            self.w.t = 24; self.h.t = 15; self.x.t = 0; self.y.t = self.base + 18
        }
        at(0.16) { [weak self] in self?.lit.t = 0 }
        at(0.20) { [weak self] in
            guard let self = self else { return }
            self.y.t = max(8, self.base - 18); self.h.t = 9
            self.nh.t = self.rest.height + 7; self.nw.t = self.rest.width + 8
        }
        at(0.33) { [weak self] in
            guard let self = self else { return }
            self.glass.isHidden = true
            self.k.set(0)
            self.nh.t = self.rest.height; self.nw.t = self.rest.width
        }
        at(0.70) { [weak self] in
            guard let self = self else { return }
            self.mode = .hidden
            self.timer?.invalidate()
            self.timer = nil
            self.onHidden?()
        }
    }

    // MARK: Đổi nội dung: cái cũ nhoè đi, cái mới rõ dần

    private func blur(_ view: NSView, from: CGFloat, to: CGFloat, _ duration: TimeInterval) {
        guard !calm, let layer = view.layer, let filter = CIFilter(name: "CIGaussianBlur") else { return }
        filter.name = "blur"
        filter.setDefaults()
        filter.setValue(to, forKey: "inputRadius")
        view.layerUsesCoreImageFilters = true
        layer.filters = [filter]
        let move = CABasicAnimation(keyPath: "filters.blur.inputRadius")
        move.fromValue = from
        move.toValue = to
        move.duration = duration
        layer.add(move, forKey: "blur")
    }

    private func dropFace() {
        guard let old = face else { return }
        face = nil
        blur(old, from: 0, to: 12, 0.2)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            old.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { old.removeFromSuperview() } })
    }

    private func show(_ content: IslandFace, _ size: NSSize, delay: TimeInterval) {
        swap(FaceView(content, size: size), label: content.title + ". " + content.detail, delay: delay)
    }

    private func swap(_ view: NSView, label: String?, delay: TimeInterval) {
        dropFace()
        view.wantsLayer = true
        view.alphaValue = 0
        holder.addSubview(view)
        face = view
        setAccessibilityElement(label != nil)   // màn hướng dẫn có nút riêng bên trong
        if let label = label { setAccessibilityLabel(label) }
        place(view)
        DispatchQueue.main.asyncAfter(deadline: .now() + (calm ? 0 : delay)) { [weak self, weak view] in
            guard let self = self, let view = view, self.face === view else { return }
            self.blur(view, from: 12, to: 0, 0.24)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                view.animator().alphaValue = 1
            }, completionHandler: { [weak view] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { view?.layer?.filters = nil }
            })
        }
    }

    private func place(_ view: NSView) {
        view.setFrameOrigin(NSPoint(x: (holder.bounds.width - view.frame.width) / 2,
                                    y: (holder.bounds.height - view.frame.height) / 2))
    }

    // MARK: Vòng chuyển động

    private func start() {
        guard timer == nil else { return }
        last = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.04, now - last)
        last = now
        clock += dt
        let due = queue.filter { $0.0 <= clock }
        queue.removeAll { $0.0 <= clock }
        due.forEach { $0.1() }
        guard timer != nil else { return }

        let mouse = pointer
        if mode == .near || mode == .box || mode == .over { follow(mouse) }
        if mode == .offer {
            let inside = dropRect.insetBy(dx: -4, dy: -4).contains(mouse)
            zoom.t = pressed ? 0.965 : (inside ? 1.025 : 1)
            if !inside { left -= CGFloat(dt) }
            (face as? FaceView)?.ring?.progress = max(0, left / span)
            if left <= 0 { onExpire?(); close() }
        }

        let part = CGFloat(dt) / 4
        for _ in 0..<4 {
            x.step(part, calm: calm); y.step(part, calm: calm); w.step(part, calm: calm); h.step(part, calm: calm)
            k.step(part, calm: calm); lit.step(part, calm: calm); zoom.step(part, calm: calm)
            nw.step(part, calm: calm); nh.step(part, calm: calm)
        }
        if wave > 0 { wave += CGFloat(dt) / 0.7; if wave >= 1 { wave = 0 } }
        layoutDrop()
    }

    private var dropRect: NSRect {
        let hw = max(8, w.v) * zoom.v, hh = max(6, h.v) * zoom.v
        return NSRect(x: bounds.midX + x.v - hw, y: y.v - hh, width: hw * 2, height: hh * 2)
    }

    private func layoutDrop() {
        let rect = dropRect, radius = min(34, rect.height / 2, rect.width / 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glass.frame = rect
        holder.frame = NSRect(origin: .zero, size: rect.size)
        holder.layer?.cornerRadius = radius
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let view = glass as? NSGlassEffectView {
            view.cornerRadius = radius
        } else {
            glass.layer?.cornerRadius = radius
        }
        #else
        glass.layer?.cornerRadius = radius
        #endif
        if let face = face { place(face) }
        fill.amount = max(0, lit.v)
        fill.wave = wave
        fill.needsDisplay = true
        ink.notch = NSSize(width: nw.v, height: max(0, nh.v))
        ink.drop = rect
        ink.neck = glass.isHidden ? 0 : max(0, k.v)
        ink.needsDisplay = true
        CATransaction.commit()
    }

    // MARK: Chuột

    private var pointer: NSPoint {
        guard let window = window else { return .zero }
        return convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    }

    /// Giọt nghiêng về phía con trỏ, lại gần thì mở thành ô.
    private func follow(_ p: NSPoint) {
        let dx = p.x - bounds.midX, dy = p.y - base
        let far = hypot(dx * 0.75, dy)
        if mode == .near {
            let pull = max(0, 1 - far / 420)
            x.t = dx * 0.16 * pull
            y.t = base + 12 + 22 * pull
            h.t = 15 + 7 * pull
            w.t = 34 + 22 * pull
            if far < 180 { box() }
        } else if mode == .box, far > 280 {
            near()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        switch mode {
        case .hidden, .closing: return nil
        case .near, .box, .over: return self
        case .offer, .done: return dropRect.contains(local) ? self : nil
        case .guide: return dropRect.contains(local) ? super.hitTest(point) : nil
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        pressed = false
        let p = convert(event.locationInWindow, from: nil)
        if mode == .offer, dropRect.insetBy(dx: -6, dy: -6).contains(p) { onAccept?(p) }
    }
    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }
    override func accessibilityPerformPress() -> Bool {
        guard mode == .offer else { return false }
        onAccept?(NSPoint(x: dropRect.maxX - 34, y: dropRect.midY))
        return true
    }

    // MARK: Kéo thả

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let p = convert(sender.draggingLocation, from: nil)
        if mode == .near { box() }
        guard mode == .box || mode == .over else { return [] }
        let inside = dropRect.insetBy(dx: -8, dy: -12).contains(p)
        light(inside, at: p)
        return inside ? dragOperation(for: sender) : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { light(false, at: .zero) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop?(sender.draggingPasteboard, convert(sender.draggingLocation, from: nil))
        return true
    }
}

/// Mỗi app cho phép một kiểu kéo khác nhau, nhận kiểu nào cũng được.
func dragOperation(for sender: NSDraggingInfo) -> NSDragOperation {
    let allowed = sender.draggingSourceOperationMask
    for op in [NSDragOperation.copy, .link, .generic] where allowed.contains(op) { return op }
    return []
}
