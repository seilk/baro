import AppKit

/// A window that is a piece of glass. It never takes the focus, so typing goes on as if it were not there.
final class Glass: NSPanel {
    let content = Hoverable()  // what is on the glass
    let close = CloseButton()
    private let glass: NSView
    private let rim = Rim()
    private let stage = Flipped()  // all of these, which move together

    static let radius: CGFloat = 13
    static let margin: CGFloat = 32  // around the glass, for its shadow

    /// Where the glass is on the screen.
    private(set) var place = NSRect.zero

    /// Clicks beside the glass go through to the app, as long as nobody ever sets `ignoresMouseEvents`, not even to false.
    init() {
        glass = Self.make(with: content)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        let canvas = Flipped()
        for view in [canvas, stage, rim, glass, content] { view.wantsLayer = true }
        content.clipsToBounds = true  // so that a growing glass uncovers its text
        for view in [rim, glass, close] { stage.addSubview(view) }
        canvas.addSubview(stage)
        contentView = canvas
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false  // the rim has it, because the one of the window does not move with the glass
        hidesOnDeactivate = false
        allowsToolTipsWhenApplicationIsInactive = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        for view in [content, close] as [Hovering] { view.onHover = { [weak self] in self?.hoverChanged() } }
    }

    /// The glass of macOS 26, or the frosted one from before. By name, because older Command Line Tools do not know it.
    private static func make(with content: NSView) -> NSView {
        if let liquid = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glass = liquid.init(frame: .zero)
            glass.setValue(radius, forKey: "cornerRadius")
            glass.setValue(Look.frost, forKey: "tintColor")
            glass.setValue(content, forKey: "contentView")
            return glass
        }
        let glass = NSVisualEffectView()
        (glass.material, glass.blendingMode, glass.state) = (.popover, .behindWindow, .active)
        let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) {
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        glass.maskImage = mask
        glass.addSubview(content)
        return glass
    }

    /// macOS turns glass grey in windows without the focus, and this one never has it.
    @objc func _hasActiveAppearance() -> Bool { true }

    // MARK: - Place

    private var home = NSPoint.zero  // where the window was put

    /// How far the user has dragged the glass from there.
    var moved: NSSize { NSSize(width: frame.minX - home.x, height: frame.maxY - home.y) }

    /// `reach` is what the glass may fly to. A glass that is there already grows or shrinks to its new size, and whatever
    /// `arrange` moves goes along.
    func put(at place: NSRect, reach: NSRect = .null, arrange: () -> Void) {
        let isMoving = isVisible && !isLeaving && !Look.isStill() && place.size != self.place.size
        let now = isMoving ? convertToScreen(glass.convert(glass.bounds, to: nil)) : place  // it may still be on its way
        let outer = place.union(reach).union(now).insetBy(dx: -Self.margin, dy: -Self.margin).integral
        func inside(_ place: NSRect) -> NSRect {
            NSRect(x: place.minX - outer.minX, y: outer.maxY - place.maxY, width: place.width, height: place.height)
        }
        let (old, new) = (inside(now), inside(place))
        self.place = place
        if frame != outer { setFrame(outer, display: false) }
        home = NSPoint(x: frame.minX, y: frame.maxY)
        if stage.frame.size != outer.size { (stage.frame, rim.frame) = (NSRect(origin: .zero, size: outer.size), NSRect(origin: .zero, size: outer.size)) }
        guard isMoving else {
            if glass.frame != new { resize(to: new) }
            return arrange()
        }
        resize(to: old)  // where it still is, in the new window
        rim.move(from: old, to: new, for: 0.22)
        NSAnimationContext.runAnimationGroup { context in
            (context.duration, context.timingFunction, context.allowsImplicitAnimation) = (0.22, Look.out, true)
            resize(to: new)
            arrange()
        }
    }

    private func resize(to inner: NSRect) {
        (glass.frame, rim.inner) = (inner, inner)
        let corner = Self.radius * (1 - sqrt(0.5))  // the middle of the round corner
        close.setFrameOrigin(NSPoint(x: inner.minX + corner - close.frame.width / 2, y: inner.minY + corner - close.frame.height / 2))
        content.frame = glass.bounds
        glass.layoutSubtreeIfNeeded()  // what the glass has inside follows at once, so that clicks arrive
    }

    // MARK: - Motion

    private var layer: CALayer { stage.layer! }
    private var isLeaving = false
    private var isUpwards = false
    var isOpen: Bool { isVisible && !isLeaving }

    /// Grows out of the corner next to the text.
    func open(upwards: Bool) {
        let wasOpen = isOpen
        if isLeaving { stop() }
        isUpwards = upwards
        orderFrontRegardless()
        guard !wasOpen else { return }
        resting = Self.mouse()
        for view in [content, close] as [Hovering] { view.reset() }
        layer.move("opacity", from: 0, to: 1, for: 0.12)
        layer.spring("transform", from: CATransform3D(scale: 0.94, around: corner), to: CATransform3DIdentity)
    }

    private var corner: CGPoint { CGPoint(x: glass.frame.minX, y: isUpwards ? glass.frame.maxY : glass.frame.minY) }

    /// Sinks back into that corner. `isGone` is for what has to wait until nobody sees it.
    func leave(isGone: @escaping () -> Void) {
        guard isOpen else { return }
        let now = layer.presentation()  // it may only just be opening
        go(isGone) {
            layer.move("opacity", from: now?.opacity ?? 1, to: 0, for: 0.16, by: Look.away, staying: true)
            layer.move("transform", from: now?.transform ?? CATransform3DIdentity, to: CATransform3D(scale: 0.95, around: corner), for: 0.16, by: Look.away, staying: true)
        }
    }

    /// The text has just been inserted. The glass settles on it and melts away. `line` is where the text begins in the app,
    /// `start` where it begins on the glass, and `scale` its size there.
    func land(on line: NSRect, from start: NSPoint, scale: CGFloat, isGone: @escaping () -> Void) {
        guard isOpen else { return }
        let from = CGPoint(x: glass.frame.minX + start.x, y: glass.frame.minY + start.y)
        let shift = CGPoint(x: line.minX - frame.minX - from.x * scale, y: frame.maxY - line.midY - from.y * scale)
        go(isGone) {
            layer.move("transform", from: CATransform3DIdentity, to: CATransform3D(scale: scale, shift: shift), for: 0.22, staying: true)
            layer.move("opacity", from: 1, to: 0, after: 0.08, for: 0.18, by: Look.away, staying: true)
        }
    }

    private func go(_ isGone: @escaping () -> Void, motion: () -> Void) {
        let end = { [weak self] in
            self?.stop()
            self?.orderOut(nil)
            isGone()
        }
        guard !Look.isStill() else { return end() }
        stop()
        isLeaving = true
        close.isShown = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in if self?.isLeaving == true { end() } }
        motion()
        CATransaction.commit()
    }

    private func stop() {
        isLeaving = false
        layer.removeAllAnimations()
    }

    // MARK: - Mouse

    private var grip: NSPoint?  // where the mouse has the glass

    /// Whatever is no word and no button moves the glass. macOS could do that as well, but not while more text comes in: it would
    /// go on with the window as it was when the mouse was pressed.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { grip = isOnContent(event.locationInWindow) ? nil : Self.mouse() }
        switch event.type {
        case .leftMouseDown where grip != nil: break
        case .leftMouseDragged where grip != nil:
            let (mouse, old) = (Self.mouse(), frame.origin)
            setFrameOrigin(NSPoint(x: old.x + mouse.x - grip!.x, y: old.y + mouse.y - grip!.y))
            grip = NSPoint(x: grip!.x + frame.minX - old.x, y: grip!.y + frame.minY - old.y)  // a window only moves by whole points
        case .leftMouseUp where grip != nil: grip = nil
        default: super.sendEvent(event)
        }
    }

    private func isOnContent(_ point: NSPoint) -> Bool {
        let view = contentView?.hitTest(point)
        return view is PanelText || view is Control
    }

    private var resting = NSPoint.zero  // where the mouse was when the glass came. If it opens under it, nobody is pointing at it.

    static var mouse: () -> NSPoint = { NSEvent.mouseLocation }

    private func hoverChanged() {
        guard isOpen else { return }
        close.isShown = (content.isUnderMouse || close.isUnderMouse) && Self.mouse() != resting
    }
}

