import AppKit
import InputMethodKit

/// Features that meet. Each goes on as if the other were not there, unless they have something to do with each other.
func togetherTests() {
    Settings[.everywhere] = false  // nothing here looks into the app that is really in front
    returnOnHighlightTests()
    terminalTests()
    movedOnTests()
    typedAndHighlightedTests()
    escapeTests()
    clipboardTests()
    optionTests()
    passwordTests()
    appSwitchTests()
    restartTests()
    windowTests()
    Settings[.everywhere] = true
}

private let station = "Where is the station?", someplace = Panel.Place(first: NSRect(x: 400, y: 500, width: 300, height: 16), last: NSRect(x: 400, y: 500, width: 300, height: 16))

private extension Session {
    /// A field with some text in it that Baro has nothing to do with.
    static func with(_ text: String, chromium: Bool = false, app: String = "test") -> Session {
        Highlighter.shared.dismiss()
        let session = Session(app: app)
        session.field.isChromium = chromium
        session.field.insertText(text, replacementRange: InputController.nowhere)
        return session
    }

    /// Selects something in the field with the mouse.
    func drag(_ location: Int, _ length: Int) {
        field.click(NSRange(location: location, length: length), controller)
        Highlighter.shared.released(from: NSPoint(x: 10, y: 10), to: NSPoint(x: 90, y: 10), isSelecting: false)
        wait(0.1)
    }
}

/// Return on a highlight in a browser, which gives the page every key that leaves no trace.
private func returnOnHighlightTests() {
    // Before the translation is there, and once more out of impatience. The page would send the original
    var s = Session.with("Hi. \(station) Bye.", chromium: true)
    s.drag(4, 21)
    for _ in 1...2 {
        expect(s.key(kVK_Return), false, "Return is not for the page yet")
        s.wait()
        expect(s.field.text, "Hi. \(station) Bye.")
    }
    s.translator.reply(.done("역이 어디예요?"))
    expect(s.field.text, "Hi. 역이 어디예요? Bye.")
    expect(s.key(kVK_Return), true)

    // A translation of a single character
    s = .with("Yes.", chromium: true)
    s.drag(0, 4)
    s.translator.reply(.done("네"))
    expect(s.key(kVK_Return), false, "a single character")
    s.wait()
    expect(s.field.text, "네")

    // The translation arrives while the caret is away for a moment, and Return is pressed again after that
    s = .with("Hi. \(station) Bye.", chromium: true)
    s.drag(4, 21)
    s.key(kVK_Return)
    s.wait()
    s.controller.deactivateServer(s.field)
    s.translator.reply(.done("역이 어디예요?"))
    s.controller.activateServer(s.field)
    s.key(kVK_Return)
    s.wait()
    expect(s.field.text, "Hi. 역이 어디예요? Bye.")

    // The answer is on its way already when Return is pressed, or the user clicks right after it
    for isAnswered in [true, false] {
        s = .with(station, chromium: true)
        s.drag(0, 21)
        let translator = s.translator
        if isAnswered { DispatchQueue.main.async { translator.reply(.done("역이 어디예요?")) } }
        s.key(kVK_Return)
        if !isAnswered { Highlighter.shared.dismiss() }
        s.wait()
        expect(s.field.text, isAnswered ? "역이 어디예요?" : station)
    }
}

/// Ghostty tells what is selected in it, like a text field, but nothing can take the place of that.
private func terminalTests() {
    func session(_ text: String) -> Session { .with(text, chromium: true, app: "com.mitchellh.ghostty") }  // it does not know its length either
    let output = "error: could not find the file you asked for"
    for isReady in [true, false] {
        let s = session(output)
        s.drag(0, output.count)
        expect(InputController.panel.owner, .highlight)
        if isReady { s.translator.reply(.done("오류: 요청한 파일을 찾을 수 없습니다")) }
        expect(s.key(kVK_Return), true, "Return is for the shell")
        s.translator.reply(.done("오류: 요청한 파일을 찾을 수 없습니다"))
        s.wait()
        expect(s.field.text, output, "nothing is typed at the prompt")
    }

    // Esc would interrupt the program that runs in it
    var s = session(output)
    s.drag(0, output.count)
    expect(s.key(kVK_Escape), false, "Esc is only for the window")
    s.wait()
    expect(InputController.panel.owner, nil)
    expect(s.field.text, output)

    // A single word is more likely a name there, as in any terminal
    s = session(output)
    s.drag(0, 5)
    expect(s.translator.asked, [])
}

