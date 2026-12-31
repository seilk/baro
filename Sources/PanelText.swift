import AppKit

/// The text on the glass. The panel never has the focus, so this does by itself what a text view would do: dragging selects
/// whole words, a double click one word and a triple click a sentence. Dragging where no words are moves the panel.
final class PanelText: Flipped, NSLayoutManagerDelegate {
    /// The mouse was let go with something selected.
    var onSelect: () -> Void = {}

    let layout = NSLayoutManager()
    let container = NSTextContainer()
    private let storage = NSTextStorage()
    private var selected = NSRange(location: 0, length: 0) { didSet { needsDisplay = true } }
    private var pressed: (point: NSPoint, block: NSRange, bySentence: Bool)?
    private var scrolling: Timer?
    private let cursor = CALayer()  // where more text is about to come
    private var rule: CGFloat?  // a fine line above the terms

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        layout.delegate = self
        container.lineFragmentPadding = 0
        (cursor.isHidden, cursor.cornerRadius, cursor.anchorPoint) = (true, 1, .zero)
        cursor.bounds.size = NSSize(width: 2, height: 16)
        layer!.addSublayer(cursor)
    }

    required init?(coder: NSCoder) { nil }

    var content: NSAttributedString { storage }

    /// `isComing`: this is not all of it yet. A cursor blinks where the rest will be.
    func set(_ content: NSAttributedString, isComing: Bool = false) {
        let isNew = !storage.isEqual(to: content)
        if isNew {
            // What is selected stays selected while the rest of a translation arrives
            let (old, new, end) = (storage.string as NSString, content.string as NSString, max(NSMaxRange(selected), pressed.map { NSMaxRange($0.block) } ?? 0))
            if new.length < end || new.substring(to: end) != old.substring(to: end) { deselect() }
            rule = nil
            if content.length > 0, window?.isVisible == true, !Look.isStill() {
                let change = CATransition()
                (change.type, change.duration) = (.fade, 0.15)
                layer!.add(change, forKey: "change")
            }
            storage.setAttributedString(content)
            needsDisplay = true
        }
        if isNew || cursor.isHidden == isComing { blink(isComing) }
    }

    /// As in any text field, the cursor stands still for a moment after each change, and then it blinks.
    private func blink(_ isOn: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursor.isHidden = !isOn
        cursor.removeAllAnimations()
        if isOn, !Look.isStill() {
            let blink = CAKeyframeAnimation(keyPath: "opacity")
            (blink.values, blink.keyTimes) = ([1, 1, 0, 0, 1], [0, 0.5, 0.6, 0.9, 1])
            (blink.duration, blink.repeatCount) = (1.1, .infinity)
            cursor.add(blink, forKey: "blink")
        }
        CATransaction.commit()
    }

    var selection: String? {
        selected.length == 0 ? nil : (storage.string as NSString).substring(with: selected)
    }

    func deselect() {
        (selected, pressed) = (NSRange(location: 0, length: 0), nil)
    }

    // MARK: - Lines

    /// Breaks the lines for this width.
    func size(within width: CGFloat) -> NSSize {
        if container.size.width != width { container.size = NSSize(width: width, height: .greatestFiniteMagnitude) }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        if !cursor.isHidden { placeCursor() }
        return NSSize(width: ceil(used.maxX), height: ceil(max(used.maxY, storage.length == 0 ? Look.Line.typing.height : 0)))
    }

    /// How high the last line is.
    var lastLine: CGFloat {
        guard storage.length > 0, let line = storage.attribute(Look.Line.key, at: storage.length - 1, effectiveRange: nil) as? Look.Line else {
            return Look.Line.typing.height
        }
        return line.height
    }

    /// The same for any text.
    static func size(of content: NSAttributedString, within width: CGFloat) -> NSSize {
        let other = PanelText()
        other.set(content)
        return other.size(within: width)
    }

    private func placeCursor() {
        let count = layout.numberOfGlyphs
        let last = count == 0 ? NSRect(x: -1, y: 0, width: 0, height: Look.Line.typing.height) : layout.lineFragmentUsedRect(forGlyphAt: count - 1, effectiveRange: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursor.position = NSPoint(x: last.maxX + 1, y: (last.midY - cursor.bounds.height / 2).rounded())
        CATransaction.commit()
    }

    func layoutManager(
        _ manager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>, lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>, in container: NSTextContainer, forGlyphRange range: NSRange
    ) -> Bool {
        let index = manager.characterIndexForGlyph(at: range.location)
        guard let line = storage.attribute(Look.Line.key, at: index, effectiveRange: nil) as? Look.Line else { return false }
        let isFirst = index == 0 || (storage.string as NSString).character(at: index - 1) == 10
        let before = isFirst && rect.pointee.minY > 0 ? line.before : 0
        if before > 0 { rule = rect.pointee.minY + (before / 2).rounded() }
        (rect.pointee.size.height, used.pointee.size.height) = (before + line.height, before + line.height)
        baselineOffset.pointee = before + line.baseline
        return true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let visible = layout.glyphRange(forBoundingRect: dirtyRect, in: container)
        if selected.length > 0 {
            Look.selection.setFill()
            layout.enumerateEnclosingRects(
                forGlyphRange: layout.glyphRange(forCharacterRange: selected, actualCharacterRange: nil),
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in rect.fill() }
        }
        if let rule {
            NSColor.separatorColor.setFill()
            NSRect(x: 0, y: rule, width: bounds.width, height: 1 / (window?.backingScaleFactor ?? 2)).fill()
        }
        layout.drawGlyphs(forGlyphRange: visible, at: .zero)
        cursor.backgroundColor = Look.green.cgColor
    }

    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The mouse is only for the words. The rest of a line, the space above the terms and all that is below the text belong to the glass.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) != nil && hasText(at: convert(point, from: superview)) ? self : nil
    }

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

    private func hasText(at point: NSPoint) -> Bool {
        guard layout.numberOfGlyphs > 0 else { return false }
        let glyph = layout.glyphIndex(for: point, in: container)
        var line = layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let height = (storage.attribute(Look.Line.key, at: layout.characterIndexForGlyph(at: glyph), effectiveRange: nil) as? Look.Line)?.height ?? line.height
        (line.origin.y, line.size.height) = (line.maxY - height, height)
        return line.insetBy(dx: -5, dy: 0).contains(point)  // a selection may begin right after the last letter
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
