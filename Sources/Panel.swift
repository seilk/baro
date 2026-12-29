import AppKit

/// The English, shown just below the words it came from. It never takes focus or clicks.
final class Panel {
    private let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let card = NSBox()
    private let text = NSTextField(wrappingLabelWithString: "")
    private let returnKey = NSTextField(labelWithString: "⏎")

    private var width: CGFloat = 0  // only grows while a composition lasts, so nothing jitters
    private var isAbove: Bool?

    private static let padding = NSSize(width: 11, height: 7)
    private static let gap: CGFloat = 8  // to the line of text and its underline
    private static let keyWidth: CGFloat = 24
    private static let widest: CGFloat = 460

    init() {
        card.boxType = .custom
        card.contentViewMargins = .zero
        card.cornerRadius = 8
        card.fillColor = .controlBackgroundColor
        card.borderColor = .separatorColor

        text.font = .systemFont(ofSize: 14)
        text.isSelectable = false
        returnKey.font = .systemFont(ofSize: 13, weight: .medium)
        returnKey.alignment = .right
        card.contentView!.addSubview(text)
        card.contentView!.addSubview(returnKey)

        window.contentView = card
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    /// `isReady` means Return inserts exactly this. `first` and `last` are the lines where the composition starts and ends.
    func show(_ string: String, isReady: Bool, first: NSRect, last: NSRect, level: Int) {
        text.stringValue = string
        text.textColor = isReady ? .labelColor : .secondaryLabelColor
        returnKey.textColor = isReady ? .controlAccentColor : .quaternaryLabelColor

        let room = Self.widest - Self.padding.width * 2 - Self.keyWidth
        let size = text.sizeThatFits(NSSize(width: room, height: .greatestFiniteMagnitude))
        width = max(width, ceil(size.width) + Self.keyWidth + Self.padding.width * 2)
        let frame = NSRect(origin: .zero, size: NSSize(width: width, height: ceil(size.height) + Self.padding.height * 2))
        text.frame = NSRect(x: Self.padding.width, y: Self.padding.height, width: width - Self.padding.width * 2 - Self.keyWidth, height: ceil(size.height))
        returnKey.frame = NSRect(x: width - Self.padding.width - Self.keyWidth, y: Self.padding.height, width: Self.keyWidth, height: 17)

        window.level = NSWindow.Level(max(NSWindow.Level.popUpMenu.rawValue, level + 1))
        window.setFrame(NSRect(origin: origin(for: frame.size, first: first, last: last), size: frame.size), display: true)
        window.orderFrontRegardless()
    }

    func hide() {
        window.orderOut(nil)
        (width, isAbove) = (0, nil)
    }

    private func origin(for size: NSSize, first: NSRect, last: NSRect) -> NSPoint {
        let screen = NSScreen.screens.first { $0.frame.contains(first.origin) } ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? .zero
        // Decided once, with room for a few more lines, so the panel does not change sides halfway through
        let isAbove = isAbove ?? (last.minY - 90 < bounds.minY)
        self.isAbove = isAbove
        let y = isAbove ? first.maxY + Self.gap : last.minY - Self.gap - size.height
        let x = min(first.minX - Self.padding.width, bounds.maxX - size.width - 8)
        return NSPoint(x: max(x, bounds.minX + 8), y: min(max(y, bounds.minY), bounds.maxY - size.height))
    }
}
