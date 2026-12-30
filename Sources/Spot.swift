import AppKit

/// Where the panel goes for a highlighted text, and how wide it is. That is decided once, from a guess of how much there will
/// be to read, so that nothing moves while the translation comes in: it grows down from a fixed corner.
struct Spot {
    let x: CGFloat
    let width: CGFloat
    let limit: CGFloat  // as tall as the panel may get; longer text scrolls
    private let start: CGFloat  // the upper edge
    private let floor: CGFloat  // the text below the panel, or the end of the screen

    static let gap: CGFloat = 8  // to the line of text and its underline
    private static let usual: CGFloat = 520
    private static let widest: CGFloat = 600  // longer lines for long texts; about 42 Korean characters
    private static let narrowest: CGFloat = 380
    private static let spare: CGFloat = 57  // for two technical terms, which come last

    /// Below the text, above it or next to it. Only when there is no room anywhere does the panel cover the text. If nobody knows
    /// where the text ends, above it is better, and if it may be anywhere in a window, the panel is in the middle of that.
    init(at place: Panel.Place, indent: CGFloat, on screen: NSRect, height: (_ width: CGFloat) -> CGFloat) {
        let area = screen.insetBy(dx: 8, dy: 8).integral
        let text = place.first.union(place.last).integral
        let (below, above) = (text.minY - Self.gap, text.maxY + Self.gap)
        let (right, before) = (area.maxX - text.maxX - Self.gap, text.minX - Self.gap - area.minX)  // the room on either side
        let most = (area.height * 0.85).rounded(.down)
        var width = height(Self.usual) > 150 ? Self.widest : Self.usual
        let needed = min(height(width) + Self.spare, most)
        let left = max(area.minX, min(text.minX - indent, area.maxX - width))
        let (fitsBelow, fitsAbove) = (needed <= below - area.minY, needed <= area.maxY - above)

        let (x, top, floor, limit): (CGFloat, CGFloat, CGFloat, CGFloat)
        if place.isWindow {
            (x, top) = (max(area.minX, min(text.midX - width / 2, area.maxX - width)), min(text.midY + needed / 2, area.maxY))
            (floor, limit) = (area.minY, most)
        } else if fitsBelow, !(place.isGuess && fitsAbove) {
            (x, top, floor, limit) = (left, below, area.minY, most)
        } else if fitsAbove {
            (x, top, floor, limit) = (left, above, above, min(area.maxY - above, most))
        } else if place.isWhole, max(right, before) >= Self.narrowest {
            let isRight = right >= min(width, before)
            width = min(width, isRight ? right : before)
            (x, top, floor, limit) = (isRight ? text.maxX + Self.gap : text.minX - Self.gap - width, min(text.maxY, area.maxY), area.minY, most)
        } else {
            (x, top, floor, limit) = (left, area.minY + needed, area.minY, most)
        }
        (self.x, self.width, self.floor, self.limit) = (x, width, floor, limit)
        start = max(top, floor + min(height(width), limit))
    }

    /// The upper edge of a panel this tall. It only moves up when there is no space left below it.
    func top(for height: CGFloat) -> CGFloat { max(start, floor + height) }
}