/// Something else is selected by the time Return is pressed or the translation arrives.
private func movedOnTests() {
    // ⌘F, and what was looked for last time is selected in the other field
    for isClick in [false, true] {
        let s = Session.with(station), search = Field(), other = InputController()
        s.drag(0, 21)
        s.translator.reply(.done("역이 어디예요?"))
        search.insertText("ticket", replacementRange: InputController.nowhere)
        search.selection = NSRange(location: 0, length: 6)
        s.key(kVK_ANSI_F, "f", .command)
        s.controller.deactivateServer(s.field)
        other.activateServer(search)
        if isClick {
            InputController.panel.onReturn()
        } else {
            expect(other.handle(Session.event(kVK_Return, "\r"), client: search), false, "Return finds the next one")
        }
        expect(search.text, "ticket", isClick ? "the green key" : "Return")
        expect(InputController.panel.owner, nil)
        other.deactivateServer(search)
    }

    // ⌘A, and there is nothing to translate in all of it
    let code = "x = foo(bar[1]) + baz;\ny = foo(bar[2]) + baz;\nz = foo(bar[3]) + baz;\n" + station
    var s = Session.with(code)
    s.drag(code.count - 21, 21)
    s.translator.reply(.done("역이 어디예요?"))
    s.key(kVK_ANSI_A, "a", .command)
    s.field.selection = NSRange(location: 0, length: code.count)
    s.wait(0.6)
    expect(InputController.panel.owner, nil, "the translation of something else")
    expect(s.key(kVK_Return), true)
    expect(s.field.text, code, "all of it")

    // ⌘A, and all of it is only one space more
    s = .with(station + " ")
    s.drag(0, 21)
    s.translator.reply(.done("역이 어디예요?"))
    s.key(kVK_ANSI_A, "a", .command)
    s.field.selection = NSRange(location: 0, length: 22)
    s.wait(0.6)
    expect(s.key(kVK_Return), false)
    expect(s.field.text, "역이 어디예요?")

    // Return, and ⌘A before the translation arrives
    s = .with("Hi. " + station)
    s.drag(4, 21)
    s.key(kVK_Return)
    s.key(kVK_ANSI_A, "a", .command)
    s.field.selection = NSRange(location: 0, length: 25)
    s.translator.reply(.done("역이 어디예요?"))
    expect(s.field.text, "Hi. " + station, "all of it, by itself")

    // The text of a page that was slow to say it arrives when the user is typing already
    s = Session()
    s.type("dkssud?")
    Highlighter.shared.show(station, at: someplace, isReplaceable: false)
    expect(InputController.panel.owner, .typing)
    s.translator.reply(.done("Hi?"))
    s.key(kVK_Return)
    expect(s.field.text, "Hi?")
    Highlighter.shared.dismiss()
}

