import AppKit
import InputMethodKit

/// Apps end compositions all the time. The translation has to live through it.
func keptTests() {
    // The caret goes away for a moment after the last word: Return still inserts the English
    var s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    s.blink()
    expect(s.field.marked, "")
    expect(s.field.text, "안녕?")
    expect(InputController.panel.owner, .typing, "the translation is still there")
    expect(s.key(kVK_Return), false)
    s.wait()
    expect(s.field.text, "Hi?")
    expect(s.key(kVK_Return), true, "the next Return reaches the app")

    // The same with a new controller, and while the English is still on its way
    s = Session()
    s.type("dkssud?")
    let next = InputController()
    s.blink(next)
    expect(s.translator.asked, ["안녕?"], "no second request")
    expect(s.key(kVK_Return, to: next), false)
    expect(s.field.marked, "안녕?", "underlined again while it waits")
    s.wait()
    s.translator.reply(.done("Hi?"))
    s.wait()
    expect(s.field.text, "Hi?")

    // Return was pressed, then the app took the caret: the English still arrives
    s = Session()
    s.type("dkssud")
    s.key(kVK_Return)
    s.blink()
    expect(s.field.text, "안녕")
    s.translator.reply(.done("Hi"))
    s.wait()
    expect(s.field.text, "Hi")

    // It may also arrive while the caret is away
    s = Session()
    s.type("dkssud")
    s.key(kVK_Return)
    s.controller.deactivateServer(s.field)
    s.translator.reply(.done("Hi"))
    s.wait()
    expect(s.field.text, "안녕", "nothing is written into a field without the caret")
    s.controller.activateServer(s.field)
    s.wait(0.1)
    expect(s.field.text, "Hi")

    // A page redraws its field in the middle of a syllable: typing goes on as if nothing had happened
    s = Session()
    s.type("dkssudgkt")
    s.blink()
    expect(s.field.text, "안녕핫")
    s.type("pdy")
    expect(s.field.marked, "안녕하세요")
    expect(s.field.text, "")
    s.wait(0.2)
    s.translator.reply(.done("Hello"))
    s.key(kVK_Return)
    expect(s.field.text, "Hello")

    // With other text around it, only the kept part is replaced
    s = Session()
    s.type("dkssud ")
    s.key(kVK_Escape)
    s.type("gkgk?")
    s.translator.reply(.done("Haha?"))
    s.field.click(NSRange(location: 6, length: 0), s.controller)
    expect(s.field.text, "안녕 하하?")
    s.wait(0.1)
    expect(InputController.panel.owner, .typing)
    s.key(kVK_Tab)
    s.wait()
    expect(s.field.text, "안녕 Haha?")

    // Typing and deleting in the middle of the kept text, after a click
    s = Session()
    s.type("dkssud gkgk?")
    s.field.click(NSRange(location: 2, length: 0), s.controller)
    s.type("!")
    expect(s.field.marked, "안녕! 하하?")
    expect(s.field.caret, 3)
    s.key(kVK_Delete, "\u{7F}")
    expect(s.field.marked, "안녕 하하?")

    // The arrow keys move through plain text
    s = Session()
    s.type("dkssud?")
    s.blink()
    expect(s.key(kVK_LeftArrow, "\u{F702}"), true)
    expect(s.field.marked, "")

    // The caret is elsewhere: nothing is replaced, and the panel goes away
    s = Session()
    s.type("dkssud ")
    s.key(kVK_Escape)
    s.type("gkgk?")
    s.translator.reply(.done("Haha?"))
    s.field.click(NSRange(location: 1, length: 0), s.controller)
    s.wait(1.6)
    expect(InputController.panel.owner, nil)
    expect(s.key(kVK_Return), true)

    // Sent with the mouse, the field is empty: Return is a plain Return
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    s.controller.commitComposition(s.field)
    s.field.clear()
    expect(s.key(kVK_Return), true)

    // Esc is for good
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    s.key(kVK_Escape)
    s.blink()
    expect(InputController.panel.owner, nil)
    expect(s.key(kVK_Return), true)

    // Another app may have the same words in it
    s = Session()
    s.type("dkssud?")
    s.controller.deactivateServer(s.field)
    s.field.app = "other"
    s.controller.activateServer(s.field)
    s.wait(0.1)
    expect(s.key(kVK_Return), true)

    // Browsers only show the hundred characters before the caret
    s = Session()
    s.type(String(repeating: "dkssud ", count: 60))
    s.field.tells = 100
    s.blink()
    s.translator.reply(.done("Hi"))
    expect(s.key(kVK_Return), false)
    s.wait()
    expect(s.field.text, "Hi")

    // After a page took the caret, Chromium only knows where it is. That is enough if it is right behind the text.
    for isSame in [true, false] {
        s = Session()
        s.field.isChromium = true
        s.type("dkssud?")
        s.translator.reply(.done("Hi?"))
        s.field.tells = 0
        s.controller.commitComposition(s.field)
        if !isSame { s.field.selection.location = 1 }
        s.wait(isSame ? 0.1 : 1.6)
        expect(InputController.panel.owner, isSame ? .typing : nil)
        expect(s.key(kVK_Return), !isSame)
        s.wait()
        expect(s.field.text, isSame ? "Hi?" : "안녕?")
    }

    // Sent with the mouse, and the page clears the field a moment later. Chromium still sees the old text, but it must not
    // come back. Not even if it was a single character.
    for keys in ["dkssud?", "sp"] {
        s = Session()
        s.field.isChromium = true
        s.type(keys)
        s.translator.reply(.done("Hi?"))
        InputController.clicked(at: NSPoint(x: 700, y: 408))
        s.controller.commitComposition(s.field)
        s.wait(0.1)
        s.field.clear()
        s.wait(0.6)
        expect(InputController.panel.owner, nil, "the panel is gone with the message")
        s.type("dmd")
        expect(s.field.marked, "응", keys)
        expect(s.field.text, "")
    }

    // A click on the text itself sends nothing. The translation stays, also with the caret in the middle.
    for caret in [1, 3] {
        s = Session()
        s.field.isChromium = true
        s.type("dkssud?")
        s.translator.reply(.done("Hi?"))
        InputController.clicked(at: NSPoint(x: 400 + 10 * CGFloat(caret), y: 408))
        s.field.click(NSRange(location: caret, length: 0), s.controller)
        s.wait(0.7)
        expect(InputController.panel.owner, .typing)
        expect(s.key(kVK_Return), false)
        s.wait()
        expect(s.field.text, "Hi?")
    }

    // Any other app knows what is in its field, so a click next to it changes nothing
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    InputController.clicked(at: NSPoint(x: 700, y: 408))
    s.controller.commitComposition(s.field)
    s.wait(0.7)
    expect(InputController.panel.owner, .typing)
    expect(s.key(kVK_Return), false)
    s.wait()
    expect(s.field.text, "Hi?")

    // A shortcut may have sent the message, and Chromium would not tell
    s = Session()
    s.field.isChromium = true
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    s.key(1, "s", .command)
    s.wait()
    expect(Session.pressedAgain, [1])
    s.field.clear()
    s.wait(0.1)
    expect(InputController.panel.owner, nil)
    s.type("dmd")
    expect(s.field.marked, "응")
    expect(s.field.text, "")

    // The app gets every click, and the text is plain by then
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    expect(s.controller.recognizedEvents(s.field) & Int(NSEvent.EventTypeMask.leftMouseDown.rawValue) != 0, true)
    let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    expect(s.controller.handle(click, client: s.field), false)
    expect(s.field.marked, "")
    expect(s.field.text, "안녕?")
    s.wait(0.1)
    expect(InputController.panel.owner, .typing)

    // ⌘Return is a Return too, with the text underlined or not
    for isKept in [false, true] {
        s = Session()
        s.type("dkssud?")
        s.translator.reply(.done("Hi?"))
        if isKept { s.blink() }
        expect(s.key(kVK_Return, "\r", .command), false)
        s.wait()
        expect(s.field.text, "Hi?")
        expect(s.key(kVK_Return, "\r", .command), true)
    }

    // A shortcut ends the composition, but not the translation
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    expect(s.key(1, "s", .command), true)
    s.wait(0.1)
    expect(s.key(kVK_Return), false)
    s.wait()
    expect(s.field.text, "Hi?")
}
