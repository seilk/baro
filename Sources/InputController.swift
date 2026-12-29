import AppKit
import InputMethodKit

/// One per text field that is being typed in. Holds the Korean until Return turns it into English.
@objc(BaroInputController)
final class InputController: IMKInputController {
    static var translator = Translator(modelPath: Settings.model?.path ?? "", cache: Settings.cache.appending(path: "examples.state").path)
    static let panel = Panel()
    static let nowhere = NSRange(location: NSNotFound, length: NSNotFound)

    /// The controller of the field with the caret. Apps often take the caret away and give it back a moment later, and
    /// the translation has to live through that, so what it is about is shared by all controllers.
    private(set) static var active: InputController?
    private static var draft = Draft()
    private static var kept: Kept?
    private static var search: Timer?  // for the kept text
    private static var farewell: Timer?  // the caret is gone; the panel follows if it does not come back
    private static var lastClick = (date: Date.distantPast, point: NSPoint.zero)

    /// Some Korean, and its English so far.
    private struct Draft {
        var korean = ""
        var english: String?
        var isStale = true  // `english` is still that of an older version
        var notice: String?  // Letsur is out of reach
        var pause: Timer?
        var place: Panel.Place?
    }

    private weak var field: IMKTextInput?
    private var composer = Composer()
    private var waiting: Composer?  // Return was pressed before the English was ready
    private var replacing: NSRange?  // plain text that the next underlined text takes the place of

    // MARK: - Session

