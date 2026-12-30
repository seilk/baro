import AppKit

/// Something to press on the glass. The panel never has the focus, which NSButton does not like.
class Control: NSView, Hovering {
    let symbol = NSImageView()
    var onPress: () -> Void = {}
    var onHover: () -> Void = {}
    private(set) var isUnderMouse = false {
        didSet {
            guard isUnderMouse != oldValue else { return }
            needsDisplay = true
            onHover()
        }
    }
    private(set) var isPressed = false { didSet { if isPressed != oldValue { pressChanged() } } }

    init(_ size: NSSize, name: String, tip: String) {
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        symbol.frame = bounds
        addSubview(symbol)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        toolTip = tip
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
    }

    required init?(coder: NSCoder) { nil }

    var canPress: Bool { true }

    /// Gives way a little under the finger.
    func pressChanged() {
        needsDisplay = true
        let small = CATransform3D(scale: 0.88, around: middle)
        if isPressed {
            layer?.move("transform", from: CATransform3DIdentity, to: small, for: 0.1, staying: true)
        } else {
            layer?.spring("transform", from: small, to: CATransform3DIdentity, for: 0.25)
        }
    }

    var middle: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    func reset() { (isUnderMouse, isPressed) = (false, false) }

    override var wantsUpdateLayer: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseEntered(with event: NSEvent) { isUnderMouse = true }
    override func mouseExited(with event: NSEvent) { isUnderMouse = false }
    override func mouseDown(with event: NSEvent) { isPressed = canPress }
    override func mouseDragged(with event: NSEvent) { isPressed = canPress && bounds.contains(convert(event.locationInWindow, from: nil)) }

    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        isPressed = false
        onPress()
    }

    override func accessibilityPerformPress() -> Bool {
        if canPress { onPress() }
        return canPress
    }
}

/// ⏎ on a key, which says what Return does. Green when it takes what is there.
final class ReturnKey: Control {
    enum State {
        case soon  // the text is not finished yet
        case now
        case held  // Return was pressed too early, and Baro has not forgotten it
    }

    var state = State.soon {
        didSet {
            guard state != oldValue else { return }
            needsDisplay = true
            layer?.removeAllAnimations()
            if state == .now { layer?.spring("transform", from: CATransform3D(scale: 0.86, around: middle), to: CATransform3DIdentity) }
            if state == .held { layer?.add(Self.breath, forKey: "breath") }
        }
    }

    init() {
        super.init(NSSize(width: 26, height: 22), name: "Insert", tip: "Insert (Return)")
        symbol.image = Look.symbol("return", size: 10.5, weight: .semibold)
    }

    required init?(coder: NSCoder) { nil }

    override var canPress: Bool { state != .held }

    override func updateLayer() {
        (layer!.cornerRadius, layer!.cornerCurve) = (7, .continuous)
        let shade: CGFloat = isPressed ? 0.18 : isUnderMouse ? 0.08 : 0
        layer!.backgroundColor = state == .soon
            ? NSColor.labelColor.withAlphaComponent(0.07 + shade).cgColor : (Look.key.blended(withFraction: shade, of: .black) ?? Look.key).cgColor
        symbol.contentTintColor = state == .soon ? .tertiaryLabelColor : Look.onKey
    }

    private static let breath: CAAnimation = {
        let breath = CABasicAnimation(keyPath: "opacity")
        (breath.fromValue, breath.toValue, breath.duration) = (1, 0.45, 0.5)
        (breath.autoreverses, breath.repeatCount) = (true, .infinity)
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return breath
    }()
}

/// Two sheets of paper, and a tick for a moment once something was copied.
final class CopyButton: Control {
    private var rest: Timer?

    init() {
        super.init(NSSize(width: 26, height: 24), name: "Copy", tip: "Copy")
        reset()
    }

    required init?(coder: NSCoder) { nil }

    override func updateLayer() {
        (layer!.cornerRadius, layer!.cornerCurve) = (7, .continuous)
        layer!.backgroundColor = NSColor.labelColor.withAlphaComponent(isPressed ? 0.16 : isUnderMouse ? 0.08 : 0).cgColor
    }

    override func reset() {
        super.reset()
        rest?.invalidate()
        (symbol.image, symbol.contentTintColor) = (Look.symbol("square.on.square", size: 12), .secondaryLabelColor)
    }

    /// So that the user sees that something was copied.
    func confirm() {
        show("checkmark", weight: .semibold, Look.green)
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [.announcement: "Copied"])
        rest = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
            self?.show("square.on.square", weight: .medium, .secondaryLabelColor)
        }
    }

    private func show(_ name: String, weight: NSFont.Weight, _ color: NSColor) {
        rest?.invalidate()
        guard let image = Look.symbol(name, size: 12, weight: weight) else { return }
        symbol.contentTintColor = color
        if Look.isStill() { symbol.image = image } else { symbol.setSymbolImage(image, contentTransition: .replace) }
    }
}

/// A small round button on the corner of the glass, as on the notifications of macOS. Only there while the mouse is.
final class CloseButton: Control {
    init() {
        super.init(NSSize(width: 20, height: 20), name: "Close", tip: "Close (Esc)")
        symbol.image = Look.symbol("xmark", size: 8.5, weight: .bold)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer!.cornerRadius = bounds.height / 2
        layer!.backgroundColor = (Look.button.blended(withFraction: isPressed ? 0.16 : isUnderMouse ? 0.07 : 0, of: .labelColor) ?? Look.button).cgColor
        (layer!.borderWidth, layer!.borderColor) = (0.5, NSColor.black.withAlphaComponent(isDark ? 0.5 : 0.14).cgColor)
        (layer!.shadowOpacity, layer!.shadowRadius, layer!.shadowOffset) = (isDark ? 0.4 : 0.18, 3, CGSize(width: 0, height: 1))
        layer!.shadowPath = CGPath(ellipseIn: bounds, transform: nil)
        layer!.masksToBounds = false
        symbol.contentTintColor = isUnderMouse ? .labelColor : .secondaryLabelColor
    }

    /// Swells out of the corner, and sinks back into it.
    var isShown = false {
        didSet {
            guard isShown != oldValue, let layer else { return }
            let now = isHidden ? nil : layer.presentation()  // it may still be on its way
            let small = CATransform3D(scale: 0.4, around: middle)
            layer.removeAllAnimations()
            if isShown {
                isHidden = false
                layer.move("opacity", from: now?.opacity ?? 0, to: 1, for: 0.12)
                layer.spring("transform", from: now?.transform ?? small, to: CATransform3DIdentity, for: 0.28, bounce: 0.3)
            } else if Look.isStill() {
                isHidden = true
            } else {
                CATransaction.begin()
                CATransaction.setCompletionBlock { [weak self] in if self?.isShown == false { self?.isHidden = true } }
                layer.move("opacity", from: now?.opacity ?? 1, to: 0, for: 0.18, by: Look.away, staying: true)
                layer.move("transform", from: now?.transform ?? CATransform3DIdentity, to: small, for: 0.2, by: Look.away, staying: true)
                CATransaction.commit()
            }
        }
    }

    /// Gone at once.
    override func reset() {
        super.reset()
        isShown = false
        isHidden = true
        layer?.removeAllAnimations()
    }
}
