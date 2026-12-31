import AppKit

/// Something to know about a translation, below it.
struct Notice: Equatable {
    let symbol: String
    let text: String

    /// Letsur is out of reach.
    static func offline(_ text: String) -> Notice { Notice(symbol: "icloud.slash", text: text) }
    /// Too much was selected.
    static func cut(_ text: String) -> Notice { Notice(symbol: "scissors", text: text) }
}

/// A piece of glass with a text on it. To the right of the text there are Return and copy, and below it there may be a notice.
final class Sheet {
    let glass = Glass()
    let text = PanelText()
    let copyButton = CopyButton()
    let returnKey = ReturnKey()
    private let scroll = NSScrollView()
    private let notice = NSTextField(wrappingLabelWithString: "")
    private var said: Notice?
    private let fade = CAGradientLayer()

    var margins = NSEdgeInsets()  // from the edge of the glass to the text
    var expected = NSSize.zero  // how large the glass will probably be in the end
    private(set) var noteHeight: CGFloat = 0  // with the space above it

    init() {
        scroll.documentView = text
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.wantsLayer = true
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: nil) { [weak self] _ in
            self?.fadeEdges()
        }
        notice.isSelectable = false
        for view in [scroll, notice, returnKey, copyButton] { glass.content.addSubview(view) }
    }

    func begin(insertion: Panel.Insertion, notice: Notice?, canCopy: Bool) {
        if !glass.isOpen { clear() }
        returnKey.isHidden = insertion == .never
        returnKey.state = insertion == .now ? .now : insertion == .held ? .held : .soon
        if canCopy, copyButton.isHidden, glass.isOpen { copyButton.layer?.move("opacity", from: 0, to: 1, for: 0.2) }
        copyButton.isHidden = !canCopy
        self.notice.isHidden = notice == nil
        if let notice, notice != said {
            self.notice.attributedStringValue = Self.typeset(notice)
            said = notice
        }
    }

    private static func typeset(_ notice: Notice) -> NSAttributedString {
        let (icon, style, font) = (NSTextAttachment(), NSMutableParagraphStyle(), NSFont.systemFont(ofSize: 11))
        icon.image = Look.symbol(notice.symbol, size: 11)
        style.headIndent = icon.image!.size.width + NSAttributedString(string: "  ", attributes: [.font: font]).size().width  // all lines begin below the first
        let result = NSMutableAttributedString(attachment: icon)
        result.append(NSAttributedString(string: "  " + notice.text))
        result.addAttributes(
            [.font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style], range: NSRange(location: 0, length: result.length))
        return result
    }

    // MARK: - Size

    /// How large the glass has to be for the text, when it can be this wide.
    func size(within width: CGFloat) -> NSSize { size(of: text.size(within: width - margins.left - margins.right), within: width) }

    func size(of other: NSAttributedString, within width: CGFloat) -> NSSize {
        size(of: PanelText.size(of: other, within: width - margins.left - margins.right), within: width)
    }

    private func size(of text: NSSize, within width: CGFloat) -> NSSize {
        var note = NSSize.zero
        if !notice.isHidden {
            note = notice.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width - margins.left - margins.right, height: 1000))
            note.height = ceil(note.height) + 5
        }
        noteHeight = note.height
        return NSSize(
            width: max(text.width, ceil(note.width)) + margins.left + margins.right, height: text.height + note.height + margins.top + margins.bottom)
    }

    // MARK: - Showing

    func show(in frame: NSRect, reach: NSRect = .null, level: Int, upwards: Bool) {
        let width = frame.width - margins.left - margins.right, height = frame.height - margins.top - margins.bottom - noteHeight
        let all = text.size(within: width).height
        // The scroller is at the edge of the glass, to the right of everything
        scroll.frame = NSRect(x: margins.left, y: margins.top, width: frame.width - margins.left - 2, height: height)
        scroll.hasVerticalScroller = all > height
        let size = NSSize(width: frame.width - margins.left * 2, height: all)
        if text.frame.size != size { text.frame = NSRect(origin: .zero, size: size) }
        if !notice.isHidden { notice.frame = NSRect(x: margins.left - 2, y: margins.top + height + 5, width: width + 4, height: noteHeight - 5) }
        glass.put(at: frame, reach: reach) {
            // Return and copy are in the middle of the last line
            var x = frame.width - (copyButton.isHidden && !returnKey.isHidden ? 7 : 8)
            let middle = frame.height - max(margins.bottom + (notice.isHidden ? text.lastLine : noteHeight - 5) / 2, 18)
            for view in [returnKey, copyButton] as [NSView] where !view.isHidden {
                x -= view.frame.width
                view.setFrameOrigin(NSPoint(x: x, y: (middle - view.frame.height / 2).rounded()))
                x -= 4
            }
        }
        glass.level = NSWindow.Level(max(NSWindow.Level.popUpMenu.rawValue, level + 1))
        fadeEdges()
        glass.open(upwards: upwards)
    }

    func close() {
        glass.leave { [weak self] in self?.clear() }
    }

    /// The text is in the app now, where `line` is.
    func land(on line: NSRect, scale: CGFloat) {
        text.set(text.content)
        glass.land(on: line, from: NSPoint(x: margins.left, y: margins.top + Look.Line.typing.height / 2), scale: scale) { [weak self] in self?.clear() }
    }

    private func clear() {
        text.set(NSAttributedString())
        text.frame = .zero
        for control in [returnKey, copyButton] { control.reset() }
    }

    /// Where the text goes on beyond the edge, it fades out.
    private func fadeEdges() {
        let (seen, height) = (scroll.documentVisibleRect, scroll.bounds.height)
        let (isMoreAbove, isMoreBelow) = (seen.minY > 1, seen.maxY < text.frame.height - 1)
        guard height > 0, isMoreAbove || isMoreBelow else { return scroll.layer!.mask = nil }
        let part = NSNumber(value: Double(min(28, height / 3) / height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = scroll.bounds
        (fade.startPoint, fade.endPoint) = (CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1))
        fade.locations = [0, part, NSNumber(value: 1 - part.doubleValue), 1]
        let edges = scroll.layer!.contentsAreFlipped() ? (isMoreAbove, isMoreBelow) : (isMoreBelow, isMoreAbove)
        let (solid, gone) = (NSColor.black.cgColor, NSColor.black.withAlphaComponent(0.05).cgColor)
        fade.colors = [edges.0 ? gone : solid, solid, solid, edges.1 ? gone : solid]
        scroll.layer!.mask = fade
        CATransaction.commit()
    }
}