protocol Hovering: NSView {
    var onHover: () -> Void { get set }
    func reset()
}

/// What is on the glass. Knows whether the mouse is over it.
final class Hoverable: Flipped, Hovering {
    var onHover: () -> Void = {}
    private(set) var isUnderMouse = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer!.backgroundColor = Look.veil.cgColor
        (layer!.cornerRadius, layer!.cornerCurve) = (Glass.radius, .continuous)
    }

    override func menu(for event: NSEvent) -> NSMenu? { Menu.make() }
    override func mouseEntered(with event: NSEvent) { saw(true) }
    override func mouseMoved(with event: NSEvent) { saw(true) }
    override func mouseExited(with event: NSEvent) { saw(false) }
    func reset() { isUnderMouse = false }

    private func saw(_ isInside: Bool) {
        isUnderMouse = isInside
        onHover()
    }
}

/// The fine line around the glass and its shadow, as the windows of the system have them. Nothing of it is under the glass, which
/// would show it.
private final class Rim: Flipped {
    private let line = CALayer(), outside = CAShapeLayer()

    var inner = NSRect.zero {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let shape = CGPath(roundedRect: inner, cornerWidth: Glass.radius, cornerHeight: Glass.radius, transform: nil)
            let rest = CGMutablePath()
            rest.addRect(bounds)
            rest.addPath(shape)
            (layer!.shadowPath, outside.path) = (shape, rest)
            line.frame = inner.insetBy(dx: -0.5, dy: -0.5)
            CATransaction.commit()
        }
    }

    func move(from old: NSRect, to new: NSRect, for duration: Double) {
        inner = old
        let before = (layer!.shadowPath!, outside.path!, line.position, line.bounds)
        inner = new
        layer!.move("shadowPath", from: before.0, to: layer!.shadowPath!, for: duration)
        outside.move("path", from: before.1, to: outside.path!, for: duration)
        line.move("position", from: before.2, to: line.position, for: duration)
        line.move("bounds", from: before.3, to: line.bounds, for: duration)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let isStrong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        (layer!.shadowRadius, layer!.shadowOffset, layer!.shadowOpacity) = (9, CGSize(width: 0, height: 5), isDark ? 0.4 : 0.16)
        (line.borderWidth, line.cornerRadius, line.cornerCurve) = (0.5, Glass.radius + 0.5, .continuous)
        line.borderColor = NSColor.black.withAlphaComponent(isStrong ? 0.8 : isDark ? 0.6 : 0.2).cgColor
        outside.fillRule = .evenOdd
        if line.superlayer == nil {
            layer!.addSublayer(line)
            layer!.mask = outside
        }
    }
}

class Flipped: NSView {
    override var isFlipped: Bool { true }
}
