import AppKit
import InputMethodKit

/// A text field that behaves like NSTextView, without a window.
final class Field: NSObject, IMKTextInput {
    private(set) var all = NSMutableString()
    private(set) var underlined = NSRange(location: NSNotFound, length: 0)
    var selection = NSRange(location: 0, length: 0)
    var tells = 9999  // how far from the caret the field gives its text away; browsers stop at 100
    var app = "test"
    var isChromium = false  // does not know its length, and only learns what a page does to it when a key is pressed
    var isTerminal = false  // knows nothing at all about its text
    var known: (all: NSString, selection: NSRange)?  // what Chromium still believes
    fileprivate var isInKey = false
    fileprivate var losesText = false  // Ghostty during a Tab
    fileprivate var inserted = 0  // characters
    var line: NSRect { NSRect(x: 400 + 10 * CGFloat(selectedRange().location), y: 400, width: 1, height: 16) }  // the caret on the screen

    var marked: String { underlined.location == NSNotFound ? "" : all.substring(with: underlined) }
    var caret: Int { selection.location - (underlined.location == NSNotFound ? 0 : underlined.location) }

    /// What is in the field for good.
    var text: String {
        let text = NSMutableString(string: all)
        if underlined.location != NSNotFound { text.deleteCharacters(in: underlined) }
        return text as String
    }

    /// The app puts something else in the place of what is selected.
    func paste(_ string: String) {
        all.replaceCharacters(in: selection, with: string)
        selection = NSRange(location: selection.location + string.utf16.count, length: 0)
    }

    /// The user clicks into the text, or drags over some of it. The app ends the composition first.
    func click(_ range: NSRange, _ controller: InputController) {
        controller.commitComposition(self)
        selection = range
    }

    /// The message was sent with the mouse.
    func clear() {
        if isChromium { known = (all.copy() as! NSString, selection) }
        (all, underlined, selection) = ("", NSRange(location: NSNotFound, length: 0), NSRange(location: 0, length: 0))
    }

    private func put(_ string: String, _ range: NSRange) -> NSRange {
        known = nil
        let old = range.location != NSNotFound ? range : underlined.location != NSNotFound ? underlined : selection
        all.replaceCharacters(in: old, with: string)
        return NSRange(location: old.location, length: string.utf16.count)
    }
    func insertText(_ string: Any!, replacementRange: NSRange) {
        // Chromium ignores the range during a key
        let string = losesText ? "" : (string as? NSAttributedString)?.string ?? string as! String
        let new = put(string, isChromium && isInKey || isTerminal ? InputController.nowhere : replacementRange)
        inserted = new.length
        underlined = NSRange(location: NSNotFound, length: 0)
        selection = NSRange(location: new.location + new.length, length: 0)
    }
    func setMarkedText(_ string: Any!, selectionRange: NSRange, replacementRange: NSRange) {
        let new = put((string as? NSAttributedString)?.string ?? string as! String, isTerminal ? InputController.nowhere : replacementRange)
        underlined = new.length == 0 ? NSRange(location: NSNotFound, length: 0) : new
        selection = NSRange(location: new.location + selectionRange.location, length: selectionRange.length)
    }
    func attributes(forCharacterIndex index: Int, lineHeightRectangle rect: UnsafeMutablePointer<NSRect>!) -> [AnyHashable: Any]! {
        rect.pointee = underlined.location == NSNotFound ? line : NSRect(x: 400 + 10 * CGFloat(underlined.location + index), y: 400, width: 1, height: 16)
        return [:]
    }
    func selectedRange() -> NSRange { isTerminal ? InputController.nowhere : known?.selection ?? selection }
    func markedRange() -> NSRange { underlined }
    func string(from range: NSRange, actualRange: NSRangePointer!) -> String! {
        if isTerminal { return nil }
        let (all, selection) = known ?? (all as NSString, selection)
        if isChromium, range.location + range.length > all.length { return nil }
        let near = NSRange(location: max(0, selection.location - tells), length: min(selection.location, tells) + selection.length + tells)
        let part = NSIntersectionRange(NSIntersectionRange(range, near), NSRange(location: 0, length: all.length))
        actualRange.pointee = part  // the real one crashes without a place for it, too
        return part.length == 0 ? nil : all.substring(with: part)
    }
    func attributedSubstring(from range: NSRange) -> NSAttributedString! { var actual = NSRange(); return string(from: range, actualRange: &actual).map { NSAttributedString(string: $0) } }
    func length() -> Int { isChromium || isTerminal ? 0 : all.length }
    func characterIndex(for point: NSPoint, tracking: IMKLocationToOffsetMappingMode, inMarkedRange: UnsafeMutablePointer<ObjCBool>!) -> Int { 0 }
    func validAttributesForMarkedText() -> [Any]! { [] }
    func overrideKeyboard(withKeyboardNamed name: String!) {}
    func selectMode(_ identifier: String!) {}
    func supportsUnicode() -> Bool { true }
    func bundleIdentifier() -> String! { app }
    func windowLevel() -> CGWindowLevel { 0 }
    func supportsProperty(_ property: TSMDocumentPropertyTag) -> Bool { false }
    func uniqueClientIdentifierString() -> String! { "test" }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer!) -> NSRect {
        isChromium ? NSRect(x: 1.6e-314, y: 2823751, width: 1.6e-314, height: -1) : NSRect(x: 400, y: 400, width: 8, height: 16)
    }
}

