import AppKit
import InputMethodKit

/// One per text field that is being typed in. Holds the Korean until Return turns it into English.
@objc(BaroInputController)
final class InputController: IMKInputController {
    static var translator = Translator(
        modelPath: Bundle.main.path(forResource: "model", ofType: "gguf") ?? "",
        cache: URL.cachesDirectory.appending(path: "examples.state").path)
    private static let panel = Panel()
    private static let pause = 0.15  // seconds without a key before a half-typed word is translated

    private var composer = Composer()
    private var waiting: Composer?  // Return was pressed before the English was ready
    private var korean = ""  // what `english` is, or will be, the translation of
    private var english: String?
    private var isStale = true  // `english` is still the previous version
    private var timer: Timer?

    private static let nowhere = NSRange(location: NSNotFound, length: NSNotFound)

    // MARK: - Session

    override func activateServer(_ sender: Any!) {
        (sender as? IMKTextInput)?.overrideKeyboard(withKeyboardNamed: "com.apple.keylayout.ABC")
        Self.translator.warmUp()
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
    }

    /// Focus moved, or the user clicked elsewhere: keep what the field already shows.
    override func commitComposition(_ sender: Any!) {
        guard let client = sender as? IMKTextInput ?? client() else { return }
        keepKorean(in: client)
    }

    override func composedString(_ sender: Any!) -> Any! {
        NSAttributedString(string: shownText)
    }

