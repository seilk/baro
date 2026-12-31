import AppKit
import InputMethodKit

/// Translates what the user highlights with the mouse or the keyboard, in any app. In a field that Baro types into, Return
/// puts the translation in its place.
final class Highlighter {
    static let shared = Highlighter()

    private struct Highlight {
        var original: String  // as the app has it
        let text: String
        let language: Language
        let place: Panel.Place
        let isReplaceable: Bool
        var translation = ""
        var isReady = false
        var hasFailed = false
        var notice: Notice?
        var cut = ""  // how much of the text it is, when that is not all
        var wantsReplacing = false  // Return was pressed before the translation was ready
        var range: NSRange?  // of the original, once Return has cost it the selection
        var isInKey = false  // that Return is not over yet, and nothing can take the place of the original
    }

    private var current: Highlight?
    var isShowing: Bool { current != nil }
    private var pressed = NSPoint.zero
    private var search = 0  // the newest one; whatever older ones still find is dropped
    private var typed = 0  // keys
    private var handled = 0.0  // when the last one was pressed that came through the input method
    private var seen = ""  // what was translated last. A key that selects nothing new does not bring it back.
    private var mouse: Any?, keys: Any?, apps: NSObjectProtocol?  // what is watched
    private let queue = DispatchQueue(label: "selection", qos: .userInitiated)

    /// Watches where the mouse is pressed and let go. That needs no permission; watching keys and reading text in other apps do.
    func start() {
        guard mouse == nil else { return }
        watchKeys()
        mouse = Self.watch([.leftMouseDown, .leftMouseUp]) { [weak self] in self?.saw($0) }
        apps = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.dismiss()
            self?.typed += 1
            self?.watchKeys()
            InputController.appChanged(to: (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier)
        }
    }

    /// Closes what is shown and forgets what is still being looked for. The same text may be highlighted again right away.
    func drop() {
        dismiss()
        (search, typed, seen) = (search + 1, typed + 1, "")
    }

    /// Nothing is watched any more.
    func stop() {
        drop()
        for monitor in [mouse, keys] { monitor.map(Self.unwatch) }
        apps.map(NSWorkspace.shared.notificationCenter.removeObserver)
        (mouse, keys, apps) = (nil, nil, nil)
    }

    // What the user does in other apps
    static var watch: (NSEvent.EventTypeMask, @escaping (NSEvent) -> Void) -> Any? = NSEvent.addGlobalMonitorForEvents
    static var unwatch: (Any) -> Void = NSEvent.removeMonitor

    // MARK: - Mouse

