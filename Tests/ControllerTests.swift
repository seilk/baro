import AppKit
import InputMethodKit

/// A text field that behaves like NSTextView, without a window.
private final class Field: NSObject, IMKTextInput {
    var text = ""  // committed
    var marked = ""  // underlined
    var caret = 0

    func insertText(_ string: Any!, replacementRange: NSRange) {
        text += (string as? NSAttributedString)?.string ?? string as! String
        marked = ""
    }
    func setMarkedText(_ string: Any!, selectionRange: NSRange, replacementRange: NSRange) {
        marked = (string as! NSAttributedString).string
        caret = selectionRange.location
    }
    func attributes(forCharacterIndex index: Int, lineHeightRectangle rect: UnsafeMutablePointer<NSRect>!) -> [AnyHashable: Any]! {
        rect.pointee = NSRect(x: 400, y: 400, width: 1, height: 16)
        return [:]
    }
    func selectedRange() -> NSRange { NSRange(location: text.utf16.count, length: 0) }
    func markedRange() -> NSRange { NSRange(location: text.utf16.count, length: marked.utf16.count) }
    func attributedSubstring(from range: NSRange) -> NSAttributedString! { nil }
    func length() -> Int { text.utf16.count }
    func characterIndex(for point: NSPoint, tracking: IMKLocationToOffsetMappingMode, inMarkedRange: UnsafeMutablePointer<ObjCBool>!) -> Int { 0 }
    func validAttributesForMarkedText() -> [Any]! { [] }
    func overrideKeyboard(withKeyboardNamed name: String!) {}
    func selectMode(_ identifier: String!) {}
    func supportsUnicode() -> Bool { true }
    func bundleIdentifier() -> String! { "test" }
    func windowLevel() -> CGWindowLevel { 0 }
    func supportsProperty(_ property: TSMDocumentPropertyTag) -> Bool { false }
    func uniqueClientIdentifierString() -> String! { "test" }
    func string(from range: NSRange, actualRange: NSRangePointer!) -> String! { nil }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer!) -> NSRect { .zero }
}

/// Answers only when told to.
private final class SlowTranslator: Translator {
    var asked: [String] = []
    private var answer: ((Update) -> Void)?

    override func warmUp() {}
    override func cancel() { answer = nil }
    override func translate(_ text: String, onUpdate: @escaping (Update) -> Void) {
        asked.append(text)
        answer = onUpdate
    }
    func reply(_ update: Update) { answer?(update) }
}

private struct Session {
    let field = Field()
    let translator = SlowTranslator(modelPath: "")
    let controller: InputController

    init() {
        InputController.translator = translator
        controller = InputController()
    }

    /// Returns whether the app got to see the key.
    @discardableResult
    func key(_ code: Int, _ characters: String = "", _ flags: NSEvent.ModifierFlags = []) -> Bool {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
        return !controller.handle(event, client: field)
    }

    func type(_ text: String) {
        for character in text { key(200, String(character), character.isUppercase ? .shift : []) }
    }

    func wait(_ seconds: Double = 0.01) { RunLoop.main.run(until: Date() + seconds) }
}

