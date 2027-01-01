import AppKit

// Hướng dẫn lần đầu, nằm ngay trong giọt kính. Xin quyền sau khi người dùng đã thử và hiểu vì sao.

/// Nút tròn đầu, nhận cú bấm đầu tiên dù app đang không ở trước mặt.
final class PillButton: NSView {
    var onPress: (() -> Void)?
    private var down = false { didSet { alphaValue = down ? 0.7 : 1 } }

    init(_ title: String, primary: Bool, height: CGFloat) {
        let text = NSTextField(labelWithString: title)
        text.font = .systemFont(ofSize: 14, weight: .semibold)
        text.textColor = primary ? Look.ink : .white
        text.sizeToFit()
        super.init(frame: NSRect(x: 0, y: 0, width: ceil(text.frame.width) + 34, height: height))
        wantsLayer = true
        layer?.cornerRadius = height / 2
        layer?.backgroundColor = (primary ? Look.lime : NSColor(white: 1, alpha: 0.17)).cgColor
        text.setFrameOrigin(NSPoint(x: 17, y: (height - text.frame.height) / 2))
        addSubview(text)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { down = true }
    override func mouseUp(with event: NSEvent) {
        down = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?() }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }
}

final class SwitchRow: NSView {
    var onFlip: (() -> Void)?
    private let title: String
    private var on: Bool

    init(_ title: String, on: Bool, frame: NSRect) {
        self.title = title
        self.on = on
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(title)
        setAccessibilityValue(on)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        (title as NSString).draw(at: NSPoint(x: 14, y: 10), withAttributes: [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.white,
        ])
        let track = NSRect(x: bounds.width - 56, y: 6.5, width: 42, height: 25)
        (on ? NSColor(srgbRed: 0.36, green: 0.67, blue: 0.12, alpha: 1) : NSColor(white: 1, alpha: 0.28)).setFill()
        NSBezierPath(roundedRect: track, xRadius: 12.5, yRadius: 12.5).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: track.minX + (on ? 20 : 3), y: track.minY + 3, width: 19, height: 19)).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { flip() }
    override func accessibilityPerformPress() -> Bool { flip(); return true }
    private func flip() {
        on.toggle()
        needsDisplay = true
        setAccessibilityValue(on)
        onFlip?()
    }
}

final class GuideView: NSView {
    enum Action { case tryLink, later, allow, toggle(Int), done }
    var onAction: ((Action) -> Void)?

    private static let texts: [(CGFloat, String, String)] = [
        (148, "Thử một link trước nhé", "Copy link mẫu này rồi nhìn lên notch."),
        (272, "Bấm link là vào thẳng Figma", "macOS sẽ hỏi đổi trình duyệt mặc định. FigDrop chỉ đứng ra chia link, không thay trình duyệt của bạn."),
        (236, "Lỡ mở trên web cũng kéo về được", "Khi tab đang mở là file Figma, giọt kính sẽ hỏi bạn có chuyển sang app không."),
        (286, "Xong, dùng được rồi", "Muốn đổi lại thì bấm icon mắt xích trên thanh menu."),
    ]

    override var isFlipped: Bool { true }

    init(step: Int, states: [Bool]) {
        let (height, title, body) = Self.texts[step]
        let w: CGFloat = 420
        super.init(frame: NSRect(x: 0, y: 0, width: w, height: height))

        label(title, 18, .semibold, NSRect(x: 20, y: 16, width: w - 110, height: 24))
        let tall = step == 1 || step == 2
        let text = NSTextField(wrappingLabelWithString: body)
        text.font = .systemFont(ofSize: 14)
        text.textColor = NSColor(white: 1, alpha: 0.9)
        text.isSelectable = false
        text.frame = NSRect(x: 18, y: 43, width: w - 36, height: tall ? 40 : 20)
        addSubview(text)

        var x = w - 20
        for i in (0..<4).reversed() {
            let size: CGFloat = i == step ? 18 : 7
            x -= size
            plate(NSRect(x: x, y: 25, width: size, height: 7), 3.5, i == step ? 1 : 0.32)
            x -= 5
        }

        let y: CGFloat = tall ? 95 : 75
        let rows: CGFloat = step == 1 ? 2 : (step == 3 ? 3 : 1)
        plate(NSRect(x: 20, y: y, width: w - 40, height: rows * 38 + 6), 16, 0.12)
        for i in 1..<max(2, Int(rows)) where rows > 1 {
            plate(NSRect(x: 34, y: y + 3 + CGFloat(i) * 38, width: w - 68, height: 1), 0.5, 0.16)
        }

        switch step {
        case 0:
            icon("link", y + 3)
            label("figma.com/design/link-mau", 14, .regular, NSRect(x: 62, y: y + 12, width: 230, height: 20))
            button("Copy", true, right: w - 30, y: y + 7, height: 30, .tryLink)
        case 1:
            for (i, row) in [("square.and.pencil", "Link Figma", "Figma desktop"), ("globe", "Link khác", "Trình duyệt cũ")].enumerated() {
                let top = y + 3 + CGFloat(i) * 38
                icon(row.0, top)
                label(row.1, 14, .regular, NSRect(x: 62, y: top + 9, width: 140, height: 20))
                label(row.2, 14, .semibold, NSRect(x: 200, y: top + 9, width: w - 234, height: 20)).alignment = .right
            }
        case 2:
            icon("globe", y + 3)
            label("Chỉ đọc địa chỉ tab, không lưu, không gửi đi", 14, .regular, NSRect(x: 62, y: y + 12, width: w - 96, height: 20))
        default:
            for (i, name) in ["Bấm link mở thẳng Figma", "Nhận ra file trên web", "Tự chạy khi mở máy"].enumerated() {
                let row = SwitchRow(name, on: states[i], frame: NSRect(x: 20, y: y + 3 + CGFloat(i) * 38, width: w - 40, height: 38))
                row.onFlip = { [weak self] in self?.onAction?(.toggle(i)) }
                addSubview(row)
            }
        }

        if tall {
            let left = button(step == 1 ? "Bật" : "Cho phép", true, right: w - 20, y: height - 54, height: 38, .allow)
            button("Để sau", false, right: left - 8, y: height - 54, height: 38, .later)
        } else if step == 3 {
            button("Bắt đầu dùng", true, right: w - 20, y: height - 54, height: 38, .done)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @discardableResult
    private func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight, _ frame: NSRect) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = .white
        field.lineBreakMode = .byTruncatingTail
        field.frame = frame
        addSubview(field)
        return field
    }

    private func plate(_ frame: NSRect, _ radius: CGFloat, _ alpha: CGFloat) {
        let view = NSView(frame: frame)
        view.wantsLayer = true
        view.layer?.cornerRadius = radius
        view.layer?.cornerCurve = .continuous
        view.layer?.backgroundColor = NSColor(white: 1, alpha: alpha).cgColor
        addSubview(view)
    }

    private func icon(_ name: String, _ top: CGFloat) {
        let view = NSImageView(frame: NSRect(x: 30, y: top + 7, width: 24, height: 24))
        view.unregisterDraggedTypes()
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
        view.contentTintColor = .white
        view.imageScaling = .scaleNone
        addSubview(view)
    }

    @discardableResult
    private func button(_ title: String, _ primary: Bool, right: CGFloat, y: CGFloat, height: CGFloat, _ action: Action) -> CGFloat {
        let view = PillButton(title, primary: primary, height: height)
        view.setFrameOrigin(NSPoint(x: right - view.frame.width, y: y))
        view.onPress = { [weak self] in self?.onAction?(action) }
        addSubview(view)
        return view.frame.minX
    }
}