/// The typed text and the highlighted one share the window, and each has its own translation under way.
private func typedAndHighlightedTests() {
    let panel = InputController.panel
    func highlight(_ text: String) { Highlighter.shared.show(text, at: someplace, isReplaceable: false) }

    // Something is read in another app before the English of the typed text is there, with and without Return pressed. It still
    // finds its way, whether it arrives in the meantime or when the caret is back
    for (isReturnPressed, isEarly) in [(true, true), (true, false), (false, true), (false, false)] {
        let s = Session()
        s.type("dkssud?")
        if isReturnPressed { s.key(kVK_Return) }
        s.controller.deactivateServer(s.field)
        highlight(station)
        if isEarly { s.translator.reply(.done("Hi?"), to: .typing) }
        expect(panel.owner, .highlight, "nobody takes the window away from whoever is reading")
        s.translator.reply(.done("역이 어디예요?"), to: .reading)
        expect(panel.window.contentView!.all(PanelText.self).first!.content.string, "역이 어디예요?")
        Highlighter.shared.dismiss()
        s.controller.activateServer(s.field)
        s.wait(0.1)
        if !isEarly {
            expect(panel.owner, .typing)
            s.translator.reply(.done("Hi?"), to: .typing)
        }
        if !isReturnPressed { s.key(kVK_Return) }
        s.wait()
        expect(s.field.text, "Hi?")
        expect(s.translator.asked, ["안녕?", "korean: \(station)"])
        s.key(kVK_Escape)
    }

    // If that fails, it is not tried again and again, but Return tries once more
    var s = Session()
    s.type("dkssud?")
    s.key(kVK_Return)
    s.blink()
    s.translator.reply(.failed)
    s.wait(1.2)
    expect(s.translator.asked.count, 1)
    s.key(kVK_Return)
    s.wait()
    expect(s.translator.asked.count, 2)
    s.translator.reply(.done("Hi?"))
    expect(s.field.text, "Hi?")

    /// "안녕하세요 반갑습니다", with one of the words highlighted.
    func highlighted(_ word: String = "반갑습니다", _ english: String = "nice to meet you") -> Session {
        let s = Session(), range = ("안녕하세요 반갑습니다" as NSString).range(of: word)
        s.type("dkssudgktpdy qksrkqtmqslek")
        s.wait(0.2)
        s.translator.reply(.done("Hello, nice to meet you"))
        s.drag(range.location, range.length)
        s.translator.reply(.done(english))
        expect(panel.owner, .highlight)
        return s
    }

    // The app takes the caret away for a moment, or something is copied: the highlight stays
    for disturb in [{ s.blink() }, { s.key(kVK_ANSI_C, "c", .command) }] {
        s = highlighted()
        disturb()
        s.wait(0.6)
        expect(panel.owner, .highlight, "it stays")
        s.key(kVK_Return)
        expect(s.field.text, "안녕하세요 nice to meet you")
    }

    // Whoever closes it has the English of all of it back, and sees what Return is going to do
    for close in [{ s.key(kVK_Escape) }, { panel.onClose(); return false }] {
        for isInserting in [true, false] {
            s = highlighted()
            expect(close(), false)
            s.wait(0.1)
            expect(panel.owner, .typing)
            s.key(isInserting ? kVK_Return : kVK_Escape)
            s.wait(0.1)
            expect(panel.owner, nil)
            expect(s.key(kVK_Return), true)
            expect(s.field.text, isInserting ? "Hello, nice to meet you" : "안녕하세요 반갑습니다")
        }
    }

    // Whoever puts in the English of a part wants the rest to stay. The next Return sends it
    for (word, english) in [("반갑습니다", "nice to meet you"), ("안녕하세요", "Hi"), ("안녕하세요", "Hello there, my friend")] {
        s = highlighted(word, english)
        s.key(kVK_Return)
        let result = "안녕하세요 반갑습니다".replacingOccurrences(of: word, with: english)
        expect(s.field.text, result)
        s.wait(0.1)
        expect(panel.owner, nil)
        expect(s.key(kVK_Return), true)
        s.wait()
        expect(s.field.text, result)
        s.type("dkssud")
        expect(panel.window.contentView!.all(PanelText.self).first!.content.string.contains("Hello"), false, "its English is gone, too")
        s.key(kVK_Escape)
    }

    // ⌘⌫ and ⌘X take the highlighted word away, and typing goes on with the rest
    for isCut in [false, true] {
        s = highlighted()
        s.key(isCut ? kVK_ANSI_X : kVK_Delete, isCut ? "x" : "\u{7F}", .command)
        if isCut { s.field.paste("") }
        expect(Highlighter.shared.isShowing, false)
        s.wait(0.2)
        expect(panel.owner, .typing)
        expect(s.key(kVK_Return), false)
        s.wait()
        s.translator.reply(.done("Hello"))
        s.wait()
        expect(s.field.text, "Hello", isCut ? "⌘X" : "⌘⌫")
        s.key(kVK_Escape)
        Highlighter.shared.dismiss()
    }

    // The highlight was in another place. Then the window goes back to the typed text
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    s.blink()
    highlight(station)
    s.key(kVK_Escape)
    s.wait(0.1)
    expect(panel.owner, .typing)
    s.key(kVK_Escape)
}

/// Esc closes the window. In a page it might close a dialog as well, or end the editing of a message.
private func escapeTests() {
    var s = Session()
    s.field.isChromium = true
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    s.blink()
    expect(s.key(kVK_Escape), false, "with kept text")
    s.wait()
    expect([s.field.text, s.field.marked], ["안녕?", ""])
    expect(s.key(kVK_Escape), true)

    s = .with(station, chromium: true)
    s.drag(9, 11)
    expect(s.key(kVK_Escape), false, "with a highlight")
    s.wait()
    expect([s.field.text, s.field.marked], [station, ""])
    expect(s.key(kVK_Escape), true)
}