func controllerTests() {
    // The usual way: type, read the English, press Return
    var s = Session()
    s.type("dkssud?")
    s.wait()
    expect(s.field.marked, "안녕?")
    expect(s.translator.asked, ["안녕?"])
    s.translator.reply(.done("Hi?"))
    expect(s.key(kVK_Return), false, "Return is not passed on")
    expect(s.field.text, "Hi?")
    expect(s.field.marked, "")
    expect(s.key(kVK_Return), true, "the next Return reaches the app")

    // Half-typed words wait for a pause; only the latest text is translated
    s = Session()
    s.type("dkssud")
    s.wait()
    expect(s.translator.asked, [])
    s.wait(0.2)
    expect(s.translator.asked, ["안녕"])

    // Return before the English is ready: it is inserted when it arrives, and typing goes on
    s = Session()
    s.type("dkssud")
    expect(s.key(kVK_Return), false)
    s.wait()
    s.type(" gkgk")
    expect(s.key(kVK_Return), false, "a second Return sends nothing")
    expect(s.field.text, "")
    expect(s.field.marked, "안녕 하하")
    expect(s.field.caret, 5)
    s.translator.reply(.done("Hi"))
    expect(s.field.text, "Hi")
    expect(s.field.marked, " 하하")
    s.wait(0.2)
    expect(s.translator.asked, ["안녕", "하하"])

    // An English translation of an older version is never inserted
    s = Session()
    s.type("dkssud?")
    s.wait()
    s.translator.reply(.done("Hi?"))
    s.type(" gkgk")
    s.key(kVK_Return)
    expect(s.field.text, "")
    s.wait()
    s.translator.reply(.done("Hi? Haha"))
    expect(s.field.text, "Hi? Haha")

    // English that arrives while the next word is half typed is only a preview
    s = Session()
    s.type("dkssud?")
    s.wait()
    s.type(" gk")
    s.translator.reply(.done("Hi?"))
    s.key(kVK_Return)
    expect(s.field.text, "", "the new word must not be lost")
    s.wait()
    expect(s.translator.asked, ["안녕?", "안녕? 하"])
    s.translator.reply(.done("Hi? Ha"))
    expect(s.field.text, "Hi? Ha")

    // Typing something and taking it back leaves a finished translation valid
    s = Session()
    s.type("dkssud?")
    s.wait()
    s.type("!")
    s.key(kVK_Delete)
    s.translator.reply(.done("Hi?"))
    s.key(kVK_Return)
    expect(s.field.text, "Hi?")

    // Esc keeps the Korean, also while waiting
    s = Session()
    s.type("dkssud")
    expect(s.key(kVK_Escape), false)
    expect(s.field.text, "안녕")
    expect(s.key(kVK_Escape), true)
    s = Session()
    s.type("dkssud")
    s.key(kVK_Return)
    s.type("gk")
    s.key(kVK_Escape)
    expect(s.field.text, "안녕하")

    // Backspace while waiting goes back to editing
    s = Session()
    s.type("dkssud")
    s.key(kVK_Return)
    s.key(kVK_Delete)
    expect(s.field.marked, "안녀")

    // Without Korean, Baro stays out of the way
    s = Session()
    s.type("ls -al")
    expect(s.key(kVK_Return), true)
    expect(s.field.text, "ls -al")
    s = Session()
    expect(s.key(200, "/"), true)
    expect(s.key(200, " "), true)
    expect(s.key(kVK_Delete, "\u{7F}"), true)
    expect(s.key(kVK_LeftArrow, "\u{F702}"), true)
    expect(s.translator.asked, [])

    // Shortcuts, focus changes and clicks keep what is on screen
    s = Session()
    s.type("dkssud")
    expect(s.key(0, "a", .command), true)
    expect(s.field.text, "안녕")
    s = Session()
    s.type("3tldp aksskdy")
    s.controller.commitComposition(s.field)
    s.controller.commitComposition(s.field)
    expect(s.field.text, "3시에 만나요")

    // Never lose text, even without a model
    s = Session()
    s.type("dkssud")
    s.key(kVK_Return)
    s.wait()
    s.translator.reply(.failed)
    expect(s.field.text, "안녕")

    // After a failure, Return tries again
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.failed)
    s.key(kVK_Return)
    expect(s.translator.asked, ["안녕?", "안녕?"])
    s.translator.reply(.done("Hi?"))
    expect(s.field.text, "Hi?")

    // Deleting everything ends the composition
    s = Session()
    s.type("dk")
    s.key(kVK_Delete, "\u{7F}")
    s.key(kVK_Delete, "\u{7F}")
    expect(s.field.marked, "")
    expect(s.key(kVK_Delete, "\u{7F}"), true)

    // ↑ and ↓ switch the reading of the last word
    s = Session()
    s.type("go")
    s.key(kVK_DownArrow, "\u{F701}")
    expect(s.field.marked, "go")
}
