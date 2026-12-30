import AppKit
import InputMethodKit

/// Korean that the app took out of Baro's hands: a click, a page that redrew itself, a window that came and went.
/// It is plain text now, but while the caret is at it, its translation is still one key away.
struct Kept {
    private(set) var text: String  // exactly as the field got it
    private(set) var composer: Composer  // as it was typed, so that a half-typed syllable can go on
    let place: Panel.Place?  // where it was on the screen
    let app: String?
    let date = Date()
    var start: Int?  // where it was in the field
    var length = 0  // of all that is in the field
    var wantsEnglish = false  // Return was pressed, and the English was on its way
    var maybeSent = false  // by a click or a shortcut
    private var maybeEdited = false  // by a shortcut

    private static let lifetime = 180.0  // seconds
    private static let longestPaste = 300

    init(text: String, composer: Composer, place: Panel.Place?, app: String?, start: Int?, wantsEnglish: Bool) {
        (self.text, self.composer, self.place, self.app, self.start, self.wantsEnglish) = (text, composer, place, app, start, wantsEnglish)
    }

    /// The app is about to get this key. A shortcut may do anything with the text, unless it is one for editing.
    mutating func expect(_ event: NSEvent) {
        guard !event.modifierFlags.isDisjoint(with: [.command, .control]), EditingKey(event) == nil else { return }
        let command = event.modifierFlags.contains(.command) ? Int(event.keyCode) : nil
        switch command {
        case kVK_ANSI_A, kVK_ANSI_C: break
        case kVK_ANSI_X, kVK_ANSI_V, kVK_ANSI_Z: maybeEdited = true
        default: maybeSent = true
        }
    }

    /// Whether the text may have been sent, in an app that cannot tell. Chromium goes on about the old text after a page
    /// has cleared its field, and says nothing after a page has moved the caret. It never knows how long the text is, which
    /// gives it away.
    func isLost(in client: IMKTextInput) -> Bool {
        guard maybeSent, client.bundleIdentifier() == app else { return false }
        let caret = client.selectedRange().location
        return caret != NSNotFound && client.length() < caret
    }

    /// Where the text is now, if the caret touches it, or if some of it is selected.
    func range(in client: IMKTextInput) -> NSRange? {
        guard -date.timeIntervalSinceNow < Self.lifetime, client.bundleIdentifier() == app, !isLost(in: client) else { return nil }
        let selection = client.selectedRange()
        guard selection.location != NSNotFound else { return nil }
        if selection.length > 0 {
            guard let range = around(selection.location, in: client), NSMaxRange(selection) <= NSMaxRange(range) else { return nil }
            return range
        }
        let (caret, length) = (selection.location, text.utf16.count)
        let isUpToDate = client.length() >= caret
        if caret >= length {
            let range = NSRange(location: caret - length, length: length)
            let isRead = Self.field(client, reads: text, at: range)
            let isLikely = !maybeEdited && start ?? range.location == range.location && (isRead == nil || !isUpToDate)
            if isRead == true || isLikely && isBehind(in: client) { return range }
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

    /// The same text after a cut, a paste or undo in the app has changed a part of it. The caret is right behind the change.
    func changed(in client: IMKTextInput) -> Kept? {
        let selection = client.selectedRange()
        guard let start, maybeEdited || client.length() != length, client.bundleIdentifier() == app, !isLost(in: client),
            selection.length == 0, selection.location != NSNotFound, selection.location >= start,
            selection.location - start <= text.utf16.count + Self.longestPaste
        else { return nil }
        let caret = selection.location
        var actual = NSRange(location: NSNotFound, length: 0)
        let before = caret == start ? "" : client.string(from: NSRange(location: start, length: caret - start), actualRange: &actual) ?? ""
        guard before.utf16.count == caret - start, !before.contains(where: \.isNewline) else { return nil }
        let same = zip(Self.plain(before), Self.plain(text)).prefix { $0 == $1 }.count
        var after = text.dropFirst(same)
        while !after.isEmpty, Self.field(client, reads: String(after), at: NSRange(location: caret, length: after.utf16.count)) != true { after = after.dropFirst() }
        guard same + after.count >= (text.count + 1) / 2, before + after != text else { return nil }  // or it is something else
        var changed = self
        (changed.text, changed.composer) = (before + after, Composer(before: before, after: String(after)))
        (changed.maybeEdited, changed.length) = (false, client.length())
        return changed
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
    func composer(caret: Int, selected: Int) -> Composer {
        if caret == composer.finishedCaret, selected == 0 { return composer }
        func index(_ offset: Int) -> String.Index { text.utf16.index(text.startIndex, offsetBy: min(max(0, offset), text.utf16.count)) }
        let (start, end) = (index(caret), index(caret + selected))
        return Composer(before: String(text[..<start]), after: String(text[start...]), selected: text[start..<end].count)
    }

    /// Browsers only tell what is within a hundred characters of the caret, so a part that fits is enough. Nil when the
    /// app does not tell anything.
    static func field(_ client: IMKTextInput, reads text: String, at range: NSRange) -> Bool? {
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