/// What the user has copied is still there after Baro has read a text by copying it.
private func clipboardTests() {
    let clipboard = NSPasteboard(name: .init("dev.baro.tests.copy"))
    func copy(_ text: String) {
        clipboard.clearContents()
        clipboard.setString(text, forType: .string)
    }
    for (seconds, before) in [(0.4, 0.4), (1.5, 1.2), (1.5, 5)] {
        copy("copied")
        Selection.userCopied = Date() - before
        expect(Selection.copied(to: clipboard, within: seconds) { copy("highlighted"); return true }, "highlighted")
        expect(clipboard.string(forType: .string), "copied", "⌘C \(before) s before")
    }
    copy("old")
    expect(Selection.copied(to: clipboard, within: 0.4) { copy("both"); Selection.userCopied = Date(); return true }, "both")
    expect(clipboard.string(forType: .string), "both", "⌘C in the meantime")
    clipboard.releaseGlobally()
    Selection.userCopied = .distantPast
}

/// The options for one kind of translation leave the other alone.
private func optionTests() {
    let panel = InputController.panel
    func highlight(_ text: String) { Highlighter.shared.show(text, at: someplace, isReplaceable: false) }

    var s = Session()
    s.type("dkssud?")
    s.wait()
    s.translator.reply(.done("Hi?"))
    for change in [s.controller.toggleHighlights, s.controller.toggleTerms, s.controller.chooseEnglish, s.controller.toggleHighlights, s.controller.toggleTerms, s.controller.chooseKorean] {
        change(nil)
        expect(panel.owner, .typing)
    }
    s.wait()
    expect(s.translator.asked, ["안녕?"])
    s.key(kVK_Return)
    expect(s.field.text, "Hi?")
    s.controller.deactivateServer(s.field)
    highlight(station)
    s.controller.toggleTyping(nil)
    s.controller.toggleTyping(nil)
    expect(panel.owner, .highlight)
    s.translator.reply(.done("역이 어디예요?"), to: .reading)
    expect(panel.window.contentView!.all(PanelText.self).first!.content.string, "역이 어디예요?")
    Highlighter.shared.dismiss()

    // Translation while typing is switched off with the window open, and on again
    s = Session()
    s.type("dkssud gk")
    s.wait()
    s.translator.reply(.done("Hi"))
    expect(panel.owner, .typing)
    s.controller.toggleTyping(nil)
    expect(panel.owner, nil, "the window goes at once")
    expect(s.field.marked, "안녕 하", "but not what is being typed")
    s.translator.reply(.done("Hi there"))
    expect(panel.owner, nil)
    s.controller.toggleTyping(nil)
    expect(panel.owner, .typing, "and comes back")
    s.key(kVK_Escape)

    // Off while Return is waiting: there will be no English, so the Korean stays, and Return is for the app again
    s = Session()
    s.type("dkssud")
    s.key(kVK_Return)
    s.wait()
    s.controller.toggleTyping(nil)
    expect(s.field.text, "안녕")
    expect(s.field.marked, "")
    s.type("gkgk")
    expect(s.key(kVK_Return), true)
    expect(s.field.text, "안녕하하")
    s.controller.toggleTyping(nil)
    s.blink()
    expect(panel.owner, nil)

    // Off while the text is only kept
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    s.blink()
    expect(panel.owner, .typing)
    s.controller.toggleTyping(nil)
    expect(panel.owner, nil)
    s.blink()
    expect(panel.owner, nil, "and stays away")
    expect(s.key(kVK_Return), true)
    expect(s.field.text, "안녕?")
    s.controller.toggleTyping(nil)

    // Another writer starts at once with what is in the window, and only then
    s = Session()
    s.type("dkssud?")
    s.wait()
    s.translator.reply(.done("Hi?"))
    s.controller.chooseGemini(nil)
    s.wait()
    expect(s.translator.asked, ["안녕?", "안녕?"])
    s.translator.reply(.done("Hey?"))
    s.key(kVK_Return)
    expect(s.field.text, "Hey?")
    s.controller.chooseClaude(nil)
    s.wait()
    expect(s.translator.asked.count, 2)

    // Highlights are switched off while one is on the screen
    s = Session()
    s.controller.deactivateServer(s.field)
    highlight(station)
    s.controller.toggleHighlights(nil)
    expect(panel.owner, nil)
    s.translator.reply(.done("역이 어디예요?"))
    expect(panel.owner, nil)
    s.controller.toggleHighlights(nil)

    // The model on this Mac takes its 5 GB of memory ahead of time only for whoever translates while typing
    s = Session()
    expect(s.translator.warmed, 1)
    s.controller.toggleTyping(nil)
    s = Session()
    expect(s.translator.warmed, 0)
    s.controller.toggleTyping(nil)
    expect(s.translator.warmed, 1)
}

