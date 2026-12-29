import AppKit
import InputMethodKit

/// Translates what the user highlights with the mouse, in any app. In a field that Baro types into, Return puts the
/// translation in its place.
final class Highlighter {
    static let shared = Highlighter()

    private struct Highlight {
        let text: String
        let language: Language
        let place: Panel.Place
        let isReplaceable: Bool
        var translation = ""
        var isReady = false
        var notice: String?  // Letsur is out of reach
        var wantsReplacing = false  // Return was pressed before the translation was ready
    }

    private var current: Highlight?
    private var pressed = NSPoint.zero
    private var search = 0  // the newest one; whatever older ones still find is dropped
    private var monitors: [Any?] = []
    private var keys: Any?  // only while a translation is showing
    private let queue = DispatchQueue(label: "selection", qos: .userInitiated)

    /// Watches where the mouse is pressed and let go. That needs no permission; reading the text under it may.
    func start() {
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            self?.saw(event)
        })
        monitors.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.dismiss()
            InputController.appChanged(to: (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier)
        })
    }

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
        guard Settings[.highlights], isSelecting || hypot(end.x - start.x, end.y - start.y) > 4 else { return }
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard !IsSecureEventInputEnabled(), !Self.holdsSecrets(app) else { return }  // a password field, a password manager
        search += 1
        look(search, around: Self.place(from: start, to: end), attempts: [0.06, 0.15])
    }

    /// Without better knowledge, the text is where the mouse was.
    private static func place(from start: NSPoint, to end: NSPoint) -> Panel.Place {
        func line(_ y: CGFloat) -> NSRect { NSRect(x: min(start.x, end.x), y: y - 9, width: max(1, abs(start.x - end.x)), height: 18) }
        return Panel.Place(first: line(max(start.y, end.y)), last: line(min(start.y, end.y)))
    }

    private func look(_ id: Int, around place: Panel.Place, attempts: [Double]) {
        DispatchQueue.main.asyncAfter(deadline: .now() + attempts[0]) { [self] in
            guard id == search else { return }
            if let field = InputController.active {
                if let found = field.highlighted() {
                    let isNear = found.place.map { Self.isNear($0.first.union($0.last), place) } ?? false
                    return show(found.text, at: isNear ? found.place! : place, isReplaceable: true)
                }
                if attempts.count > 1 { return look(id, around: place, attempts: Array(attempts.dropFirst())) }
            }
            guard Settings[.everywhere], Selection.isAllowed, let app = NSWorkspace.shared.frontmostApplication else { return }
            queue.async {
                guard let found = Selection.read(from: app) else { return }
                DispatchQueue.main.async {
                    guard id == self.search else { return }
                    self.show(found.text, at: Self.trim(found.bounds, to: place), isReplaceable: false, inCode: Self.showsCode(app.bundleIdentifier))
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
        let line = min(bounds.height, 18)
        return Panel.Place(
            first: NSRect(x: bounds.minX, y: bounds.maxY - line, width: bounds.width, height: line),
            last: NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: line), isWhole: true)
    }

    private static func showsCode(_ app: String?) -> Bool {
        isOne(app, of: ["terminal", "iterm", "ghostty", "warp", "kitty", "alacritty", "vscode", "cursor", "zed", "xcode", "jetbrains", "sublime", "antigravity"])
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
        let passage = Passage.unwrap(text)
        guard let language = Passage.target(of: passage, inCode: inCode) else { return }
        dismiss()
        Log.session.info("highlight: \(passage.count) characters to \(language.rawValue, privacy: .public), replaceable \(isReplaceable)")
        InputController.stopLooking()
        InputController.panel.hide(for: .typing)
        current = Highlight(text: passage, language: language, place: place, isReplaceable: isReplaceable)
        if keys == nil { keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] in self?.sawKey($0) } }
        refresh()
        InputController.translator.translate(passage, to: language) { [weak self] in self?.received($0) }
    }

    private func received(_ update: Translator.Update) {
        guard current != nil else { return }
        switch update {
        case .preview(let text): current!.translation = text
        case .switched(let notice): (current!.translation, current!.notice) = ("", notice)
        case .done(let text):
            (current!.translation, current!.isReady) = (text, true)
            if current!.wantsReplacing, let field = InputController.active {
                field.replaceHighlighted(with: Passage.parts(of: text).text)
                return dismiss()
            }
        case .failed: (current!.translation, current!.isReady) = ("Baro could not translate this.", true)
        }
        refresh()
    }

    private func refresh() {
        guard let current else { return }
        let parts = Passage.parts(of: current.translation)
        InputController.panel.showTranslation(
            Self.typeset(parts.text, parts.terms), guess: current.isReady ? nil : Self.guess(for: current.text, in: current.language),
            insertion: !current.isReplaceable ? .never : current.isReady ? .now : .soon, copying: current.isReady ? parts.text : nil,
            notice: current.notice, at: current.place)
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
        return typeset(String(repeating: word, count: max(2, Int((letters * ratio / Double(word.count)).rounded(.up)))), [])
    }

    static func typeset(_ text: String, _ terms: [(term: String, meaning: String)]) -> NSAttributedString {
        let body = NSMutableParagraphStyle()
        body.lineSpacing = 3
        body.lineBreakStrategy = .standard  // never in the middle of a Korean word
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor, .paragraphStyle: body,
        ])
        for (index, term) in terms.enumerated() {
            let small = NSMutableParagraphStyle()
            small.lineSpacing = 2
            small.lineBreakStrategy = .standard
            small.paragraphSpacingBefore = index == 0 ? 8 : 2
            result.append(NSAttributedString(string: "\n" + term.term, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.labelColor, .paragraphStyle: small,
            ]))
            result.append(NSAttributedString(string: "  " + term.meaning, attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: small,
            ]))
        }
        return result
    }

    func dismiss() {
        guard current != nil else { return }
        current = nil
        InputController.translator.cancel()
        InputController.panel.hide(for: .highlight)
        keys.map(NSEvent.removeMonitor)
        keys = nil
    }

    // MARK: - Keys

    /// A key that was not meant for Baro. In a text field, the keys come through the input method instead. The translation
    /// stays while the page scrolls below it.
    func sawKey(_ event: NSEvent) {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c" { InputController.panel.copyAfterApp() }
        let scrolls = [kVK_Space, kVK_UpArrow, kVK_DownArrow, kVK_LeftArrow, kVK_RightArrow, kVK_PageUp, kVK_PageDown, kVK_Home, kVK_End]
        guard InputController.active == nil, !event.modifierFlags.contains(.command), !scrolls.contains(Int(event.keyCode)) else { return }
        dismiss()
    }

    /// Nil when the key is not for the highlighted text.
    func handle(_ event: NSEvent, in client: IMKTextInput) -> Bool? {
        guard let highlight = current else { return nil }
        let isShortcut = !event.modifierFlags.isDisjoint(with: [.command, .control])
        switch Int(event.keyCode) {
        case kVK_Escape:
            dismiss()
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab:
            guard highlight.isReplaceable, !isShortcut, client.selectedRange().length > 0 else { break }
            if highlight.isReady {
                client.insertText(Passage.parts(of: highlight.translation).text, replacementRange: InputController.nowhere)
                dismiss()
            } else {
                current!.wantsReplacing = true
            }
            return true
        default:
            if isShortcut { return nil }  // ⌘C still means the original
        }
        dismiss()
        return nil
    }
}