    private func saw(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            pressed = NSEvent.mouseLocation
            InputController.clicked(at: pressed)
            search += 1
            dismiss()
        } else {
            released(from: pressed, to: NSEvent.mouseLocation, isSelecting: event.clickCount > 1 || event.modifierFlags.contains(.shift))
        }
    }

    func released(from start: NSPoint, to end: NSPoint, isSelecting: Bool) {
        InputController.active?.lookForKept()
        guard isSelecting || hypot(end.x - start.x, end.y - start.y) > 4, Self.mayLook else { return }
        search += 1
        look(search, near: Self.place(from: start, to: end), attempts: [0.06, 0.15])
    }

    /// Not in a password field or a password manager.
    private static var mayLook: Bool {
        Settings[.highlights] && !InputController.isSecure() && !holdsSecrets(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    /// Without better knowledge, the text is where the mouse was.
    private static func place(from start: NSPoint, to end: NSPoint) -> Panel.Place {
        func line(_ y: CGFloat) -> NSRect { NSRect(x: min(start.x, end.x), y: y - 9, width: max(1, abs(start.x - end.x)), height: 18) }
        return Panel.Place(first: line(max(start.y, end.y)), last: line(min(start.y, end.y)))
    }

    /// `mouse` is where it was let go. Text that was selected with the keys may be anywhere in the window.
    private func look(_ id: Int, near mouse: Panel.Place?, attempts: [Double]) {
        DispatchQueue.main.asyncAfter(deadline: .now() + attempts[0]) { [self] in
            guard id == search else { return }
            let app = NSWorkspace.shared.frontmostApplication
            if let field = InputController.active {
                if field.isComposing || field.isPrivate { return }
                if let (text, place) = field.highlighted() {
                    // Ghostty says what is selected in it, like a text field, but nothing can take the place of that
                    let isReplaceable = !Self.isTerminal(field.app), inCode = Self.showsCode(field.app)
                    let bounds = place.map { $0.first.union($0.last) }
                    if let mouse {
                        return show(text, at: bounds.map { Self.isNear($0, mouse) } == true ? place! : mouse, isReplaceable: isReplaceable, inCode: inCode)
                    }
                    if text == seen || InputController.isShowing(text) { return }
                    let window = Self.window(of: app), line = bounds == nil ? field.firstLine : nil
                    return show(
                        text, at: line.flatMap { Self.place(from: $0, of: text, within: window) } ?? Self.place(bounds, within: window),
                        isReplaceable: isReplaceable, inCode: inCode)
                }
                if attempts.count > 1 { return look(id, near: mouse, attempts: Array(attempts.dropFirst())) }
            }
            guard Settings[.everywhere], Selection.isAllowed, let app else { return }
            queue.async {
                guard let found = Selection.read(from: app, isLong: mouse == nil) else { return }
                DispatchQueue.main.async {
                    // Some apps take their time, and by then the user may be in another one
                    guard id == self.search, NSWorkspace.shared.frontmostApplication == app, mouse != nil || found.text != self.seen else { return }
                    let place = mouse.map { Self.trim(found.bounds, to: $0) }
                        ?? (found.bounds == nil ? self.current?.place : nil) ?? Self.place(found.bounds, within: Self.window(of: app))
                    self.show(found.text, at: place, isReplaceable: false, inCode: Self.showsCode(app.bundleIdentifier))
                }
            }
        }
    }

    /// Where an app says its text is beats the mouse, but some get it wrong.
    private static func isNear(_ bounds: NSRect, _ place: Panel.Place) -> Bool {
        bounds.insetBy(dx: -40, dy: -40).intersects(place.last.insetBy(dx: 0, dy: 4))
    }

    private static func trim(_ bounds: NSRect?, to place: Panel.Place) -> Panel.Place {
        guard let bounds, isNear(bounds, place) else { return place }
        return whole(bounds)
    }

    private static func whole(_ bounds: NSRect) -> Panel.Place {
        let line = min(bounds.height, 18)
        return Panel.Place(
            first: NSRect(x: bounds.minX, y: bounds.maxY - line, width: bounds.width, height: line),
            last: NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: line), isWhole: true)
    }

    private static func window(of app: NSRunningApplication?) -> NSRect {
        app.flatMap(Selection.window) ?? NSScreen.main?.visibleFrame ?? .zero
    }

    /// The part of the text that can be seen. When nobody knows where it is, or it is everywhere, the whole window.
    static func place(_ bounds: NSRect?, within window: NSRect) -> Panel.Place {
        let seen = bounds?.intersection(window) ?? .null
        guard seen.height > 8, seen.height < window.height * 0.7 else { return Panel.Place(first: window, last: window, isWindow: true) }
        return whole(seen)
    }

    /// When only the line is known in which the text begins, it takes at least so many more as the window is wide enough for.
    static func place(from line: NSRect, of text: String, within window: NSRect) -> Panel.Place? {
        guard window.contains(NSPoint(x: line.midX, y: line.midY)) else { return nil }
        let room = max(100, min(window.maxX - line.minX - 40, 700))
        let lines = text.prefix(2000).split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { sum, paragraph in
            sum + max(1, (Look.typeset(String(paragraph), .typing).size().width * line.height / 17 / room).rounded(.up))
        }
        let last = line.offsetBy(dx: 0, dy: max((1 - lines) * line.height * 1.2, window.minY - line.minY))
        return Panel.Place(first: line, last: last, isGuess: lines > 1 || text.utf16.count > 25)
    }

    static func showsCode(_ app: String?) -> Bool {
        isTerminal(app) || isOne(app, of: ["vscode", "cursor", "zed", "xcode", "jetbrains", "sublime", "antigravity"])
    }

    private static func isTerminal(_ app: String?) -> Bool {
        isOne(app, of: ["terminal", "iterm", "ghostty", "warp", "kitty", "alacritty"])
    }

    /// What is highlighted may be sent to a server, and a password never should be.
    static func holdsSecrets(_ app: String?) -> Bool {
        isOne(app, of: ["1password", "bitwarden", "keepass", "strongbox", "enpass", "dashlane", "lastpass", "nordpass", "protonpass", "proton.pass", "com.apple.passwords", "keychainaccess"])
    }

    private static func isOne(_ app: String?, of names: [String]) -> Bool {
        let app = app?.lowercased() ?? ""
        return names.contains { app.contains($0) }
    }

    // MARK: - Translation

    func show(_ text: String, at place: Panel.Place, isReplaceable: Bool, inCode: Bool = false) {
        guard InputController.active?.isComposing != true else { return }  // the app took its time to say, and the user is typing by now
        let (passage, isCut) = Passage.cut(text)
        seen = text
        if passage == current?.text { return current!.original = text }
        dismiss()  // also when there is nothing to translate: Return would put the old translation in the place of the new selection
        guard let language = Passage.target(of: text, inCode: inCode) else { return }
        Log.session.info("highlight: \(passage.count) characters to \(language.rawValue, privacy: .public), replaceable \(isReplaceable)")
        InputController.stopLooking()
        InputController.panel.hide(for: .typing)
        current = Highlight(original: text, text: passage, language: language, place: place, isReplaceable: isReplaceable && !isCut)
        if isCut {
            current!.cut = "The first \(passage.count.formatted()) of \(text.utf16.count.formatted()) characters"
            current!.notice = .cut(current!.cut)
        }
        refresh()
        InputController.translator.translate(passage, to: language) { [weak self] in self?.received($0) }
    }

    private func received(_ update: Translator.Update) {
        guard current != nil else { return }
        switch update {
        case .preview(let text): current!.translation = text
        case .switched(let notice): (current!.translation, current!.notice) = ("", .offline(current!.cut.isEmpty ? notice : notice + "\u{2028}" + current!.cut))
        case .done(let text):
            (current!.translation, current!.isReady) = (text, true)
            if current!.wantsReplacing, !current!.isInKey, let client = InputController.active?.field, isThere(in: client) { return replace(in: client) }
        case .failed: (current!.translation, current!.hasFailed) = ("Baro could not translate this.", true)
        }
        refresh()
    }

    private func refresh() {
        guard let current else { return }
        let parts = Passage.parts(of: current.translation)
        let insertion: Panel.Insertion = !current.isReplaceable || current.hasFailed ? .never : current.isReady ? .now : current.wantsReplacing ? .held : .soon
        InputController.panel.showTranslation(
            Look.typeset(parts.text, parts.terms),
            guess: current.isReady || current.hasFailed ? nil : Self.guess(for: current.text, in: current.language),
            insertion: insertion, copying: current.isReady ? parts.text : nil, notice: current.notice, at: current.place)
    }

    /// Something about as long as the translation is going to be.
    static func guess(for text: String, in language: Language) -> NSAttributedString {
        // How much a character says, in letters of English
        let letters = text.unicodeScalars.reduce(0.0) { sum, character in
            switch character.value {
            case 0xAC00...0xD7A3: sum + 2.1
            case 0x3040...0x30FF: sum + 1.5  // kana
            case 0x4E00...0x9FFF: sum + 3
            default: sum + 1
            }
        }
        let (word, ratio) = language == .korean ? ("가나다 ", 0.57) : ("words ", 1)
        return Look.typeset(String(repeating: word, count: max(2, Int((letters * ratio / Double(word.count)).rounded(.up)))), [])
    }

    /// `isInserted`: the translation has taken the place of the original.
    func dismiss(isInserted: Bool = false) {
        guard let highlight = current else { return }
        current = nil
        InputController.translator.cancel(.reading)
        if isInserted {
            InputController.panel.land(for: .highlight, on: highlight.place, original: highlight.text)
        } else {
            InputController.panel.hide(for: .highlight)
        }
    }

    /// The user closes it. If that is in the middle of what was just typed, the English of all of it is back.
    func close() {
        dismiss()
        InputController.active?.lookForKept()
    }

    // MARK: - Keys

    /// macOS only tells about them while it allows Baro to read text in other apps, which can change at any time.
    private func watchKeys() {
        guard Selection.isAllowed != (keys != nil) else { return }
        keys.map(Self.unwatch)
        keys = Selection.isAllowed ? Self.watch(.keyDown) { [weak self] in self?.sawKey($0) } : nil
    }

    private static let movers = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_PageUp, kVK_PageDown, kVK_Home, kVK_End]

    /// Any key in another app. The translation stays while the page scrolls below it, and most others end it.
    func sawKey(_ event: NSEvent) {
        noticed(event)
        let key = Int(event.keyCode), isCommand = event.modifierFlags.contains(.command)
        guard let text = current?.text, !isCommand, key != kVK_Space, !Self.movers.contains(key) else { return }
        guard InputController.active != nil else { return dismiss() }
        // Is it for the field, then it comes through the input method as well. An app may also keep it for a page without one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            if handled < event.timestamp - 0.01, current?.text == text { dismiss() }
        }
    }

    /// Any key, whoever it is for. ⌘A may have selected something, and so may ⇧ with a key that moves the caret. ⌃A does the same
    /// in some apps, but in a terminal it only goes to the beginning of the line.
    func noticed(_ event: NSEvent) {
        typed += 1
        let (key, flags) = (Int(event.keyCode), event.modifierFlags)
        if flags.contains(.command), key == kVK_ANSI_C || key == kVK_ANSI_X { Selection.userCopied = Date() }
        if flags.contains(.command), key == kVK_ANSI_C, InputController.active?.isSelecting != true { InputController.panel.copyAfterApp() }
        if flags.contains(.command), key == kVK_ANSI_A { seen = "" }
        let isAll = key == kVK_ANSI_A && (flags.contains(.command) || flags.contains(.control) && !Self.showsCode(NSWorkspace.shared.frontmostApplication?.bundleIdentifier))
        if isAll || flags.contains(.shift) && Self.movers.contains(key) { waitForCalm(typed) }
    }

    /// The text is looked for once the keys have been let go for a moment. ⌘A ⌘C is only a copy, and ⌘A Delete an end.
    private func waitForCalm(_ id: Int, wasHeld: Bool = true) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasHeld ? 0.05 : 0.3)) { [self] in
            guard id == typed else { return }
            let isHeld = !Self.held().isDisjoint(with: [.command, .control, .option, .shift])
            if isHeld || wasHeld { return waitForCalm(id, wasHeld: isHeld) }
            guard Self.mayLook else { return }
            search += 1
            look(search, near: nil, attempts: [0, 0.1])
        }
    }

    static var held: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }

    /// A key that is meant for the field. Nil when it is not for the highlighted text.
    func handle(_ event: NSEvent, in client: IMKTextInput) -> Bool? {
        handled = event.timestamp
        guard current != nil else { return nil }
        let isShortcut = !event.modifierFlags.isDisjoint(with: [.command, .control])
        switch Int(event.keyCode) {
        case kVK_Escape:
            close()
            InputController.swallow(in: client)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab:
            if !isShortcut, insert(in: client) { return true }
        default:
            if isShortcut, !Self.changesText(event) { return nil }  // ⌘C still means the original
        }
        dismiss()
        return nil
    }

    /// The highlighted text is gone after these.
    private static func changesText(_ event: NSEvent) -> Bool {
        if let action = EditingKey(event)?.action { return action == .deleteLeft || action == .deleteRight }
        return event.modifierFlags.contains(.command) && [kVK_ANSI_X, kVK_ANSI_V, kVK_ANSI_Z].contains(Int(event.keyCode))
    }

    /// Puts the translation in the place of the highlighted text, as soon as it is there. False when it cannot.
    func insert(in client: IMKTextInput) -> Bool {
        guard let highlight = current, highlight.isReplaceable, !highlight.hasFailed, isThere(in: client) else { return false }
        current!.wantsReplacing = true
        let count = Passage.parts(of: highlight.translation).text.utf16.count
        if client.length() == 0, !highlight.isReady || count < 2 || highlight.range != nil {
            waitForKey(in: client)
        } else if highlight.isReady {
            replace(in: client)
        }
        refresh()
        return true
    }

    /// Whether the original is still what is highlighted. The caret may be in another field by now, and ⌘A has selected more.
    private func isThere(in client: IMKTextInput) -> Bool {
        guard let highlight = current else { return false }
        if let range = highlight.range { return Kept.field(client, reads: highlight.original, at: range) == true }
        let selection = client.selectedRange()
        return selection.location != NSNotFound && selection.length > 0 && client.attributedSubstring(from: selection)?.string == highlight.original
    }

    private func replace(in client: IMKTextInput) {
        guard let highlight = current else { return }
        InputController.settleKept(at: highlight.range ?? client.selectedRange())
        client.insertText(Passage.parts(of: highlight.translation).text, replacementRange: highlight.range ?? InputController.nowhere)
        dismiss(isInserted: true)
    }

    /// Browsers give the key to the page as well, unless something is underlined or longer text comes in, and the page would send the
    /// original. Something is underlined behind it until the key is over. That ends the selection, but not the original.
    private func waitForKey(in client: IMKTextInput) {
        (current!.range, current!.isInKey) = (current!.range ?? client.selectedRange(), true)
        InputController.swallow(in: client) { [self] in
            guard current?.isInKey == true else { return }
            current!.isInKey = false
            if current!.isReady { replace(in: client) }
        }
    }
}