/// Where a password may be typed, Baro is a plain Korean keyboard, and nothing goes to a server.
private func passwordTests() {
    var s = Session(app: "com.1password.1password")
    s.type("dkssud?")
    s.wait(0.2)
    expect(s.field.text, "안녕?")
    s.drag(0, 3)
    expect(s.translator.asked, [], "a password manager")
    expect([s.translator.warmed, InputController.panel.owner == nil ? 0 : 1], [0, 0])

    // sudo in a terminal. The user may have been in the middle of something else
    for app in ["com.mitchellh.ghostty", "com.apple.Terminal", "test"] {
        s = Session(app: app)
        s.type("dkssud ")
        s.wait()
        s.translator.reply(.done("Hi"))
        expect(InputController.panel.owner, .typing)
        InputController.isSecure = { true }
        s.type("gktpdy")
        expect(InputController.panel.owner, nil, "a password")
        s.type("!")
        s.wait(0.2)
        expect(s.field.text, "안녕 하세요!")
        expect(s.key(kVK_Return), true)
        s.drag(0, 6)
        expect(s.translator.asked, ["안녕"])
        expect(Menu.make().items[0].title.contains("password"), true)
        InputController.isSecure = { false }
        s.type("dkssud?")
        s.wait()
        expect(s.translator.asked, ["안녕", "안녕?"], "and on as before")
        s.key(kVK_Escape)
    }
}

/// The user looks something up in another app and comes back.
private func appSwitchTests() {
    for isClickFirst in [true, false] {
        let s = Session()
        s.field.isChromium = true
        s.type("dkssud?")
        s.translator.reply(.done("Hi?"))
        InputController.clicked(at: NSPoint(x: 1200, y: 700))  // on the window of the other app
        if isClickFirst { InputController.appChanged(to: "com.apple.Preview") }
        s.controller.deactivateServer(s.field)
        if !isClickFirst { InputController.appChanged(to: "com.apple.Preview") }
        s.wait(0.4)
        InputController.appChanged(to: "test")
        s.controller.activateServer(s.field)
        s.wait(0.1)
        expect(InputController.panel.owner, .typing, "the translation is back")
        s.key(kVK_Escape)
        s.wait()
    }

    // The panel of Spotlight closes, and the caret is in the app below it. macOS does not say that the app has changed
    let s = Session(app: "com.apple.Spotlight"), below = Field(), other = InputController()
    s.type("dkssud?")
    s.controller.deactivateServer(s.field)
    other.activateServer(below)
    s.wait(0.05)
    expect(InputController.panel.owner, nil, "the window goes with Spotlight")
    other.deactivateServer(below)
}

/// Baro was updated or has crashed. The app in front goes on as if nothing had happened, and the first key has to tell which one it is.
private func restartTests() {
    // Ghostty would do something of its own with ⌥← and send what Return ends
    var s = Session(app: "com.mitchellh.ghostty", isAnnounced: false)
    s.field.isTerminal = true
    expect(InputController.active == nil, true)
    s.type("dkssud gkgk")
    expect(InputController.active === s.controller, true)
    expect(s.key(kVK_LeftArrow, "", .option), false)
    expect(s.field.marked, "안녕 ▏하하")
    s.wait(0.2)
    s.translator.reply(.done("Hi haha"))
    expect(s.key(kVK_Return), false)
    expect(s.field.text, "Hi haha")

    // A password manager
    s = Session(app: "com.1password.1password", isAnnounced: false)
    s.type("dkssud? ")
    s.wait(0.2)
    expect(s.translator.asked, [])
    expect(s.field.text, "안녕?")

    // A click on the green key
    s = Session(isAnnounced: false)
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    expect(InputController.panel.window.contentView!.first(ReturnKey.self)!.accessibilityPerformPress(), true)
    expect(s.field.text, "Hi?")

    // The caret is somewhere else, and a late key does not matter for long
    let other = Session()
    s.key(kVK_LeftArrow)
    other.type("dk")
    expect(InputController.active === other.controller, true)
    other.key(kVK_Escape)
}

