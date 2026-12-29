import AppKit
import InputMethodKit

func highlightTests() {
    func drag(_ s: Session, _ range: NSRange) {
        s.field.click(range, s.controller)
        Highlighter.shared.released(from: NSPoint(x: 10, y: 10), to: NSPoint(x: 90, y: 10), isSelecting: false)
        s.wait(0.1)
    }

    // Dragging over what was just typed keeps its translation, and Return puts it in
    var s = Session()
    s.type("dkssudgktpdy qksrkqtmqslek")
    drag(s, NSRange(location: 0, length: 11))
    expect(s.translator.asked.last, "english: 안녕하세요 반갑습니다")
    expect(InputController.panel.owner, .highlight)
    s.translator.reply(.done("Hi, nice to meet you"))
    expect(s.key(kVK_Return), false)
    expect(s.field.text, "Hi, nice to meet you")
    expect(InputController.panel.owner, nil)
    expect(s.key(kVK_Return), true)

    // Part of a text, with Return before the translation is there
    s = Session()
    s.type("wlrma dkssud?")
    s.key(kVK_Escape)
    drag(s, NSRange(location: 3, length: 3))
    expect(s.key(kVK_Return), false)
    expect(s.field.text, "지금 안녕?")
    s.translator.reply(.preview("H"))
    s.translator.reply(.done("Hi?"))
    expect(s.field.text, "지금 Hi?")

    // English becomes Korean. The terms are for reading, not for the text field
    s = Session()
    s.field.insertText("Where is the station?", replacementRange: InputController.nowhere)
    drag(s, NSRange(location: 0, length: 21))
    expect(s.translator.asked, ["korean: Where is the station?"])
    s.translator.reply(.done("역이 어디예요?\n---\nstation: 역"))
    s.key(kVK_Return)
    expect(s.field.text, "역이 어디예요?")

    // Esc and typing take the panel away; ⌘C does not
    for (code, characters, flags, isTaken) in [(kVK_Escape, "", [], true), (0, "a", [], true), (8, "c", .command, false)]
        as [(Int, String, NSEvent.ModifierFlags, Bool)] {
        s = Session()
        s.type("dkssud?")
        s.key(kVK_Escape)
        drag(s, NSRange(location: 0, length: 3))
        expect(InputController.panel.owner, .highlight)
        s.key(code, characters, flags)
        expect(InputController.panel.owner != .highlight, isTaken)
        Highlighter.shared.dismiss()
    }

    // Outside of a text field, the keys that scroll a page leave the panel open
    for (code, isTaken) in [(kVK_Space, false), (kVK_PageDown, false), (kVK_DownArrow, false), (kVK_Escape, true), (kVK_ANSI_A, true)] {
        s = Session()
        s.controller.deactivateServer(s.field)
        Highlighter.shared.show("Where is the station?", at: Panel.Place(first: s.field.line, last: s.field.line), isReplaceable: false)
        Highlighter.shared.sawKey(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code))!)
        expect(InputController.panel.owner != .highlight, isTaken, "key \(code)")
        Highlighter.shared.dismiss()
    }

    // Once the user has dragged the panel away, it stays there while the rest of the translation arrives
    s = Session()
    s.controller.deactivateServer(s.field)
    let window = InputController.panel.window
    Highlighter.shared.show("Where is the station?", at: Panel.Place(first: s.field.line, last: s.field.line), isReplaceable: false)
    let top = NSPoint(x: window.frame.minX, y: window.frame.maxY)
    window.setFrameOrigin(NSPoint(x: window.frame.minX + 70, y: window.frame.minY - 90))
    for text in ["역이", "역이 어디예요?\n---\nstation: 역", "역이 어디예요?\n---\nstation: 역\nplatform: 승강장"] {
        s.translator.reply(.preview(text))
        expect(NSPoint(x: window.frame.minX - top.x, y: window.frame.maxY - top.y), NSPoint(x: 70, y: -90), text)
    }
    Highlighter.shared.dismiss()
    Highlighter.shared.show("Where is the exit?", at: Panel.Place(first: s.field.line, last: s.field.line), isReplaceable: false)
    expect(NSPoint(x: window.frame.minX, y: window.frame.maxY), top, "the next one is at its text again")
    Highlighter.shared.dismiss()

    // A click selects nothing, and with the switch off nothing happens at all
    s = Session()
    s.type("dkssud?")
    s.key(kVK_Escape)
    Highlighter.shared.released(from: .zero, to: .zero, isSelecting: false)
    s.wait(0.1)
    expect(InputController.panel.owner, nil)
    Settings[.highlights] = false
    drag(s, NSRange(location: 0, length: 3))
    expect(InputController.panel.owner, nil)
    Settings[.highlights] = true

    // Without translation Baro is a plain Korean keyboard that lets go of every word
    Settings[.typing] = false
    s = Session()
    s.type("dkssud gkgk")
    expect(s.field.text, "안녕 ")
    expect(s.field.marked, "하하")
    expect(s.key(kVK_Return), true)
    expect(s.field.text, "안녕 하하")
    expect(s.translator.asked, [])
    Settings[.typing] = true
}

