import Foundation
import InputMethodKit

/// Korean that the app took out of Baro's hands: a click, a page that redrew itself, a window that came and went.
/// It is plain text now, but while the caret is at it, its translation is still one key away.
struct Kept {
    let text: String  // exactly as the field got it
    let composer: Composer  // as it was typed, so that a half-typed syllable can go on
    let place: Panel.Place?  // where it was on the screen
    let app: String?
    let date = Date()
    var wantsEnglish = false  // Return was pressed, and the English was on its way
    var maybeSent = false  // by a click or a shortcut

    private static let lifetime = 180.0  // seconds

    /// Whether the text may have been sent, in an app that cannot tell. Chromium goes on about the old text after a page
    /// has cleared its field, and says nothing after a page has moved the caret. It never knows how long the text is, which
    /// gives it away.
    func isLost(in client: IMKTextInput) -> Bool {
        guard maybeSent, client.bundleIdentifier() == app else { return false }
        let caret = client.selectedRange().location
        return caret != NSNotFound && client.length() < caret
    }

    /// Where the text is now, if the caret touches it.
    func range(in client: IMKTextInput) -> NSRange? {
        guard -date.timeIntervalSinceNow < Self.lifetime, client.bundleIdentifier() == app, !isLost(in: client) else { return nil }
        let selection = client.selectedRange()
        guard selection.location != NSNotFound, selection.length == 0 else { return nil }
        let (caret, length) = (selection.location, text.utf16.count)
        let isUpToDate = client.length() >= caret
        if caret >= length {
            let range = NSRange(location: caret - length, length: length)
            let isRead = Self.field(client, reads: text, at: range)
            if isRead == true || (isRead == nil || !isUpToDate) && isBehind(in: client) { return range }
        }
        return around(caret, in: client)
    }

    /// Where the text is when the caret is in the middle of it, or right before it. What stands before the caret has to be
    /// the beginning of the text; browsers say nothing at all when asked for more than there is.
    private func around(_ caret: Int, in client: IMKTextInput) -> NSRange? {
        let text = Self.plain(text) as NSString
        let longest = min(caret, text.length)
        var actual = NSRange(location: NSNotFound, length: 0)
        let before = longest == 0 ? "" : client.string(from: NSRange(location: caret - longest, length: longest), actualRange: &actual) ?? ""
        for count in stride(from: longest, through: 0, by: -1) {
            guard Self.plain(before).hasSuffix(text.substring(to: count)) || count > before.utf16.count else { continue }
            let range = NSRange(location: caret - count, length: text.length)
            if Self.field(client, reads: self.text, at: range) == true { return range }
        }
        return nil
    }

    /// Whether a click was on the text, and not next to it.
    func covers(_ point: NSPoint) -> Bool {
        guard let area = place.map({ $0.first.union($0.last) }) else { return false }
        return NSRect(x: area.minX - 8, y: area.minY - 4, width: area.width + 40, height: area.height + 8).contains(point)
    }

    /// Whether the caret is right behind the last character on the screen.
    private func isBehind(in client: IMKTextInput) -> Bool {
        guard let end = place?.last else { return false }
        var line = NSRect.zero
        client.attributes(forCharacterIndex: 0, lineHeightRectangle: &line)
        return line.height > 1 && abs(line.midY - end.midY) < end.height / 2 && (1.5...end.height * 2.5).contains(line.minX - end.minX)
    }

    /// The text as a composition again, with the caret where the user put it.
    func composer(caret: Int) -> Composer {
        if caret == composer.finishedCaret { return composer }
        let units = text.utf16
        let index = units.index(units.startIndex, offsetBy: min(max(0, caret), units.count))
        return Composer(before: String(text[..<index]), after: String(text[index...]))
    }

    /// Browsers only tell what is within a hundred characters of the caret, so a part that fits is enough. Nil when the
    /// app does not tell anything.
    private static func field(_ client: IMKTextInput, reads text: String, at range: NSRange) -> Bool? {
        var actual = NSRange(location: NSNotFound, length: 0)
        guard let found = client.string(from: range, actualRange: &actual) ?? client.attributedSubstring(from: range)?.string,
            !found.isEmpty
        else { return nil }
        let wanted = plain(text) as NSString
        let count = found.utf16.count
        if count == wanted.length { return plain(found) == wanted as String }
        guard count >= min(40, wanted.length), actual.location != NSNotFound, actual.location >= range.location,
            actual.location - range.location + count <= wanted.length
        else { return false }
        return plain(found) == wanted.substring(with: NSRange(location: actual.location - range.location, length: count))
    }

    /// Web pages turn a space at the end of a line into one that does not break.
    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{A0}", with: " ")
    }
}