    override func originalString(_ sender: Any!) -> NSAttributedString! {
        NSAttributedString(string: shownText)
    }

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        for line in ["Return or Tab inserts the English", "Esc keeps the Korean", "↑ or ↓ switches the last word between 해 and go"] {
            menu.addItem(withTitle: line, action: nil, keyEquivalent: "")
        }
        return menu
    }

    // MARK: - Keys

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard event.type == .keyDown, let client = sender as? IMKTextInput else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])

        if waiting != nil {
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab: return true  // never send what has not been seen
            case kVK_Escape:
                keepKorean(in: client)
                return true
            default:
                if composer.isEmpty, Self.edits(event) { (composer, waiting) = (waiting!, nil) }
            }
        }

        if !composer.isEmpty {
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab: return insertEnglish(in: client)
            case kVK_Escape:
                keepKorean(in: client)
                return true
            case kVK_Delete: composer.deleteBackward(Self.step(modifiers))
            case kVK_ForwardDelete: composer.deleteForward()
            case kVK_LeftArrow: composer.moveLeft(Self.step(modifiers))
            case kVK_RightArrow: composer.moveRight(Self.step(modifiers))
            case kVK_Home: composer.moveLeft(.all)
            case kVK_End: composer.moveRight(.all)
            case kVK_UpArrow, kVK_DownArrow: composer.flipLastWord()
            default: return type(event, modifiers, in: client)
            }
            update(client)
            return true
        }
        return type(event, modifiers, in: client)
    }

    private func type(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags, in client: IMKTextInput) -> Bool {
        guard modifiers.isEmpty, let characters = event.characters, let first = characters.unicodeScalars.first,
            first.value >= 32, first.value != 127, !(0xF700...0xF8FF).contains(first.value)
        else {
            keepKorean(in: client)
            return false
        }
        let letter = Character(characters.lowercased())
        if ("a"..."z").contains(letter) {
            composer.press(Key(letter: letter, shift: event.modifierFlags.contains(.shift), capsLock: event.modifierFlags.contains(.capsLock)))
        } else if !composer.isEmpty || waiting != nil || Self.opensSentence(characters) {
            composer.add(characters)
        } else {
            return false
        }
        update(client)
        return true
    }

    /// 3시에 만나요: a digit or an opening quote belongs to the sentence that follows it.
    private static func opensSentence(_ characters: String) -> Bool {
        characters.allSatisfy { "0123456789\"'([".contains($0) }
    }

    private static func step(_ modifiers: NSEvent.ModifierFlags) -> Composer.Step {
        modifiers.contains(.command) ? .all : modifiers.contains(.option) ? .word : .character
    }

    private static func edits(_ event: NSEvent) -> Bool {
        [kVK_Delete, kVK_ForwardDelete, kVK_LeftArrow, kVK_RightArrow, kVK_Home, kVK_End, kVK_UpArrow, kVK_DownArrow]
            .contains(Int(event.keyCode))
    }

    // MARK: - Text field

    private var shownText: String { (waiting?.finishedText ?? "") + composer.text }

    private func update(_ client: IMKTextInput) {
        let text = shownText
        let range = NSRange(location: 0, length: text.utf16.count)
        let style = mark(forStyle: kTSMHiliteConvertedText, at: range) as? [NSAttributedString.Key: Any]
        let caret = (waiting?.finishedText ?? "").utf16.count + composer.caret
        client.setMarkedText(
            NSAttributedString(string: text, attributes: style),
            selectionRange: NSRange(location: caret, length: 0), replacementRange: Self.nowhere)
        translate(client)
    }

    /// Returns false when there was nothing to translate, so Return and Tab do their usual work.
    private func insertEnglish(in client: IMKTextInput) -> Bool {
        guard Self.hasKorean(composer.finishedText) else {
            keepKorean(in: client)
            return false
        }
        if !isStale, let english {
            finish(with: english, in: client)
        } else {
            (waiting, composer) = (composer, Composer())
            update(client)
        }
        return true
    }

    private func keepKorean(in client: IMKTextInput) {
        guard waiting != nil || !composer.isEmpty else { return }
        let text = (waiting?.finishedText ?? "") + composer.finishedText
        (waiting, composer) = (nil, Composer())
        finish(with: text, in: client)
    }

    /// Replaces the underlined text. Anything typed since Return was pressed starts the next sentence.
    private func finish(with text: String, in client: IMKTextInput) {
        if waiting == nil { composer = Composer() }
        waiting = nil
        forget()
        client.insertText(text, replacementRange: Self.nowhere)
        if !composer.isEmpty { update(client) }
    }

    // MARK: - Translation

    private func translate(_ client: IMKTextInput) {
        let text = (waiting ?? composer).finishedText.trimmingCharacters(in: .whitespaces)
        guard Self.hasKorean(text) else {
            forget()
            return
        }
        let isNew = text != korean
        if isNew { (korean, isStale) = (text, true) }
        let isWordDone = waiting != nil || composer.finishedText.last == " " || !text.last!.isLetter
        if isWordDone, isNew || timer != nil {
            ask(client)
        } else if isNew {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: Self.pause, repeats: false) { [weak self] _ in self?.ask(client) }
        }
        showPanel(client)
    }

    private func forget() {
        timer?.invalidate()
        timer = nil
        Self.translator.cancel()
        (korean, english, isStale) = ("", nil, true)
        Self.panel.hide()
    }

    private func ask(_ client: IMKTextInput) {
        timer?.invalidate()
        timer = nil
        let asked = korean
        Self.translator.translate(asked) { [weak self] in self?.received($0, for: asked, client) }
    }

    /// `asked` may be behind what has been typed by now. Then its English is shown, but never inserted.
    private func received(_ update: Translator.Update, for asked: String, _ client: IMKTextInput) {
        switch update {
        case .preview(let text):
            english = text
        case .done(let text):
            (english, isStale) = (text, asked != korean)
            if waiting != nil, !isStale { return finish(with: text, in: client) }
        case .failed:
            if waiting != nil { return keepKorean(in: client) }
            (korean, english) = ("", "Baro could not translate this. Esc keeps the Korean.")  // the next key tries again
        }
        showPanel(client)
    }

    private func showPanel(_ client: IMKTextInput) {
        var first = NSRect.zero
        var last = NSRect.zero
        client.attributes(forCharacterIndex: 0, lineHeightRectangle: &first)
        client.attributes(forCharacterIndex: max(0, shownText.utf16.count - 1), lineHeightRectangle: &last)
        if first == .zero { first = NSRect(origin: NSEvent.mouseLocation, size: NSSize(width: 1, height: 16)) }
        if last == .zero { last = first }
        Self.panel.show(english ?? "…", isReady: !isStale, first: first, last: last, level: Int(client.windowLevel()))
    }

    private static func hasKorean(_ text: String) -> Bool {
        text.contains(where: \.isHangul)
    }
}