func passageTests() {
    // What to translate into
    expect(Passage.target(of: "이 함수는 thread safe 하지 않다"), .english)
    expect(Passage.target(of: "We attribute this gap to the draft model."), .korean)
    expect(Passage.target(of: "straggler"), .korean)
    expect(Passage.target(of: "申し訳ありませんが、明日の会議は延期させてください。"), .korean)
    Settings.foreign = .english
    expect(Passage.target(of: "申し訳ありませんが、明日の会議は延期させてください。"), .english)
    expect(Passage.target(of: "Wo ist hier der nächste Bahnhof, bitte?"), .english)
    expect(Passage.target(of: "Where is the nearest station, please?"), .korean, "English always becomes Korean")
    Settings.foreign = .korean

    // What to leave alone
    for text in ["getUserName", "https://example.com/a/b", "128", "~/Library/Caches", "x = foo(bar[1]) + baz;", "a", "for (int i = 0; i < n; i++) { sum += a[i]; }"] {
        expect(Passage.target(of: text), nil, text)
    }
    expect(Passage.target(of: "return value", inCode: true), nil)
    expect(Passage.target(of: "The cache is only warm after the first request.", inCode: true), .korean)

    // Where passwords live
    for app in ["com.1password.1password", "com.bitwarden.desktop", "com.apple.Passwords", "com.apple.keychainaccess", "org.keepassxc.keepassxc"] {
        expect(Highlighter.holdsSecrets(app), true, app)
    }
    for app in ["com.apple.Preview", "com.google.Chrome", "com.kakao.KakaoTalkMac", nil] {
        expect(Highlighter.holdsSecrets(app), false, app ?? "none")
    }

    // Lines of a PDF
    expect(
        Passage.unwrap("We attribute this gap largely to the fact that the trans-\nformer, being trained on the same data, is con\u{FB01}dent\nmost of the time."),
        "We attribute this gap largely to the fact that the transformer, being trained on the same data, is confident most of the time.")
    expect(Passage.unwrap("Hi Anna,\nthanks for the update!\n\nSee you"), "Hi Anna,\nthanks for the update!\n\nSee you")

    // The answer, while it is being written too
    expect(Passage.parts(of: "느리다.\n---\nstraggler: 혼자 늦는 작업").terms.first?.meaning, "혼자 늦는 작업")
    expect(Passage.parts(of: "느리다.\n--").text, "느리다.")
    expect(Passage.parts(of: "느리다.\n---\nstrag").terms.count, 0)

    // Nobody types like a typesetter
    expect(Voice.tidy("I’d say “no” — sorry.", for: "안 될 것 같아요"), "I'd say \"no\", sorry")
}
