import AppKit

/// The text in the panel. The panel never has the focus, so this does by itself what a text view would do: dragging selects
/// whole words, a double click one word and a triple click a sentence.
final class PanelText: NSView {
    /// The mouse was let go with something selected.
    var onSelect: () -> Void = {}

    let layout = NSLayoutManager()
    let container = NSTextContainer()
    private let storage = NSTextStorage()
    private var selected = NSRange(location: 0, length: 0) { didSet { needsDisplay = true } }
    private var pressed: (point: NSPoint, block: NSRange, bySentence: Bool)?
    private var scrolling: Timer?
    private let missing = GreyLines()

    init() {
        super.init(frame: .zero)
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.lineFragmentPadding = Self.padding
        addSubview(missing)
    }

    required init?(coder: NSCoder) { nil }

    private static let padding: CGFloat = 2

    var content: NSAttributedString { storage }

    /// While the rest is still to come, grey lines take its place down to `bottom`.
    func set(_ content: NSAttributedString, until bottom: CGFloat? = nil) {
        // What is selected stays selected while the rest of a translation arrives
        let (old, new, end) = (storage.string as NSString, content.string as NSString, NSMaxRange(selected))
        if new.length < end || new.substring(to: end) != old.substring(to: end) { deselect() }
        storage.setAttributedString(content)
        missing.bottom = bottom
        needsDisplay = true
    }

    var selection: String? {
        selected.length == 0 ? nil : (storage.string as NSString).substring(with: selected)
    }

    func deselect() {
        (selected, pressed) = (NSRange(location: 0, length: 0), nil)
    }

    /// Breaks the lines for this width.
    func size(within width: CGFloat) -> NSSize {
        container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        missing.lines = storage.length == 0 ? 0 : (used.maxY / GreyLines.pitch).rounded(.up)
        return NSSize(width: ceil(used.maxX), height: ceil(used.maxY))
    }

    /// The same for any text.
    static func size(of content: NSAttributedString, within width: CGFloat) -> NSSize {
        let other = PanelText()
        other.set(content)
        return other.size(within: width)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        missing.frame = bounds
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if selected.length > 0 {
            NSColor.selectedTextBackgroundColor.setFill()
            layout.enumerateEnclosingRects(
                forGlyphRange: layout.glyphRange(forCharacterRange: selected, actualCharacterRange: nil),
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in rect.fill() }
        }
        layout.drawGlyphs(forGlyphRange: layout.glyphRange(for: container), at: .zero)
    }

    // MARK: - Mouse

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let block = block(at: point, bySentence: event.clickCount > 2)
        pressed = (point, block, event.clickCount > 2)
        selected = event.clickCount > 1 ? block : NSRange(location: 0, length: 0)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard selected.length > 0 || hypot(point.x - pressed.point.x, point.y - pressed.point.y) > 3 else { return }
        scrolling?.invalidate()
        if select(to: event) {
            // Past the edge it goes on, even when the mouse stands still
            scrolling = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
                if self?.select(to: event) != true { timer.invalidate() }
            }
        }
    }

    /// Returns whether the text scrolled.
    private func select(to event: NSEvent) -> Bool {
        guard let pressed else { return false }
        let hasScrolled = autoscroll(with: event)
        let end = block(at: convert(event.locationInWindow, from: nil), bySentence: pressed.bySentence)
        selected = trim(NSUnionRange(pressed.block, end), of: .whitespacesAndNewlines)
        return hasScrolled
    }

    override func mouseUp(with event: NSEvent) {
        if pressed != nil, selected.length > 0 { onSelect() }
        pressed = nil
    }

    // MARK: - Blocks

    /// The word or the sentence at a point. macOS takes "decoding은" and "state-of-the-art" for several words, so here a
    /// word is what stands between two spaces, without the punctuation around it unless the mouse is on that.
    private func block(at point: NSPoint, bySentence: Bool) -> NSRange {
        let string = storage.string as NSString
        guard string.length > 0 else { return NSRange(location: 0, length: 0) }
        let index = min(layout.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: nil), string.length - 1)
        if bySentence {
            var found = NSRange(location: index, length: 0)
            let paragraph = string.paragraphRange(for: found)
            string.enumerateSubstrings(in: paragraph, options: [.bySentences, .substringNotRequired]) { _, range, _, stop in
                if NSLocationInRange(index, range) { (found, stop.pointee) = (range, true) }
            }
            return trim(found, of: .whitespacesAndNewlines)
        }
        let space = CharacterSet.whitespacesAndNewlines
        let before = string.rangeOfCharacter(from: space, options: .backwards, range: NSRange(location: 0, length: index + 1))
        let after = string.rangeOfCharacter(from: space, range: NSRange(location: index, length: string.length - index))
        let first = before.location == NSNotFound ? 0 : NSMaxRange(before)
        let last = after.location == NSNotFound ? string.length : after.location
        guard first < last else { return NSRange(location: index, length: 0) }  // on a space
        let word = NSRange(location: first, length: last - first)
        let bare = trim(word, of: .punctuationCharacters)
        return NSLocationInRange(index, bare) ? bare : word
    }

    private func trim(_ range: NSRange, of characters: CharacterSet) -> NSRange {
        let string = storage.string as NSString
        let first = string.rangeOfCharacter(from: characters.inverted, range: range)
        let last = string.rangeOfCharacter(from: characters.inverted, options: .backwards, range: range)
        return first.location == NSNotFound ? range : NSUnionRange(first, last)
    }
}

/// Lines of text that are still to come. They breathe slowly, so that a wait does not look like the end.
private final class GreyLines: NSView {
    var lines: CGFloat = 0 { didSet { needsDisplay = true } }  // that are already there
    var bottom: CGFloat? {
        didSet {
            isHidden = bottom == nil
            needsDisplay = true
        }
    }

    static let pitch: CGFloat = 20  // from one line of text to the next

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        let breath = CABasicAnimation(keyPath: "opacity")
        (breath.fromValue, breath.toValue, breath.duration) = (1, 0.45, 0.9)
        (breath.autoreverses, breath.repeatCount) = (true, .infinity)
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer!.add(breath, forKey: "breath")
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let bottom else { return }
        NSColor.quaternaryLabelColor.setFill()
        let all = (bottom / Self.pitch).rounded(.up)
        for line in stride(from: lines, to: all, by: 1) {
            let width = (bounds.width - 4) * (line == all - 1 && all > 1 ? 0.6 : 1)
            NSBezierPath(roundedRect: NSRect(x: 2, y: line * Self.pitch + 4.5, width: width, height: 9), xRadius: 4.5, yRadius: 4.5).fill()
        }
    }
}
