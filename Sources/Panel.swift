import AppKit

/// A small card next to the text it is about. It never takes focus, so typing goes on as if it were not there.
final class Panel {
    enum Owner { case typing, highlight }

    /// Whether Return puts the text in the place of the original.
    enum Insertion {
        case never  // the original cannot be changed
        case soon  // the text is not finished yet
        case now
    }

    /// Where the text starts and ends on screen, and the window level of its app.
    struct Place {
        var first: NSRect
        var last: NSRect
        var level = 0
        var isWhole = false  // the two span the whole text, so that the panel can go next to it
    }

    private(set) var owner: Owner?

    let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let card = NSBox()
    private let scroll = NSScrollView()
    private let text = PanelText()
    private let fade = CAGradientLayer()
    private let returnKey = NSTextField(labelWithString: "⏎")
    private let notice = NSTextField(wrappingLabelWithString: "")  // below the text, and never part of it
    private let button = CopyButton()
    private var copyable: String?  // what the button copies when nothing is selected
    private var copied = 0  // the state of the clipboard after that

    private var width: CGFloat = 0  // only grows while the user types, so nothing jitters
    private var isAbove: Bool?
    private var spot: Spot?
    private var expected = NSSize.zero  // of the finished text
    private var home = NSPoint.zero  // where the panel was put
    private var moved = NSSize.zero  // how far the user has dragged it from there

    private static let padding = NSSize(width: 11, height: 7)
    private static let keyWidth: CGFloat = 24
    private static let widest: CGFloat = 460

    static var clipboard = NSPasteboard.general

    init() {
        card.boxType = .custom
        card.contentViewMargins = .zero
        card.cornerRadius = 8
        card.fillColor = .controlBackgroundColor
        card.borderColor = .separatorColor

        text.onSelect = { [weak self] in self?.copy() }
        button.onPress = { [weak self] in self?.copy() }
        scroll.documentView = text
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.wantsLayer = true
        scroll.layer!.mask = fade
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: nil) { [weak self] _ in
            self?.fadeEdges()
        }
        returnKey.font = .systemFont(ofSize: 13, weight: .medium)
        returnKey.alignment = .right
        notice.isSelectable = false
        for view in [scroll, returnKey, notice, button] { card.contentView!.addSubview(view) }

        window.contentView = card
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    // MARK: - What to show

    /// The English of what is being typed. It follows the text, below it if there is space.
    func showTyping(_ content: NSAttributedString, insertion: Insertion, notice: String?, at place: Place) {
        let side = begin(.typing, insertion: insertion, notice: notice)
        text.set(content)
        let size = text.size(within: Self.widest - side)
        let note = noticeSize(within: Self.widest - side)
        width = max(width, max(size.width, note.width) + side)
        let screen = Self.screen(of: place)
        let below = place.last.minY - Spot.gap - screen.minY
        let above = screen.maxY - place.first.maxY - Spot.gap
        let isAbove = isAbove ?? (below < 90 && above > below)  // decided once, so that it does not change sides halfway through
        self.isAbove = isAbove
        let height = min(size.height + note.height + Self.padding.height * 2, max(min(isAbove ? above : below, screen.height * 0.6), 90))
        let x = max(min(place.first.minX - Self.padding.width, screen.maxX - width - 8), screen.minX + 8)
        let y = isAbove ? place.first.maxY + Spot.gap : place.last.minY - Spot.gap - height
        let frame = NSRect(x: x, y: min(max(y, screen.minY), screen.maxY - height), width: width, height: height)
        lay(out: size.height, note.height, in: frame, side: side, level: place.level)
    }

    /// The translation of a highlighted text. While it is still coming in, `guess` is what it may look like when it is finished:
    /// the panel opens at that size, with grey lines for what is missing. `copying` is for the copy button.
    func showTranslation(
        _ content: NSAttributedString, guess: NSAttributedString?, insertion: Insertion, copying: String?, notice: String?, at place: Place
    ) {
        let side = begin(.highlight, insertion: insertion, notice: notice)
        copyable = copying
        button.isEnabled = copying != nil
        if spot == nil {
            let whole = guess ?? content
            spot = Spot(at: place, indent: Self.padding.width, on: Self.screen(of: place)) {
                PanelText.size(of: whole, within: $0 - side).height + noticeSize(within: $0 - side).height + Self.padding.height * 2
            }
            expected = PanelText.size(of: whole, within: spot!.width - side)
        }
        let spot = spot!
        text.set(content, until: guess == nil ? nil : expected.height)
        var size = text.size(within: spot.width - side)
        if guess != nil { size = NSSize(width: max(size.width, expected.width), height: max(size.height, expected.height)) }
        if window.isVisible {
            moved = NSSize(width: moved.width + window.frame.minX - home.x, height: moved.height + window.frame.maxY - home.y)
        }
        let note = noticeSize(within: spot.width - side)
        let width = size.height > 30 ? spot.width : max(size.width, note.width) + side  // one line can be shorter
        let height = min(size.height + note.height + Self.padding.height * 2, spot.limit)
        let frame = NSRect(x: spot.x + moved.width, y: spot.top(for: height) + moved.height - height, width: width, height: height)
        lay(out: size.height, note.height, in: frame, side: side, level: place.level)
        if guess == nil, scroll.hasVerticalScroller { scroll.flashScrollers() }
    }

    /// Only the owner can take the panel away.
    func hide(for owner: Owner) {
        if self.owner == owner { hide() }
    }

    private func hide() {
        window.orderOut(nil)
        (owner, width, isAbove, spot, moved) = (nil, 0, nil, nil, .zero)
        text.set(NSAttributedString())
        text.frame = .zero
        button.rest()
    }

    // MARK: - Layout

