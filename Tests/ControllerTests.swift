import AppKit
import InputMethodKit

func controllerTests() {
    markupTests()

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

/// Formulas, code and bold text, right at the beginning of a sentence too.
func markupTests() {
    for (keys, korean, english) in [
        (#"$\rho$rk zmaus smfuwu."#, #"$\rho$가 크면 느려져."#, #"It slows down when $\rho$ is large."#),
        ("`main`dp dhffuwnj.", "`main`에 올려줘.", "Push it to `main`."),
        ("**wnddy**go.", "**중요**해.", "It's **important**."),
        ("~/.zshrc qhkwnj.", "~/.zshrc 봐줘.", "Take a look at ~/.zshrc."),
    ] {
        let s = Session()
        s.type(keys)
        s.wait()
        expect(s.field.marked, korean)
        expect(s.translator.asked.last, korean)
        s.translator.reply(.done(english))
        s.key(kVK_Return)
        expect(s.field.text, english, "nothing of the Korean is left before it")
    }

    // In a terminal, $ opens the menu of a coding assistant, and the keys arrive in the right order
    var s = Session(app: "com.mitchellh.ghostty")
    s.field.isTerminal = true
    expect(s.key(kVK_ANSI_4, "$"), true)
    s.type("\\")
    s.key(kVK_Return)
    s.wait()
    expect(s.field.text, "\\", "a line that goes on")
    expect(Session.pressedAgain, [kVK_Return])
    s.type("`main`dp dhffuwnj.")
    s.wait()
    expect(s.translator.asked.last, "`main`에 올려줘.")

    // * and a space begin a list, and ``` a block of code: the app has to see the key that does it
    for isChromium in [false, true] {
        s = Session()
        s.field.isChromium = isChromium
        s.type("*")
        expect(s.key(kVK_Space, " "), !isChromium)
        s.wait()
        expect(s.field.text, "*")
        expect(Session.pressedAgain, isChromium ? [kVK_Space] : [])
        s = Session()
        s.field.isChromium = isChromium
        s.type("``")
        expect(s.field.text, "``")
        expect(s.key(kVK_ANSI_Grave, "`"), true)
        s.type("`")
        expect(s.field.marked, "`", "a fourth one begins something new")
    }
}
