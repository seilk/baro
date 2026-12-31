import AppKit

/// Shows a translation on a piece of glass next to the text it is about.
final class Panel {
    enum Owner { case typing, highlight }

    /// Whether Return puts the text in the place of the original.
    enum Insertion {
        case never  // the original cannot be changed
        case soon  // the text is not finished yet
        case held  // the same, and Return was pressed already
        case now
    }

    /// Where the text starts and ends on screen, and the window level of its app.
    struct Place {
        var first: NSRect
        var last: NSRect
        var level = 0
        var isWhole = false  // the two span the whole text, so that the panel can go next to it
        var isWindow = false  // they are only the window that the text is in
        var isGuess = false  // only the first is certain
    }

    private(set) var owner: Owner?

    private let sheet = Sheet()
    var window: Glass { sheet.glass }

    var onReturn: () -> Void = {}  // the user clicked on the key
    var onClose: () -> Void = {}

    private var width: CGFloat = 0  // only grows while the user types, so nothing jitters
    private var isAbove: Bool?
    private var spot: Spot?
    private var moved = NSSize.zero  // how far the user had dragged the panel when it was shown last
    private var copyable: String?  // what the button copies when nothing is selected
    private var copied = 0  // the state of the clipboard after that
    private var copying: Timer?  // once the app has

    private static let widest: CGFloat = 460

    static var clipboard = NSPasteboard.general

    init() {
        sheet.text.onSelect = { [weak self] in self?.copy() }
        sheet.copyButton.onPress = { [weak self] in self?.copy() }
        sheet.returnKey.onPress = { [weak self] in self?.onReturn() }
        sheet.glass.close.onPress = { [weak self] in self?.onClose() }
    }

    // MARK: - What to show

    /// The English of what is being typed, below the text if there is space. Empty as long as there is none yet.
    func showTyping(_ content: NSAttributedString, insertion: Insertion, notice: Notice?, at place: Place) {
        begin(.typing, insertion: insertion, notice: notice, copying: nil)
        sheet.margins = NSEdgeInsets(top: 8, left: 13, bottom: 8, right: insertion == .never ? 13 : 7 + sheet.returnKey.frame.width + 10)
        sheet.text.set(content, isComing: insertion == .soon || insertion == .held)
        let size = sheet.size(within: Self.widest)
        width = max(width, size.width)
        let screen = Self.screen(of: place)
        let below = place.last.minY - Spot.gap - screen.minY
        let above = screen.maxY - place.first.maxY - Spot.gap
        let isAbove = isAbove ?? (below < 90 && above > below)  // decided once, so that it does not change sides halfway through
        self.isAbove = isAbove
        let height = min(size.height, max(min(isAbove ? above : below, screen.height * 0.6), 90))
        let x = max(min(place.first.minX - sheet.margins.left, screen.maxX - width - 8), screen.minX + 8)
        let y = isAbove ? place.first.maxY + Spot.gap : place.last.minY - Spot.gap - height
        let frame = NSRect(x: x, y: min(max(y, screen.minY), screen.maxY - height), width: width, height: height)
        sheet.show(in: frame.offsetBy(dx: moved.width, dy: moved.height), reach: place.first, level: place.level, upwards: isAbove)
    }

