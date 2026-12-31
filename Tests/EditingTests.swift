import AppKit
import InputMethodKit

private let left = (kVK_LeftArrow, "\u{F702}"), right = (kVK_RightArrow, "\u{F703}"), up = (kVK_UpArrow, "\u{F700}"), down = (kVK_DownArrow, "\u{F701}")

private extension Session {
    /// Someone typing in a browser, or in an app of macOS's own.
    static func new(_ text: String, chromium: Bool = false, terminal: Bool = false, app: String = "test") -> Session {
        let session = Session(app: app)
        (session.field.isChromium, session.field.isTerminal) = (chromium, terminal)
        session.type(text)
        return session
    }
    @discardableResult func press(_ key: (Int, String), _ flags: NSEvent.ModifierFlags = []) -> Bool { self.key(key.0, key.1, flags) }
}

/// The keys that move, select and delete in every app of a Mac have to do the same while the Korean is underlined.
func editingTests() {
    // Web pages: it all happens within the underlined text
    var s = Session.new("dkssud gkgk gg", chromium: true)
    expect(s.press(left, .option), false)
    expect(s.field.caret, 6)
    s.press(left, [.option, .shift])
    expect(s.field.selection, NSRange(location: 3, length: 3))
    expect(s.field.marked, "안녕 하하 ㅎㅎ", "still underlined")
    s.type("sk")
    expect(s.field.marked, "안녕 나ㅎㅎ")
    s.press(left, [.command, .shift])
    expect(s.field.selection, NSRange(location: 0, length: 4))
    s.key(kVK_Delete, "\u{7F}")
    expect(s.field.marked, "ㅎㅎ")
    expect(s.key(kVK_ANSI_E, "\u{5}", .control), false)
    expect(s.field.caret, 2)
    s.translator.reply(.done("Haha"))
    s.wait(0.2)
    s.translator.reply(.done("Haha"))
    expect(s.key(kVK_Return), false)
    expect(s.field.text, "Haha", "Return still inserts the English")

    // Copy, cut and paste
    s = Session.new("dkssud gkgk", chromium: true)
    s.press(left, [.option, .shift])
    expect(s.key(kVK_ANSI_C, "c", .command), false)
    expect(Panel.clipboard.string(forType: .string), "하하")
    expect(s.field.selection, NSRange(location: 3, length: 2))
    expect(s.key(kVK_ANSI_X, "x", .command), false)
    expect(s.field.marked, "안녕 ")
    expect(s.key(kVK_ANSI_V, "v", .command), false)
    s.wait()
    expect(s.field.text, "안녕 ")
    expect(Session.pressedAgain, [kVK_ANSI_V], "pasting is up to the app")
    s = Session.new("dkssud gkgk gg", chromium: true)
    s.press(left, .option)
    s.press(left, [.option, .shift])
    s.key(kVK_ANSI_V, "v", .command)
    s.wait()
    expect(s.field.text, "안녕 ㅎㅎ", "it takes the place of what was selected")
    expect(s.field.selection, NSRange(location: 3, length: 0))

    // The caret leaves the text on the side where it was
    s = Session.new("dkssud.", chromium: true)
    s.key(kVK_Escape)
    s.type("gkgk")
    s.press(left, .option)
    expect(Session.pressedAgain, [])
    expect(s.press(left), false)
    s.wait()
    expect(s.field.text, "안녕.하하")
    expect(s.field.selection, NSRange(location: 3, length: 0))
    expect(Session.pressedAgain, [kVK_LeftArrow])
    // What was selected would be lost, so ⇧⌘← goes on from where the selection was begun
    s = Session.new("dkssud.", chromium: true)
    s.key(kVK_Escape)
    s.type("gkgk")
    s.press(left, [.command, .shift])
    s.press(left, [.option, .shift])
    s.wait()
    expect(s.field.marked, "하하")
    s.press(left, [.command, .shift])
    s.wait()
    expect(s.field.text, "안녕.하하")
    expect(s.field.selection.location, 5)
    expect(Session.pressedAgain, [kVK_LeftArrow])

    // ↑ and ↓ alone read the last word the other way. With any other key they are for the app.
    for chromium in [true, false] {
        s = Session.new("dkssud go", chromium: chromium)
        expect(s.press(up), false)
        expect(s.field.marked, "안녕 go")
        s.press(down)
        expect(s.field.marked, "안녕 해")
        for flags in [NSEvent.ModifierFlags.shift, .option, .command, [.option, .shift]] {
            s = Session.new("dkssud go", chromium: chromium)
            expect(s.press(up, flags), !chromium)
            s.wait()
            expect(s.field.text, "안녕 해")
            expect(Session.pressedAgain, chromium ? [kVK_UpArrow] : [])
        }
    }

    // An app that knows its text moves the caret itself
    for flags in [NSEvent.ModifierFlags(), .option, .command, .shift, [.option, .shift], [.command, .shift]] {
        s = Session.new("dkssud gkgk")
        expect(s.press(left, flags), true)
        expect(s.field.text, "안녕 하하")
        expect(s.field.selection, NSRange(location: 5, length: 0))
    }
    // The translation goes on, and so does the sentence, also over a selection
    s = Session.new("dkssud gkgk?")
    s.press(left, [.option, .shift])
    s.field.selection = NSRange(location: 3, length: 2)
    s.wait(0.1)
    expect(InputController.panel.owner, .typing)
    s.type("sk")
    expect(s.field.marked, "안녕 나?")
    expect(s.field.caret, 4)
    s.press(left, [.option, .shift])
    expect(s.field.selection, NSRange(location: 4, length: 0), "the caret stays in the middle for the app")
    s.field.selection = NSRange(location: 3, length: 1)
    s.key(kVK_Delete, "\u{7F}")
    expect(s.field.marked, "안녕 ?")
    s.wait()
    s.translator.reply(.done("Hi?"))
    s.key(kVK_Return)
    expect(s.field.text, "Hi?")

    // Deleting by word, and the letters that do the same with Control
    s = Session.new("dkssud gkgk")
    expect(s.key(kVK_Delete, "\u{7F}", .option), false)
    expect(s.field.marked, "안녕 ")
    expect(s.key(kVK_ANSI_H, "\u{8}", .control), false)
    expect(s.field.marked, "안녕")
    expect(s.key(kVK_ANSI_K, "\u{B}", .control), true, "nothing left to delete here")

    // ⌃Tab goes to the next tab, ⇧Tab inserts the English
    s = Session.new("dkssud?")
    s.translator.reply(.done("Hi?"))
    expect(s.key(kVK_Tab, "\t", .control), true)
    expect(s.field.text, "안녕?")
    s = Session.new("dkssud?")
    s.translator.reply(.done("Hi?"))
    expect(s.key(kVK_Tab, "\u{19}", .shift), false)
    expect(s.field.text, "Hi?")

    // A terminal does not say where its text is. The caret moves within it, but does not jump out at the wrong end.
    s = Session.new("dkssud", terminal: true)
    s.press(left, .option)
    expect(s.press(left), false)
    s.wait()
    expect(s.field.marked, "안녕")
    expect(Session.pressedAgain, [])

    // Ghostty would do something of its own with these keys, so it does not get them. Nor does it show the caret.
    s = Session.new("dkssud gkgk", terminal: true, app: "com.mitchellh.ghostty")
    expect(s.field.marked, "안녕 하하")
    let edits: [((Int, String), NSEvent.ModifierFlags, String)] = [
        (left, .option, "안녕 ▏하하"), (left, [.option, .shift], "▏안녕 ▕하하"), (right, .command, "안녕 하하"), (left, [], "안녕 하▏하"),
        ((kVK_Delete, "\u{7F}"), [], "안녕 ▏하"), ((kVK_Delete, "\u{7F}"), .option, "▏하"), ((kVK_ANSI_E, "\u{5}"), .control, "하"), ((kVK_Delete, "\u{7F}"), .command, ""),
    ]
    for (key, flags, marked) in edits {
        expect(s.press(key, flags), false)
        expect(s.field.marked, marked)
    }
    expect(s.press((kVK_Delete, "\u{7F}")), true, "nothing underlined, so the key is Ghostty's")
    let shortcuts: [(Int, NSEvent.ModifierFlags)] = [(kVK_ANSI_V, .command), (kVK_ANSI_C, .control), (kVK_ANSI_D, .control), (kVK_ANSI_F, .option), (kVK_ANSI_T, .command)]
    for (key, flags) in shortcuts {
        s = Session.new("dkssud", terminal: true, app: "com.mitchellh.ghostty")
        expect(s.key(key, "", flags), false)
        s.wait()
        expect(s.field.text, "안녕")
        expect(Session.pressedAgain, [key], "once, after the text")
    }
    // It sends a key or the text that the key ends, never both. A line without Korean needs both, and Korean only the English.
    for key in [kVK_Return, kVK_Tab, kVK_ANSI_KeypadEnter] {
        s = Session.new("ls -al", terminal: true, app: "com.mitchellh.ghostty")
        s.key(key)
        s.wait()
        expect(s.field.text, "ls -al")
        expect(Session.pressedAgain, [key])
        s = Session.new("dkssud?", terminal: true, app: "com.mitchellh.ghostty")
        s.wait()
        s.translator.reply(.done("Hi?"))
        s.key(key)
        s.wait()
        expect(s.field.text, "Hi?")
        expect(Session.pressedAgain, [])
    }
    // Screenshots, the next keyboard, the next split and the next desktop are not its business, and letters go the usual way
    s = Session.new("dkssud", terminal: true, app: "com.mitchellh.ghostty")
    let others: [(Int, NSEvent.ModifierFlags)] = [(kVK_ANSI_4, [.command, .shift]), (kVK_Space, .control), (left.0, [.option, .command]), (left.0, .control), (kVK_ANSI_A, []), (kVK_ANSI_A, .shift), (kVK_Return, [])]
    for (key, flags) in others { expect(Ghostty.takes(Session.event(key, "", flags)), false, "\(key)") }

    // ⌥⌘← goes to another tab
    s = Session.new("dkssud gkgk", chromium: true)
    s.press(left, [.option, .command])
    s.wait()
    expect(s.field.text, "안녕 하하")
    expect(Session.pressedAgain, [kVK_LeftArrow])

    // Without the permission to press keys, the text is plain and the caret in its place for the next one
    InputController.mayPressKeys = { false }
    s = Session.new("dkssud gkgk", chromium: true)
    s.press(left, .option)
    expect(s.key(kVK_ANSI_V, "v", .command), false)
    s.wait()
    expect(s.field.text, "안녕 하하")
    expect(s.field.selection, NSRange(location: 3, length: 0))
    expect(Session.pressedAgain, [])
    InputController.mayPressKeys = { true }

    // A cut or a paste in the app belongs to the sentence
    for (part, new, whole) in [(NSRange(location: 3, length: 2), "Mina", "안녕 Mina?"), (NSRange(location: 2, length: 3), "", "안녕?"), (NSRange(location: 6, length: 0), " baro.dev", "안녕 하하? baro.dev"), (NSRange(location: 3, length: 0), "\u{1F600}", "안녕 \u{1F600}하하?")] {
        for chromium in [true, false] {
            s = Session.new("dkssud gkgk?", chromium: chromium)
            s.translator.reply(.done("Hi, haha?"))
            s.field.click(part, s.controller)
            s.wait(0.1)
            if chromium { s.key(kVK_ANSI_V, "v", .command) }
            s.field.paste(new)
            s.wait(0.7)
            expect(s.translator.asked.last, whole, chromium ? "Chromium" : "native")
            s.translator.reply(.done("Done"))
            expect(InputController.panel.owner, .typing, whole)
            expect(s.key(kVK_Return), false)
            s.wait()
            expect(s.field.text, "Done")
        }
    }
    // But something else in its place does not, and neither does what comes after it
    for new in ["a whole new text", "", "안녕 하하?\nand more"] {
        s = Session.new("dkssud gkgk?")
        s.translator.reply(.done("Hi, haha?"))
        s.field.click(NSRange(location: 6, length: 0), s.controller)
        s.wait(0.1)
        s.field.selection = NSRange(location: 0, length: 6)
        s.field.paste(new)
        s.wait(1.7)
        expect(s.translator.asked.last, "안녕 하하?")
        expect(InputController.panel.owner, nil, new)
        expect(s.key(kVK_Return), true)
    }
}
