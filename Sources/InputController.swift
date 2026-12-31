import AppKit
import InputMethodKit

/// One per text field that is being typed in. Holds the Korean until Return turns it into English.
@objc(BaroInputController)
final class InputController: IMKInputController {
    static var translator = Translator(modelPath: Settings.model?.path ?? "", cache: Settings.cache.appending(path: "examples.state").path)
    static let panel = {
        let panel = Panel()
        (panel.onReturn, panel.onClose) = (InputController.pressReturn, InputController.pressEscape)
        return panel
    }()
    static let nowhere = NSRange(location: NSNotFound, length: NSNotFound)

    /// The controller of the field with the caret. Apps often take the caret away and give it back a moment later, and
    /// the translation has to live through that, so what it is about is shared by all controllers.
    private(set) static var active: InputController?
    private static var draft = Draft()
    private static var kept: Kept?
    private static var search: Timer?  // for the kept text
    private static var farewell: Timer?  // the caret is gone; the panel follows if it does not come back
    private static var lastClick = (date: Date.distantPast, point: NSPoint.zero, wasSent: false)

    /// Some Korean, and its English so far.
    private struct Draft {
        var korean = ""
        var english: String?
        var isStale = true  // `english` is still that of an older version
        var notice: Notice?
        var pause: Timer?
        var place: Panel.Place?
    }

    private(set) weak var field: IMKTextInput?
    private(set) var isInGhostty = false
    private var holdsSecrets = false  // a password manager
    private var composer = Composer()
    private var waiting: Composer?  // Return was pressed before the English was ready
    private var replacing: NSRange?  // plain text that the next underlined text takes the place of
    private var isFence = false  // two backticks were typed

    // MARK: - Session

    override func activateServer(_ sender: Any!) {
        guard let client = sender as? IMKTextInput else { return }
        let app = client.bundleIdentifier()
        (field, Self.active, isInGhostty, holdsSecrets) = (client, self, Ghostty.isApp(app), Highlighter.holdsSecrets(app))
        if Power.shared.isOn { begin(in: client) }
    }