/// Answers only when told to.
final class SlowTranslator: Translator, @unchecked Sendable {
    var asked: [String] = []
    var (warmed, unloaded) = (0, 0)
    private var answers: [Purpose: (Update) -> Void] = [:]
    private var last = Purpose.typing

    override func warmUp() { warmed += 1 }
    override func cancel(_ purpose: Purpose) { answers[purpose] = nil }
    override func unload() { (answers, unloaded) = ([:], unloaded + 1) }
    override var pause: (inWord: Double, afterWord: Double) { (0.15, 0) }
    override func translate(_ text: String, onUpdate: @escaping (Update) -> Void) {
        asked.append(text)
        (answers[.typing], last) = (onUpdate, .typing)
    }
    override func translate(_ text: String, to language: Language, onUpdate: @escaping (Update) -> Void) {
        asked.append("\(language.rawValue): \(text)")
        (answers[.reading], last) = (onUpdate, .reading)
    }
    /// Answers whoever has asked last, unless told otherwise.
    func reply(_ update: Update, to purpose: Purpose? = nil) { answers[purpose ?? last]?(update) }
}

/// Someone typing in one field.
struct Session {
    let field = Field()
    let translator = SlowTranslator(modelPath: "")
    let controller: InputController

    private static var last: Session?
    static var pressedAgain: [Int] = []  // key codes

    /// An app that was open when Baro was restarted does not say that the caret is in its field.
    init(app: String = "test", isAnnounced: Bool = true) {
        field.app = app
        if let last = Self.last { InputController.active?.deactivateServer(last.field) }
        InputController.translator = translator
        controller = InputController()
        if isAnnounced { controller.activateServer(field) }
        (Self.last, Self.pressedAgain) = (self, [])
    }

    static func event(_ code: Int, _ characters: String = "", _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    }

    /// Returns whether the app got to see the key, or in Ghostty, to do something with it.
    @discardableResult
    func key(_ code: Int, _ characters: String = "", _ flags: NSEvent.ModifierFlags = [], to other: InputController? = nil) -> Bool {
        let event = Self.event(code, characters, flags)
        if Ghostty.isApp(field.app), Ghostty.takes(event) {
            wait()
            return false
        }
        let wasUnderlined = !field.marked.isEmpty
        (field.isInKey, field.inserted, field.losesText) = (true, 0, Ghostty.isApp(field.app) && [kVK_Tab, kVK_ANSI_KeypadEnter].contains(code))
        let isTaken = (other ?? controller).handle(event, client: field)
        (field.isInKey, field.losesText) = (false, false)
        // Chromium lets a page see the key all the same if it neither found nor left anything underlined, and Ghostty a program
        let isLeaked = !wasUnderlined && field.marked.isEmpty && (field.isChromium && field.inserted < 2 || Ghostty.isApp(field.app) && field.inserted == 0)
        let isDropped = Ghostty.isApp(field.app) && wasUnderlined && field.inserted > 0  // it only sends the text
        return !isTaken && !isDropped || isLeaked
    }

    func type(_ text: String) {
        for character in text { key(200, String(character), character.isUppercase ? .shift : []) }
    }

    /// The caret leaves the field and comes back, the way apps do it many times an hour. A new controller may take over.
    func blink(_ next: InputController? = nil) {
        controller.deactivateServer(field)
        (next ?? controller).activateServer(field)
        wait(0.1)
    }

    /// Whatever the main queue had to do before that is done as well, even when the window took longer to draw.
    func wait(_ seconds: Double = 0.01) {
        var isDone = false
        DispatchQueue.main.async { isDone = true }
        RunLoop.main.run(until: Date() + seconds)
        while !isDone { RunLoop.main.run(mode: .default, before: Date() + 0.01) }
    }
}