    override func activateServer(_ sender: Any!) {
        guard let client = sender as? IMKTextInput else { return }
        client.overrideKeyboard(withKeyboardNamed: "com.apple.keylayout.ABC")
        (field, Self.active) = (client, self)
        Self.farewell?.invalidate()
        Self.translator.warmUp()
        Log.session.info("on in \(client.bundleIdentifier() ?? "?", privacy: .public)")
        if Self.kept == nil { Self.panel.hide(for: .typing) } else { lookForKept() }
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
        guard Self.active === self else { return }
        Self.active = nil
        Log.session.info("off, kept \(Self.kept?.text.count ?? 0)")
        Self.stopLooking()
        Self.farewell = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in Self.panel.hide(for: .typing) }
    }

    /// The app wants the composition to end: focus moved, the user clicked, or a page redrew its field.
    override func commitComposition(_ sender: Any!) {
        guard let client = sender as? IMKTextInput ?? client() else { return }
        letGo(in: client)
    }

    static func appChanged(to app: String?) {
        if app != kept?.app { panel.hide(for: .typing) }
    }

    override func composedString(_ sender: Any!) -> Any! {
        NSAttributedString(string: shownText)
    }

    override func originalString(_ sender: Any!) -> NSAttributedString! {
        NSAttributedString(string: shownText)
    }

    override func menu() -> NSMenu! { Menu.make() }

    // InputMethodKit sends the menu's actions here
    @objc func toggleTyping(_ sender: Any?) { Menu.toggle(.typing) }
    @objc func toggleHighlights(_ sender: Any?) { Menu.toggle(.highlights) }
    @objc func toggleEverywhere(_ sender: Any?) { Menu.toggle(.everywhere) }
    @objc func toggleTerms(_ sender: Any?) { Menu.toggle(.terms) }
    @objc func chooseClaude(_ sender: Any?) { Settings.writer = .claude }
    @objc func chooseGemini(_ sender: Any?) { Settings.writer = .gemini }
    @objc func chooseLocal(_ sender: Any?) { Settings.writer = .local }
    @objc func chooseKorean(_ sender: Any?) { Settings.foreign = .korean }
    @objc func chooseEnglish(_ sender: Any?) { Settings.foreign = .english }

    // MARK: - Keys

    /// If only keys were recognized, InputMethodKit would end the composition at a click and keep the click to itself. In
    /// Safari a Send button would then have to be clicked twice.
    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask([.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]).rawValue)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else { return false }
        guard event.type == .keyDown else {
            letGo(in: client)
            return false  // the click is for the app
        }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        if composer.isEmpty, waiting == nil {
            if let isDone = Highlighter.shared.handle(event, in: client) ?? handleKept(event, modifiers, in: client) { return isDone }
        }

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
        guard modifiers.isEmpty, let characters = Self.text(of: event) else {
            letGo(in: client)
            if !modifiers.isDisjoint(with: [.command, .control]) { Self.kept?.maybeSent = true }
            return false
        }
        let letter = Character(characters.lowercased())
        if ("a"..."z").contains(letter) {
            composer.press(Key(letter: letter, shift: event.modifierFlags.contains(.shift), capsLock: event.modifierFlags.contains(.capsLock)))
        } else if !composer.isEmpty || waiting != nil || Settings[.typing] && Self.opensSentence(characters) {
            composer.add(characters)
        } else {
            return false
        }
        update(client)
        // Without translation there is no reason to hold on to more than the word being typed
        if !Settings[.typing], !("a"..."z").contains(letter) { keepKorean(in: client) }
        return true
    }

    /// What the key types, if it types anything.
    private static func text(of event: NSEvent) -> String? {
        guard let characters = event.characters, let first = characters.unicodeScalars.first,
            first.value >= 32, first.value != 127, !(0xF700...0xF8FF).contains(first.value)
        else { return nil }
        return characters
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
            selectionRange: NSRange(location: caret, length: 0), replacementRange: replacing ?? Self.nowhere)
        replacing = nil
        translate(client)
    }

    /// Returns false when there was nothing to translate, so Return and Tab do their usual work.
    private func insertEnglish(in client: IMKTextInput) -> Bool {
        guard Settings[.typing], Self.hasKorean(composer.finishedText) else {
            keepKorean(in: client)
            return false
        }
        if !Self.draft.isStale, let english = Self.draft.english {
            finish(with: english, in: client)
        } else {
            (waiting, composer) = (composer, Composer())
            update(client)
        }
        return true
    }

    /// The user wants the Korean, so the translation is over.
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
        Self.forget()
        client.insertText(text, replacementRange: Self.nowhere)
        if !composer.isEmpty { update(client) }
    }

    // MARK: - Text the app took away

    /// The Korean becomes plain text, and its translation stays within reach.
    private func letGo(in client: IMKTextInput) {
        guard waiting != nil || !composer.isEmpty else { return }
        let text = (waiting?.finishedText ?? "") + composer.finishedText
        let typed = waiting == nil ? composer : Composer(before: text, after: "")
        let wantsEnglish = waiting != nil && composer.isEmpty
        (waiting, composer) = (nil, Composer())
        client.insertText(text, replacementRange: Self.nowhere)
        guard Settings[.typing], Self.hasKorean(text) else { return Self.forget() }
        Log.session.info("let go of \(text.count) characters")
        Self.kept = Kept(
            text: text, composer: wantsEnglish ? Composer(before: text, after: "") : typed, place: Self.draft.place,
            app: client.bundleIdentifier(), wantsEnglish: wantsEnglish)
        if -Self.lastClick.date.timeIntervalSinceNow < 1, !Self.kept!.covers(Self.lastClick.point) { Self.kept!.maybeSent = true }
        Self.follow(text.trimmingCharacters(in: .whitespaces), isUrgent: true)
        if Self.active === self { lookForKept() }
    }

    static func clicked(at point: NSPoint) {
        lastClick = (Date(), point)
        if kept?.covers(point) == false { kept!.maybeSent = true }
    }

    /// Shows the translation again once the caret is back at the kept text. Browsers need a moment to say where it is.
    func lookForKept(after waits: ArraySlice<Double> = [0.02, 0.05, 0.1, 0.2, 0.4, 0.6]) {
        Self.stopLooking()
        guard Self.kept != nil, composer.isEmpty, waiting == nil else { return }
        guard let wait = waits.first else { return Self.panel.hide(for: .typing) }
        Self.search = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            guard let self, Self.active === self, let client = field else { return }
            if Self.kept?.isLost(in: client) == true { return Self.forget() }
            if let range = Self.kept?.range(in: client) {
                if Self.panel.owner != .typing || Self.kept?.wantsEnglish == true { showKept(at: range, in: client) }
                lookForKept(after: [0.5])  // a message that was sent with the mouse is gone a moment later
            } else {
                lookForKept(after: waits.dropFirst())
            }
        }
    }

    static func stopLooking() {
        search?.invalidate()
        search = nil
    }

    private func showKept(at range: NSRange, in client: IMKTextInput) {
        Self.draft.place = Self.place(of: range, in: client)
        if Self.kept?.wantsEnglish == true, !Self.draft.isStale, let english = Self.draft.english {
            replace(range, with: english, in: client)
        } else {
            Self.showDraft()
        }
    }

    /// Nil when the key has nothing to do with the kept text, or when it goes on as a composition.
    private func handleKept(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags, in client: IMKTextInput) -> Bool? {
        guard Self.kept != nil, Settings[.typing], let range = Self.kept?.range(in: client) else { return nil }
        switch Int(event.keyCode) {
        case kVK_Escape:
            let wasShown = Self.panel.owner == .typing
            Self.forget()
            return wasShown ? true : nil
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab:
            // Chromium gives the key to the page as well, which would send the Korean, unless something is underlined. So the
            // Korean is underlined again, and the English takes its place once the key is dealt with.
            takeBack(range, in: client)
            update(client)
            DispatchQueue.main.async { [self] in if !composer.isEmpty { _ = insertEnglish(in: client) } }
            return true
        case kVK_Delete where client.selectedRange().location > range.location, kVK_ForwardDelete:
            break
        default:
            guard modifiers.isEmpty, Self.text(of: event) != nil else {
                if !modifiers.isDisjoint(with: [.command, .control]) { Self.kept!.maybeSent = true }
                lookForKept()  // the caret may move away
                return nil
            }
        }
        takeBack(range, in: client)
        return nil
    }

    /// Typing goes on where it stopped, underlined again.
    private func takeBack(_ range: NSRange, in client: IMKTextInput) {
        composer = Self.kept!.composer(caret: client.selectedRange().location - range.location)
        replacing = range
        Self.kept = nil
        Self.stopLooking()
        Log.session.info("took back \(range.length) characters")
    }

    /// Only for when no key is being handled. During one, browsers ignore the range.
    private func replace(_ range: NSRange, with english: String, in client: IMKTextInput) {
        Self.forget()
        Log.session.info("replaced the kept text")
        client.insertText(english, replacementRange: range)
    }

    // MARK: - Highlighted text

    /// What is highlighted in this field, and where.
    func highlighted() -> (text: String, place: Panel.Place?)? {
        guard composer.isEmpty, waiting == nil, let client = field else { return nil }
        let range = client.selectedRange()
        guard range.location != NSNotFound, range.length > 0, range.length <= Passage.longest * 2,
            let text = client.attributedSubstring(from: range)?.string, !text.isEmpty
        else { return nil }
        return (text, Self.place(of: range, in: client))
    }

    func replaceHighlighted(with text: String) {
        guard let client = field, client.selectedRange().length > 0 else { return }
        client.insertText(text, replacementRange: Self.nowhere)
    }

    // MARK: - Translation

    private func translate(_ client: IMKTextInput) {
        let text = (waiting ?? composer).finishedText.trimmingCharacters(in: .whitespaces)
        guard Settings[.typing], Self.hasKorean(text) else { return Self.forget() }
        Self.kept = nil
        Self.follow(text, isUrgent: waiting != nil, isWordDone: composer.finishedText.last == " " || !text.last!.isLetter)
        Self.draft.place = place(in: client)
        Self.showDraft()
    }

    /// Asks for the English of `text` once the user pauses. `isUrgent` skips the pause.
    private static func follow(_ text: String, isUrgent: Bool, isWordDone: Bool = true) {
        let isNew = text != draft.korean
        if isNew { (draft.korean, draft.isStale) = (text, true) }
        guard isNew || draft.pause != nil else { return }  // already asked
        let isSentence = text.last.map { ".?!…".contains($0) } ?? false
        let wait = isUrgent || isSentence ? 0 : isWordDone ? translator.pause.afterWord : translator.pause.inWord
        if wait == 0 { return ask() }
        guard isNew else { return }
        draft.pause?.invalidate()
        draft.pause = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { _ in ask() }
    }

    private static func ask() {
        draft.pause?.invalidate()
        draft.pause = nil
        let asked = draft.korean
        draft.notice = nil
        translator.translate(asked) { received($0, for: asked) }
    }

    /// `asked` may be behind what has been typed by now. Then its English is shown, but never inserted.
    private static func received(_ update: Translator.Update, for asked: String) {
        let controller = active
        switch update {
        case .preview(let text):
            if text.count > draft.english?.count ?? 0 { draft.english = text }
        case .switched(let notice): draft.notice = notice
        case .done(let text):
            (draft.english, draft.isStale) = (text, asked != draft.korean)
            guard !draft.isStale, let controller, let client = controller.field else { break }
            if controller.waiting != nil { return controller.finish(with: text, in: client) }
            if kept?.wantsEnglish == true, let range = kept?.range(in: client) { return controller.replace(range, with: text, in: client) }
        case .failed:
            if let controller, controller.waiting != nil, let client = controller.field { return controller.keepKorean(in: client) }
            (draft.korean, draft.english) = ("", "Baro could not translate this. Esc keeps the Korean.")  // the next key tries again
        }
        if panel.owner == .typing { showDraft() }
    }

    private static func forget() {
        draft.pause?.invalidate()
        translator.cancel()
        (draft, kept) = (Draft(), nil)
        stopLooking()
        panel.hide(for: .typing)
    }

    // MARK: - Panel

    private static func showDraft() {
        guard let place = draft.place else { return }
        let text = NSAttributedString(string: draft.english ?? "…", attributes: [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: draft.isStale ? NSColor.secondaryLabelColor : .labelColor,
        ])
        panel.showTyping(text, insertion: draft.isStale ? .soon : .now, notice: draft.notice, at: place)
    }

    /// Where the underlined text is.
    private func place(in client: IMKTextInput) -> Panel.Place {
        var place = Panel.Place(first: .zero, last: .zero, level: Int(client.windowLevel()))
        client.attributes(forCharacterIndex: 0, lineHeightRectangle: &place.first)
        client.attributes(forCharacterIndex: max(0, shownText.utf16.count - 1), lineHeightRectangle: &place.last)
        if place.first == .zero { place.first = Self.draft.place?.first ?? NSRect(origin: NSEvent.mouseLocation, size: NSSize(width: 1, height: 16)) }
        if place.last == .zero { place.last = place.first }
        return place
    }

    /// Where a piece of plain text is.
    private static func place(of range: NSRange, in client: IMKTextInput) -> Panel.Place? {
        func line(_ index: Int) -> NSRect {
            var actual = NSRange(location: NSNotFound, length: 0)
            return client.firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: &actual)
        }
        let (first, last) = (line(range.location), line(range.location + range.length - 1))
        guard first.height > 1, last.height > 1 else { return draft.place }  // Chromium may answer with noise
        return Panel.Place(first: first, last: last, level: Int(client.windowLevel()))
    }

    private static func hasKorean(_ text: String) -> Bool {
        text.contains(where: \.isHangul)
    }
}