    private func begin(in client: IMKTextInput) {
        client.overrideKeyboard(withKeyboardNamed: "com.apple.keylayout.ABC")
        Ghostty.takeKeys(isInGhostty)
        Self.farewell?.invalidate()
        Self.warmUp()
        let app = client.bundleIdentifier()
        Log.session.info("on in \(app ?? "?", privacy: .public)")
        if let kept = Self.kept, kept.app == app { lookForKept() } else { Self.panel.hide(for: .typing) }
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
        guard Self.active === self else { return }
        Self.active = nil
        Ghostty.takeKeys(false)
        Log.session.info("off, kept \(Self.kept?.text.count ?? 0)")
        Self.stopLooking()
        Self.farewell = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in Self.panel.hide(for: .typing) }
    }

    /// The app wants the composition to end: focus moved, the user clicked, or a page redrew its field.
    override func commitComposition(_ sender: Any!) {
        guard let client = sender as? IMKTextInput ?? client() else { return }
        letGo(in: client)
    }

    private static func warmUp() {
        if active?.translates ?? Settings[.typing] { translator.warmUp() }
    }

    static func appChanged(to app: String?) {
        if app != kept?.app { panel.hide(for: .typing) }
        guard -lastClick.date.timeIntervalSinceNow < 0.3 else { return }
        // The click was for that, and has not sent anything
        lastClick.date = .distantPast
        kept?.maybeSent = lastClick.wasSent
    }

    /// Where a password may be typed, Baro is a plain Korean keyboard, and nothing goes to a server.
    var isPrivate: Bool { holdsSecrets || Self.isSecure() }
    private var translates: Bool { Settings[.typing] && !isPrivate }

    /// Terminals say so while one of their programs asks for a password.
    static var isSecure: () -> Bool = IsSecureEventInputEnabled

    /// Baro is on again. Some apps have never left it.
    static func start() {
        if let controller = active, let client = controller.field { controller.begin(in: client) }
    }

    /// Baro is being turned off. What was typed stays as it is.
    static func stop() {
        Highlighter.shared.dismiss()
        if let controller = active, let client = controller.field { controller.keepKorean(in: client) }
        forget()
        Ghostty.takeKeys(false)
        translator.unload()
    }

    override func composedString(_ sender: Any!) -> Any! {
        NSAttributedString(string: shownText)
    }

    override func originalString(_ sender: Any!) -> NSAttributedString! {
        NSAttributedString(string: shownText)
    }

    override func menu() -> NSMenu! { Menu.make() }

    // The menu's actions come here
    @objc func toggleTyping(_ sender: Any?) { Menu.toggle(.typing) }
    @objc func toggleHighlights(_ sender: Any?) { Menu.toggle(.highlights) }
    @objc func toggleEverywhere(_ sender: Any?) { Menu.toggle(.everywhere) }
    @objc func toggleTerms(_ sender: Any?) { Menu.toggle(.terms) }
    @objc func chooseClaude(_ sender: Any?) { Menu.choose(.claude) }
    @objc func chooseGemini(_ sender: Any?) { Menu.choose(.gemini) }
    @objc func chooseLocal(_ sender: Any?) { Menu.choose(.local) }
    @objc func chooseKorean(_ sender: Any?) { Menu.choose(foreign: .korean) }
    @objc func chooseEnglish(_ sender: Any?) { Menu.choose(foreign: .english) }
    @objc func snoozeBriefly(_ sender: Any?) { Power.shared.choose(.briefly) }
    @objc func snoozeForAnHour(_ sender: Any?) { Power.shared.choose(.anHour) }
    @objc func snoozeUntilTomorrow(_ sender: Any?) { Power.shared.choose(.untilTomorrow) }
    @objc func turnOff(_ sender: Any?) { Power.shared.choose(.forGood) }

    /// Translation while typing was switched on or off. What is being typed goes on, with its English or without.
    static func typingChanged() {
        let controller = active
        if Settings[.typing] {
            warmUp()
            if let controller, !controller.composer.isEmpty, let client = controller.field { controller.translate(client) }
        } else {
            if let controller, controller.waiting != nil, let client = controller.field { controller.keepKorean(in: client) }
            forget()
        }
    }

    /// Someone else writes the translations from now on, beginning with the one in the window.
    static func writerChanged() {
        warmUp()
        draft.korean = ""
        if let controller = active, controller.isComposing, let client = controller.field {
            controller.translate(client)
        } else if let kept {
            follow(kept.text.trimmingCharacters(in: .whitespaces), isUrgent: true)
        }
    }

    // MARK: - Keys

    /// If only keys were recognized, InputMethodKit would end the composition at a click and keep the click to itself. In
    /// Safari a Send button would then have to be clicked twice.
    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask([.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]).rawValue)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else { return false }
        if Self.active !== self { activateServer(client) }  // Baro was restarted, and the app goes on as if nothing had happened
        guard Power.shared.isOn else { return false }
        guard event.type == .keyDown else {
            letGo(in: client)
            return false  // the click is for the app
        }
        defer { if isInGhostty { Ghostty.passedOn(event) } }
        return use(event, in: client)
    }

    /// A key that the app has not seen.
    func take(_ event: NSEvent) {
        if let field, use(event, in: field) { return }
        Self.pressAgain(event)
    }

    /// Returns false when the key is for the app.
    private func use(_ event: NSEvent, in client: IMKTextInput) -> Bool {
        Highlighter.shared.noticed(event)
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        let editing = EditingKey(event)
        if composer.isEmpty, waiting == nil {
            if let isDone = Highlighter.shared.handle(event, in: client) ?? handleKept(event, modifiers, in: client) { return isDone }
        }

        if waiting != nil {
            switch Int(event.keyCode) {
            case _ where Self.inserts(event): return true  // never send what has not been seen
            case kVK_Escape:
                keepKorean(in: client)
                return true
            default:
                if composer.isEmpty, editing != nil { (composer, waiting) = (waiting!, nil) }
            }
        }

        if !composer.isEmpty {
            switch Int(event.keyCode) {
            case let key where Self.inserts(event):
                guard isInGhostty else { return insertEnglish(in: client) }
                // Ghostty sends a key or the text that it ends, never both: of Return the text, of Tab the key
                let isDone = key == kVK_Return ? insertEnglish(in: client) : nil
                if isDone != true {
                    DispatchQueue.main.async { [self] in
                        if !(isDone ?? insertEnglish(in: client)), Self.mayPressKeys() { Self.pressAgain(event) }
                    }
                }
                return true
            case kVK_Escape:
                keepKorean(in: client)
                return true
            case let key where [kVK_ANSI_C, kVK_ANSI_X].contains(key) && modifiers == .command && !composer.selection.isEmpty:
                Panel.clipboard.clearContents()
                Panel.clipboard.setString(composer.selectedText, forType: .string)
                if key == kVK_ANSI_X { composer.deleteSelection() }
            default:
                guard let editing else { return type(event, modifiers, in: client) }
                if !edit(editing, in: client) { return leave(with: event, from: client) }
            }
            update(client)
            return true
        }
        return type(event, modifiers, in: client)
    }

    private func type(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags, in client: IMKTextInput) -> Bool {
        guard modifiers.isEmpty, let characters = Self.text(of: event) else {
            if !composer.isEmpty || waiting != nil { return leave(with: event, from: client) }
            Self.kept?.expect(event)
            return false
        }
        let letter = Character(characters.lowercased()), isThird = isFence && characters == "`"
        isFence = false
        if ("a"..."z").contains(letter) {
            composer.press(Key(letter: letter, shift: event.modifierFlags.contains(.shift), capsLock: event.modifierFlags.contains(.capsLock)))
        } else if characters == " ", waiting == nil, !composer.isEmpty, composer.text.allSatisfy(Self.markup.contains) {
            return leave(with: event, from: client)  // * and a space begin a list
        } else if !composer.isEmpty || waiting != nil || translates && Self.opensSentence(characters, in: client.bundleIdentifier()) && !isThird {
            composer.add(characters)
            if waiting == nil, composer.text == "``" {  // ``` begins a block of code, if the app gets to see the last of them
                isFence = true
                keepKorean(in: client)
                return true
            }
        } else {
            return false
        }
        update(client)
        // Without translation there is no reason to hold on to more than the word being typed
        if !translates, !("a"..."z").contains(letter) { keepKorean(in: client) }
        return true
    }

    /// Return and Tab. ⌃Tab goes to the next tab.
    private static func inserts(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: true
        case kVK_Tab: !event.modifierFlags.contains(.control)
        default: false
        }
    }

    /// What the key types, if it types anything.
    private static func text(of event: NSEvent) -> String? {
        guard let characters = event.characters, let first = characters.unicodeScalars.first,
            first.value >= 32, first.value != 127, !(0xF700...0xF8FF).contains(first.value)
        else { return nil }
        return characters
    }

    /// 3시에 만나요, $n$이 크면, `main`에 올려: a digit, an opening quote or markup belongs to the sentence that follows it.
    /// But in a terminal, $ may open a menu.
    private static func opensSentence(_ characters: String, in app: String?) -> Bool {
        characters.allSatisfy { ("0123456789\"'([" + markup).contains($0) } && (characters != "$" || !Highlighter.showsCode(app))
    }

    private static let markup = "$\\`*~"

    // MARK: - Buttons on the panel

    /// The same as the key.
    private static func pressReturn() {
        guard let controller = active, let client = controller.field else { return }
        if Highlighter.shared.isShowing {
            if !Highlighter.shared.insert(in: client) { Highlighter.shared.dismiss() }
        } else if !controller.composer.isEmpty {
            _ = controller.insertEnglish(in: client)
        } else if kept != nil {
            kept!.wantsEnglish = true
            controller.lookForKept(after: [0])
        }
    }

    /// The same as the key.
    private static func pressEscape() {
        if Highlighter.shared.isShowing { return Highlighter.shared.close() }
        guard let controller = active, let client = controller.field, controller.isComposing else { return forget() }
        controller.keepKorean(in: client)
    }

    // MARK: - Moving and selecting

    /// False when the key is for the app, because there is nothing left to do for it within the underlined text.
    private func edit(_ key: EditingKey, in client: IMKTextInput) -> Bool {
        switch key.action {
        case .left, .right:
            // An app that knows its text does it better itself, and then its menu knows what is selected
            if waiting == nil, client.length() > 0 { return false }
            if composer.move(key.action == .left ? .left : .right, by: key.step, selecting: key.selects) { return true }
            return key.selects && key.step != .all && !composer.selection.isEmpty
        case .up, .down:
            guard key.step == .character, !key.selects else { return false }
            return composer.unselect(toward: key.action == .up ? .left : .right) || composer.flipLastWord()
        case .deleteLeft: return composer.deleteBackward(key.step)
        case .deleteRight: return composer.deleteForward(key.step)
        }
    }

    /// The key is for the app. By then the text is plain, and the caret where it was, or where the selection was begun.
    private func leave(with event: NSEvent, from client: IMKTextInput) -> Bool {
        let start = start(in: client)
        if event.modifierFlags.contains(.command), Int(event.keyCode) == kVK_ANSI_V { composer.deleteSelection() }  // it is pasted over
        let before = waiting?.finishedText.utf16.count ?? 0
        let (caret, end) = (before + composer.finishedAnchor, before + composer.finishedText.utf16.count)
        // Without its help the app would go left from the end of the text
        if caret < end, start == nil || start == 0 && caret == 0, [.left, .deleteLeft].contains(EditingKey(event)?.action) { return true }
        let go = { [self] in
            letGo(in: client)
            Self.kept?.expect(event)
            if caret < end, let start { Self.putCaret(at: start + caret, in: client) }
        }
        guard client.length() == 0, caret < end || Self.mayPressKeys() else {
            go()
            return false
        }
        // Browsers say that their text has no length. They drop most keys that end a composition, and do not care where
        // text is meant to go until the key is over. So it all happens a moment later, and then the key comes once more.
        DispatchQueue.main.async {
            go()
            if Self.mayPressKeys() { Self.pressAgain(event) }
        }
        return true
    }

    /// Where the underlined text begins. Nil in a terminal, which does not know. (Chromium is wrong about the place of
    /// `markedRange` when plain text has been underlined again.)
    private func start(in client: IMKTextInput) -> Int? {
        let (underlined, selection) = (client.markedRange(), client.selectedRange())
        guard underlined.length == shownText.utf16.count, selection.location != NSNotFound, selection.length == composer.selection.count else { return nil }
        let start = selection.location - (waiting?.finishedText.utf16.count ?? 0) - composer.selection.lowerBound
        return start < 0 ? nil : start
    }

    /// An input method cannot move the caret, but it stays where underlined text has been taken back.
    private static func putCaret(at location: Int, in client: IMKTextInput) {
        client.setMarkedText(" ", selectionRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: location, length: 0))
        client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: nowhere)
    }

    /// A key that is only for Baro. Browsers and Ghostty use it as well unless something is underlined, so for a moment something is.
    static func swallow(in client: IMKTextInput, then: @escaping () -> Void = {}) {
        guard client.length() == 0 else { return }
        let selection = client.selectedRange()
        let end = selection.location == NSNotFound ? nowhere : NSRange(location: NSMaxRange(selection), length: 0)
        client.setMarkedText(" ", selectionRange: NSRange(location: 1, length: 0), replacementRange: end)
        DispatchQueue.main.async {
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: nowhere)
            then()
        }
    }

    /// The same permission as for reading text in other apps.
    static var mayPressKeys: () -> Bool = { CGPreflightPostEventAccess() }

    static var pressAgain: (NSEvent) -> Void = { event in
        for isDown in [true, false] {
            let key = CGEvent(keyboardEventSource: nil, virtualKey: event.keyCode, keyDown: isDown)
            key?.flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            key?.post(tap: .cgSessionEventTap)
        }
    }

    // MARK: - Text field

    private var shownText: String { (waiting?.finishedText ?? "") + composer.text }

    private func update(_ client: IMKTextInput) {
        let text = NSMutableAttributedString(string: shownText)
        let start = (waiting?.finishedText ?? "").utf16.count + composer.selection.lowerBound, end = start + composer.selection.count
        // The app gets to know about a selection only if it is a clause of its own
        for (index, clause) in [0..<start, start..<end, end..<text.length].enumerated() where !clause.isEmpty {
            let range = NSRange(clause)
            text.addAttributes(mark(forStyle: index == 1 ? kTSMHiliteSelectedConvertedText : kTSMHiliteConvertedText, at: range) as? [NSAttributedString.Key: Any] ?? [:], range: range)
            text.addAttribute(.markedClauseSegment, value: start == end ? 0 : index, range: range)
        }
        if isInGhostty { Ghostty.mark(start..<end, in: text) }
        client.setMarkedText(
            text, selectionRange: NSRange(location: start, length: end - start), replacementRange: replacing ?? Self.nowhere)
        replacing = nil
        translate(client)
    }

    /// Returns false when there was nothing to translate, so Return and Tab do their usual work.
    private func insertEnglish(in client: IMKTextInput) -> Bool {
        guard translates, Self.hasKorean(composer.finishedText) else {
            keepKorean(in: client)
            return false
        }
        if !Self.draft.isStale, let english = Self.draft.english {
            finish(with: english, in: client, isEnglish: true)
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
    private func finish(with text: String, in client: IMKTextInput, isEnglish: Bool = false) {
        let original = (waiting ?? composer).finishedText
        if waiting == nil { composer = Composer() }
        waiting = nil
        client.insertText(text, replacementRange: Self.nowhere)
        Self.forget(insteadOf: isEnglish && composer.isEmpty ? original : nil)
        if !composer.isEmpty { update(client) }
    }

    // MARK: - Text the app took away

    /// The Korean becomes plain text, and its translation stays within reach.
    private func letGo(in client: IMKTextInput) {
        guard waiting != nil || !composer.isEmpty else { return }
        let text = (waiting?.finishedText ?? "") + composer.finishedText
        let start = start(in: client)
        let typed = waiting == nil ? composer : Composer(before: text, after: "")
        let wantsEnglish = waiting != nil && composer.isEmpty
        (waiting, composer) = (nil, Composer())
        client.insertText(text, replacementRange: Self.nowhere)
        guard translates, Self.hasKorean(text) else { return Self.forget() }
        Log.session.info("let go of \(text.count) characters")
        Self.kept = Kept(
            text: text, composer: wantsEnglish ? Composer(before: text, after: "") : typed, place: Self.draft.place,
            app: client.bundleIdentifier(), start: start, wantsEnglish: wantsEnglish)
        if -Self.lastClick.date.timeIntervalSinceNow < 1, !Self.kept!.covers(Self.lastClick.point) { Self.kept!.maybeSent = true }
        Self.follow(text.trimmingCharacters(in: .whitespaces), isUrgent: true)
        if Self.active === self { lookForKept() }
    }

    static func clicked(at point: NSPoint) {
        lastClick = (Date(), point, kept?.maybeSent == true)
        if kept?.covers(point) == false { kept!.maybeSent = true }
    }

    /// Shows the translation again once the caret is back at the kept text. Browsers need a moment to say where it is.
    func lookForKept(after waits: ArraySlice<Double> = [0.02, 0.05, 0.1, 0.2, 0.4, 0.6]) {
        Self.stopLooking()
        guard Self.kept != nil, composer.isEmpty, waiting == nil, !Highlighter.shared.isShowing else { return }
        guard let wait = waits.first else { return Self.panel.hide(for: .typing) }
        Self.search = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            guard let self, Self.active === self, let client = field else { return }
            if Self.kept?.isLost(in: client) == true { return Self.forget() }
            let old = Self.kept?.text
            if let range = Self.findKept(in: client) {
                if Self.panel.owner != .typing || Self.kept?.wantsEnglish == true || Self.kept?.text != old { showKept(at: range, in: client) }
                lookForKept(after: [0.5])  // a message that was sent with the mouse is gone a moment later
            } else {
                lookForKept(after: waits.dropFirst())
            }
        }
    }

    /// Where the kept text is. The app may have changed some of it.
    private static func findKept(in client: IMKTextInput) -> NSRange? {
        if let changed = kept?.range(in: client) == nil ? kept?.changed(in: client) : nil {
            Log.session.info("the app changed the kept text")
            kept = changed
            follow(changed.text.trimmingCharacters(in: .whitespaces), isUrgent: true)
        }
        guard let range = kept?.range(in: client) else { return nil }
        kept?.start = range.location
        kept?.length = client.length()
        return range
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
        guard Self.kept != nil, translates, let range = Self.findKept(in: client) else { return nil }
        switch Int(event.keyCode) {
        case kVK_Escape:
            let wasShown = Self.panel.owner == .typing
            Self.forget()
            if wasShown { Self.swallow(in: client) }
            return wasShown ? true : nil
        case _ where Self.inserts(event):
            // Chromium gives the key to the page as well, which would send the Korean, unless something is underlined. So the
            // Korean is underlined again, and the English takes its place once the key is dealt with.
            takeBack(range, in: client)
            update(client)
            DispatchQueue.main.async { [self] in if !composer.isEmpty { _ = insertEnglish(in: client) } }
            return true
        case kVK_Delete where NSMaxRange(client.selectedRange()) > range.location, kVK_ForwardDelete:
            break
        default:
            guard modifiers.isEmpty, Self.text(of: event) != nil else {
                Self.kept!.expect(event)
                lookForKept()  // the caret may move away
                return nil
            }
        }
        takeBack(range, in: client)
        return nil
    }

    /// Typing goes on where it stopped, underlined again.
    private func takeBack(_ range: NSRange, in client: IMKTextInput) {
        let selection = client.selectedRange()
        composer = Self.kept!.composer(caret: selection.location - range.location, selected: selection.length)
        replacing = range
        Self.kept = nil
        Self.stopLooking()
        Log.session.info("took back \(range.length) characters")
    }

    /// Only for when no key is being handled. During one, browsers ignore the range.
    private func replace(_ range: NSRange, with english: String, in client: IMKTextInput) {
        Log.session.info("replaced the kept text")
        client.insertText(english, replacementRange: range)
        Self.forget(insteadOf: Self.draft.korean)
    }

    // MARK: - Highlighted text

    var isComposing: Bool { !composer.isEmpty || waiting != nil }
    var isSelecting: Bool { !composer.selection.isEmpty }
    var app: String? { field?.bundleIdentifier() }

    /// The translation of this text is there already.
    static func isShowing(_ text: String) -> Bool {
        panel.owner == .typing && kept?.text.trimmingCharacters(in: .whitespacesAndNewlines) == text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What is highlighted in this field, and where.
    func highlighted() -> (text: String, place: Panel.Place?)? {
        guard !isComposing, let client = field else { return nil }
        let range = client.selectedRange()
        guard range.location != NSNotFound, range.length > 0, range.length <= Passage.longest * 2,
            let text = client.attributedSubstring(from: range)?.string, !text.isEmpty
        else { return nil }
        return (text, Self.place(of: range, in: client))
    }

    /// The line in which the highlighted text begins. That is all that Chromium knows about its place.
    var firstLine: NSRect? {
        var line = NSRect.zero
        field?.attributes(forCharacterIndex: 0, lineHeightRectangle: &line)
        return line.height > 4 ? line : nil
    }

    /// A translation takes the place of what is there. If that is a part of the kept text, the rest is meant to stay as it is.
    static func settleKept(at range: NSRange) {
        if let kept, let start = kept.start, start < NSMaxRange(range), range.location < start + kept.text.utf16.count { forget() }
    }

    // MARK: - Translation

    private func translate(_ client: IMKTextInput) {
        let text = (waiting ?? composer).finishedText.trimmingCharacters(in: .whitespaces)
        guard translates, Self.hasKorean(text) else { return Self.forget() }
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
        case .switched(let notice): draft.notice = .offline(notice)
        case .done(let text):
            (draft.english, draft.isStale) = (text, asked != draft.korean)
            guard !draft.isStale, let controller, let client = controller.field else { break }
            if controller.waiting != nil { return controller.finish(with: text, in: client, isEnglish: true) }
            if kept?.wantsEnglish == true, let range = kept?.range(in: client) { return controller.replace(range, with: text, in: client) }
        case .failed:
            if let controller, controller.waiting != nil, let client = controller.field { return controller.keepKorean(in: client) }
            (draft.korean, draft.english) = ("", "Baro could not translate this. Esc keeps the Korean.")  // the next key tries again
            kept?.wantsEnglish = false
        }
        if panel.owner == .typing { showDraft() }
    }

    /// `original` is the Korean that the English has just taken the place of.
    private static func forget(insteadOf original: String? = nil) {
        draft.pause?.invalidate()
        translator.cancel(.typing)
        if let original { panel.land(for: .typing, on: draft.place, original: original) } else { panel.hide(for: .typing) }
        (draft, kept) = (Draft(), nil)
        stopLooking()
    }

    // MARK: - Panel

    private static func showDraft() {
        guard let place = draft.place else { return }
        let hasFailed = draft.korean.isEmpty
        let text = Look.typeset(draft.english ?? "", .typing, color: draft.isStale && !hasFailed ? .secondaryLabelColor : .labelColor)
        let insertion: Panel.Insertion = hasFailed ? .never : !draft.isStale ? .now : active?.waiting != nil || kept?.wantsEnglish == true ? .held : .soon
        panel.showTyping(text, insertion: insertion, notice: draft.notice, at: place)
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