    /// Returns the width that is not for the text: the margins and what is to the right of it.
    private func begin(_ owner: Owner, insertion: Insertion, notice: String?) -> CGFloat {
        if self.owner != owner { hide() }
        self.owner = owner
        returnKey.isHidden = insertion == .never
        returnKey.textColor = insertion == .now ? .controlAccentColor : .quaternaryLabelColor
        button.isHidden = owner == .typing
        self.notice.isHidden = notice == nil
        self.notice.attributedStringValue = notice.map(Self.typeset) ?? NSAttributedString()
        window.ignoresMouseEvents = owner == .typing
        return Self.padding.width * 2 + (returnKey.isHidden ? 0 : Self.keyWidth) + (button.isHidden ? 0 : Self.keyWidth)
    }

    private static func typeset(_ notice: String) -> NSAttributedString {
        let icon = NSTextAttachment()
        icon.image = NSImage(systemSymbolName: "exclamationmark.icloud", accessibilityDescription: "Notice")?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium).applying(.init(paletteColors: [.systemOrange])))
        let result = NSMutableAttributedString(attachment: icon)
        result.append(NSAttributedString(string: " " + notice))
        result.addAttributes([.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor], range: NSRange(location: 0, length: result.length))
        return result
    }

    /// With the space between it and the text.
    private func noticeSize(within width: CGFloat) -> NSSize {
        guard !notice.isHidden else { return .zero }
        let size = notice.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 1000))
        return NSSize(width: ceil(size.width), height: ceil(size.height) + 6)
    }

    private func lay(out tall: CGFloat, _ note: CGFloat, in frame: NSRect, side: CGFloat, level: Int) {
        let height = frame.height - Self.padding.height * 2 - note
        // The scroller has its place between the text and the button
        scroll.frame = NSRect(x: Self.padding.width, y: Self.padding.height + note, width: frame.width - side + 8, height: height)
        notice.frame = NSRect(x: Self.padding.width, y: Self.padding.height, width: frame.width - side, height: max(0, note - 6))
        scroll.hasVerticalScroller = tall > height
        text.frame = NSRect(x: 0, y: 0, width: frame.width - side, height: tall)
        // From the right: Return, copy
        var edge = frame.width - Self.padding.width
        for (view, shift, rise, tall) in [(returnKey, 0, 0, 17), (button, 4, -3, 24)] as [(NSView, CGFloat, CGFloat, CGFloat)] where !view.isHidden {
            edge -= Self.keyWidth
            view.frame = NSRect(x: edge + shift, y: Self.padding.height + rise, width: Self.keyWidth, height: tall)
        }
        window.level = NSWindow.Level(max(NSWindow.Level.popUpMenu.rawValue, level + 1))
        window.setFrame(frame, display: true)
        home = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.orderFrontRegardless()
        fadeEdges()
    }

    /// Where the text goes on beyond the edge, it fades out.
    private func fadeEdges() {
        let (seen, height) = (scroll.documentVisibleRect, scroll.bounds.height)
        guard height > 0 else { return }
        let part = NSNumber(value: Double(min(28, height / 3) / height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = scroll.bounds
        (fade.startPoint, fade.endPoint) = (CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1))
        fade.locations = [0, part, NSNumber(value: 1 - part.doubleValue), 1]
        let (isMoreAbove, isMoreBelow) = (seen.minY > 1, seen.maxY < text.frame.height - 1)
        let edges = scroll.layer!.contentsAreFlipped() ? (isMoreAbove, isMoreBelow) : (isMoreBelow, isMoreAbove)
        let (solid, gone) = (NSColor.black.cgColor, NSColor.black.withAlphaComponent(0.05).cgColor)
        fade.colors = [edges.0 ? gone : solid, solid, solid, edges.1 ? gone : solid]
        CATransaction.commit()
    }

    private static func screen(of place: Place) -> NSRect {
        (NSScreen.screens.first { $0.frame.contains(place.last.origin) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }

    // MARK: - Copying

    /// Copies what is selected, or else the whole translation.
    private func copy() {
        guard let string = text.selection ?? copyable else { return }
        Self.clipboard.clearContents()
        Self.clipboard.setString(string, forType: .string)
        copied = Self.clipboard.changeCount
        Log.session.info("copied \(string.count) characters")
        button.confirm()
    }

    /// The user pressed ⌘C with something selected in here. The panel does not have the focus, so the app in front copies its
    /// own text. That may take a moment, and then what is selected here takes its place.
    func copyAfterApp() {
        guard text.selection != nil else { return }
        let end = Date() + 1
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] timer in
            let isDone = Self.clipboard.changeCount != self?.copied
            if isDone { self?.copy() }
            if isDone || Date() > end { timer.invalidate() }
        }
    }

    /// For looking at the panel without a screen.
    var picture: NSBitmapImageRep? {
        card.layoutSubtreeIfNeeded()
        guard let picture = card.bitmapImageRepForCachingDisplay(in: card.bounds) else { return nil }
        card.cacheDisplay(in: card.bounds, to: picture)
        return picture
    }
}

private final class CopyButton: NSButton {
    var onPress: () -> Void = {}
    private var reset: Timer?

    init() {
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        symbolConfiguration = .init(pointSize: 12, weight: .medium)
        toolTip = "Copy"
        target = self
        action = #selector(press)
        rest()
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func show(_ symbol: String, _ color: NSColor) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Copy")
        contentTintColor = color
    }

    func rest() {
        reset?.invalidate()
        show("doc.on.doc", .secondaryLabelColor)
    }

    /// A tick for a moment, so that the user sees that something was copied.
    func confirm() {
        reset?.invalidate()
        show("checkmark", .controlAccentColor)
        reset = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in self?.rest() }
    }

    @objc private func press() { onPress() }
}