/// The window itself.
private func windowTests() {
    let window = InputController.panel.window
    let text = window.contentView!.all(PanelText.self).first!
    var clipboard: String? { Panel.clipboard.string(forType: .string) }
    func mouse(_ type: NSEvent.EventType, _ word: String, clicks: Int = 1) {
        let index = (text.content.string as NSString).range(of: word).location
        let glyphs = text.layout.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
        let rect = text.layout.boundingRect(forGlyphRange: glyphs, in: text.container)
        window.sendEvent(NSEvent.mouseEvent(
            with: type, location: text.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!)
    }
    func doubleClick(_ word: String) { for (type, clicks) in [(.leftMouseDown, 1), (.leftMouseUp, 1), (.leftMouseDown, 2), (.leftMouseUp, 2)] as [(NSEvent.EventType, Int)] { mouse(type, word, clicks: clicks) } }

    func copyInApp(_ text: String) {
        Panel.clipboard.clearContents()
        Panel.clipboard.setString(text, forType: .string)
    }

    // ⌘C with a word selected in it. Without the permission only the input method hears of the key, and with it Baro hears twice
    var s = Session.with(station)
    for isAllowed in [false, true] {
        s.drag(0, 21)
        s.translator.reply(.done("역이 어디예요?"))
        doubleClick("어디")
        expect(clipboard, "어디예요")
        if isAllowed { Highlighter.shared.sawKey(Session.event(kVK_ANSI_C, "c", .command)) }
        s.key(kVK_ANSI_C, "c", .command)
        copyInApp(station)
        s.wait(0.1)
        expect(clipboard, "어디예요", "the word in the window")
        s.key(kVK_Escape)
        copyInApp("something else")
        s.wait(0.1)
        expect(clipboard, "something else", "copied right after that")
    }

    // ⌘C with words selected in it, and it is closed before the app has copied anything: what comes later is not Baro's
    s = Session()
    s.controller.deactivateServer(s.field)
    Highlighter.shared.show(station, at: someplace, isReplaceable: false)
    s.translator.reply(.done("역이 어디예요?"))
    doubleClick("어디")
    expect(clipboard, "어디예요")
    InputController.panel.copyAfterApp()
    Highlighter.shared.dismiss()
    Highlighter.shared.show("Where is the exit?", at: someplace, isReplaceable: false)
    s.translator.reply(.done("출구가 어디예요?"))
    copyInApp("something else")
    s.wait(0.1)
    expect(clipboard, "something else")
    Highlighter.shared.dismiss()

    // But then something is selected in the underlined text, and ⌘C means that. With the permission the key is seen twice
    s = Session()
    s.field.isChromium = true
    s.type("dkssud gktpdy")
    s.translator.reply(.done("Hello there"))
    doubleClick("there")
    s.key(kVK_LeftArrow, "", [.shift, .option])
    Highlighter.shared.sawKey(Session.event(kVK_ANSI_C, "c", .command))
    s.key(kVK_ANSI_C, "c", .command)
    s.wait(0.1)
    expect(clipboard, "하세요", "the underlined text")
    s.key(kVK_Escape)

    // It is only the beginning of a long text, also when the model on this Mac translates it
    let endless = String(repeating: "The train leaves at noon, as it does every day. ", count: 200)
    s = .with(endless)
    s.drag(0, endless.count)
    s.translator.reply(.switched("No internet connection, using Hy-MT3 7B on this Mac"))
    let notice = window.contentView!.all(NSTextField.self).first { $0.cell!.wraps }!.stringValue
    expect(notice.contains("No internet connection") && notice.contains("The first 4,991 of 9,600 characters"), true, notice)
    Highlighter.shared.dismiss()

    // The text gets shorter while the mouse is held down on the end of it, and then the mouse moves
    s = .with(station)
    s.drag(0, 21)
    s.translator.reply(.preview("역이 어디예요? 다음 기차는 언제 떠나요?"))
    mouse(.leftMouseDown, "떠나요")
    s.translator.reply(.switched("No internet connection, using Hy-MT3 7B on this Mac"))
    s.translator.reply(.preview("역이 어디"))
    mouse(.leftMouseDragged, "역이")
    mouse(.leftMouseUp, "역이")
    expect(text.selection, nil)
    Highlighter.shared.dismiss()
}