    /// The translation of a highlighted text. While it is still coming in, `guess` is what it may look like when it is finished,
    /// and the panel opens at that size. `copying` is for the copy button.
    func showTranslation(
        _ content: NSAttributedString, guess: NSAttributedString?, insertion: Insertion, copying: String?, notice: Notice?, at place: Place
    ) {
        begin(.highlight, insertion: insertion, notice: notice, copying: copying)
        let right = 8 + sheet.copyButton.frame.width + (insertion == .never ? 0 : sheet.returnKey.frame.width + 4) + 8
        if spot == nil {
            let (whole, screen) = (guess ?? content, Self.screen(of: place))
            sheet.margins = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: right)
            spot = Spot(at: place, indent: 16, on: screen) { sheet.size(of: whole, within: $0).height }
            sheet.expected = sheet.size(of: whole, within: spot!.width)
        }
        let spot = spot!
        sheet.text.set(content, isComing: guess != nil)
        var size = sheet.size(within: spot.width)
        if guess != nil { size = NSSize(width: max(size.width, sheet.expected.width), height: max(size.height, sheet.expected.height)) }
        let isLine = size.height - sheet.noteHeight <= 24 + Look.Line.reading.height
        // One line can be narrower, and lower
        if isLine { (sheet.margins.top, sheet.margins.bottom, size.height) = (7, 6, size.height - 11) }
        let height = min(size.height, spot.limit)
        let frame = NSRect(
            x: spot.x + moved.width, y: spot.top(for: height) + moved.height - height, width: isLine ? size.width : spot.width, height: height)
        sheet.show(in: frame, reach: insertion == .never ? .null : place.first, level: place.level, upwards: frame.minY > place.first.maxY)
        if isLine { (sheet.margins.top, sheet.margins.bottom) = (12, 12) }
    }

    /// Only the owner can take the panel away.
    func hide(for owner: Owner) {
        if self.owner == owner { hide() }
    }

    private func hide() {
        sheet.close()
        forget()
    }

    /// The text has taken the place of `original`, so the glass settles there and melts away.
    func land(for owner: Owner, on place: Place?, original: String) {
        guard self.owner == owner else { return }
        guard let place, place.first.height > 4, hypot(shift.width, shift.height) < 4 else { return hide() }
        // How large the letters are in the app: from the width of the original, or else from the height of its line
        let count = original.utf16.count
        var scale = place.first.height / 17
        if owner == .typing, count > 2, abs(place.first.midY - place.last.midY) < 2 {
            let width = Look.typeset((original as NSString).substring(to: count - 1), .typing).size().width
            if width > 0, place.last.minX > place.first.minX { scale = (place.last.minX - place.first.minX) / width }
        }
        sheet.land(on: place.first, scale: max(0.7, min(scale, 1.4)))
        forget()
    }

    private func forget() {
        copying?.invalidate()
        (owner, width, isAbove, spot, moved, copyable) = (nil, 0, nil, nil, .zero, nil)
    }

    private func begin(_ owner: Owner, insertion: Insertion, notice: Notice?, copying: String?) {
        if self.owner != owner { hide() }
        self.owner = owner
        copyable = copying
        if sheet.glass.isOpen { moved = shift }
        sheet.begin(insertion: insertion, notice: notice, canCopy: copying != nil)
    }

    /// How far the panel is from where it would be.
    private var shift: NSSize { NSSize(width: moved.width + sheet.glass.moved.width, height: moved.height + sheet.glass.moved.height) }

    private static func screen(of place: Place) -> NSRect {
        (NSScreen.screens.first { $0.frame.contains(place.last.origin) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }

    // MARK: - Copying

    /// Copies what is selected, or else the whole translation.
    private func copy() {
        guard let string = sheet.text.selection ?? copyable else { return }
        Self.clipboard.clearContents()
        Self.clipboard.setString(string, forType: .string)
        (copied, Selection.userCopied) = (Self.clipboard.changeCount, Date())
        Log.session.info("copied \(string.count) characters")
        sheet.copyButton.confirm()
    }

    /// The user pressed ⌘C with something selected in here. The panel does not have the focus, so the app in front copies its
    /// own text. That may take a moment, and then what is selected here takes its place.
    func copyAfterApp() {
        guard sheet.text.selection != nil else { return }
        let end = Date() + 1
        copying?.invalidate()
        copying = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] timer in
            let isDone = Self.clipboard.changeCount != self?.copied
            if isDone { self?.copy() }
            if isDone || Date() > end { timer.invalidate() }
        }
    }
}
