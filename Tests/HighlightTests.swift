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
    s.translator.reply(.done("역이 어디예요?\n§§§\nstation: 역"))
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
    let top = NSPoint(x: window.place.minX, y: window.place.maxY)
    window.setFrameOrigin(NSPoint(x: window.frame.minX + 70, y: window.frame.minY - 90))
    for text in ["역이", "역이 어디예요?\n§§§\nstation: 역", "역이 어디예요?\n§§§\nstation: 역\nplatform: 승강장"] {
        s.translator.reply(.preview(text))
        expect(NSPoint(x: window.place.minX - top.x, y: window.place.maxY - top.y), NSPoint(x: 70, y: -90), text)
    }
    Highlighter.shared.dismiss()
    Highlighter.shared.show("Where is the exit?", at: Panel.Place(first: s.field.line, last: s.field.line), isReplaceable: false)
    expect(NSPoint(x: window.place.minX, y: window.place.maxY), top, "the next one is at its text again")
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

/// Text that is selected with the keys.
func keyboardTests() {
    var held: NSEvent.ModifierFlags = []
    Highlighter.held = { held }
    var s = Session()
    func session(_ text: String) {
        Highlighter.shared.dismiss()
        s = Session()
        s.field.insertText(text, replacementRange: InputController.nowhere)
    }
    /// The app selects something at a key, and then the keys are let go.
    func select(_ range: NSRange, _ code: Int = kVK_ANSI_A, _ flags: NSEvent.ModifierFlags = .command) {
        s.key(code, "", flags)
        s.field.selection = range
    }
    let station = NSRange(location: 0, length: 21)

    // ⌘A and ⇧ with the arrows, but only once the keys are let go
    let ways: [(NSRange, Int, NSEvent.ModifierFlags)] = [
        (station, kVK_ANSI_A, .command), (station, kVK_ANSI_A, .control), (NSRange(location: 9, length: 12), kVK_LeftArrow, [.shift, .option]),
        (station, kVK_Home, .shift), (station, kVK_UpArrow, [.shift, .command]),
    ]
    for (index, (range, code, flags)) in ways.enumerated() {
        session("Where is the station\(index)")  // a different one each time
        held = flags
        select(range, code, flags)
        s.wait(0.6)
        expect(s.translator.asked, [], "\(code): not while the keys are down")
        held = []
        s.wait(0.6)
        expect(s.translator.asked, ["korean: " + (s.field.all as String).suffix(range.length)], "\(code)")
        s.translator.reply(.done("역이 어디예요?"))
        s.key(kVK_Return)
        expect(s.field.text, range == station ? "역이 어디예요?" : "Where is 역이 어디예요?")
    }

    // Plain arrows select nothing, and whoever goes on with another key wanted something else
    let others: [(Int, Int, String, NSEvent.ModifierFlags)] = [
        (kVK_ANSI_A, kVK_ANSI_C, "c", .command), (kVK_ANSI_A, kVK_Delete, "", []), (kVK_ANSI_A, 0, "x", []), (kVK_LeftArrow, 0, "", []),
    ]
    for (first, then, characters, flags) in others {
        session("Where is the station?")
        select(first == kVK_ANSI_A ? station : NSRange(location: 3, length: 0), first, first == kVK_ANSI_A ? .command : [])
        s.wait(0.1)
        if first == kVK_ANSI_A { s.key(then, characters, flags) }
        s.wait(0.6)
        expect(s.translator.asked, [], "\(first), \(then)")
    }

    // The translation of what was just typed is there already, and stays. Return still puts it in.
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi?"))
    select(NSRange(location: 0, length: 3))
    s.wait(0.6)
    expect(InputController.panel.owner, .typing)
    expect(s.translator.asked.count, 1)
    s.key(kVK_Return)
    s.wait(0.05)
    expect(s.field.text, "Hi?")

    // With more than that in the field, all of it is translated
    s = Session()
    s.field.insertText("내일 봐요. ", replacementRange: InputController.nowhere)
    s.type("dkssud?")
    select(NSRange(location: 0, length: 10))
    s.wait(0.6)
    expect(InputController.panel.owner, .highlight)
    expect(s.translator.asked.last, "english: 내일 봐요. 안녕?")

    // Once it is closed, only ⌘A brings it back, or a different selection. While it is open, ⌘A leaves it alone.
    session("Where is the station?")
    select(station)
    s.wait(0.6)
    s.translator.reply(.done("역이 어디예요?"))
    select(station)
    s.wait(0.6)
    expect(s.translator.asked.count, 1)
    expect(InputController.panel.window.isOpen, true)
    s.key(kVK_Escape)
    select(station, kVK_RightArrow, .shift)
    s.wait(0.6)
    expect(s.translator.asked.count, 1, "nothing new")
    select(station)
    s.wait(0.6)
    expect(s.translator.asked.count, 2)
    s.key(kVK_Escape)
    select(NSRange(location: 0, length: 20), kVK_LeftArrow, .shift)
    s.wait(0.6)
    expect(s.translator.asked.last, "korean: Where is the station")

    // Of a very long text only the beginning, which must not take the place of all of it
    let endless = String(repeating: "The train leaves at noon, as it does every day. ", count: 200)
    session(endless)
    select(NSRange(location: 0, length: endless.utf16.count))
    s.wait(0.6)
    let asked = s.translator.asked.last ?? ""
    expect(asked.hasSuffix("every day."), true, String(asked.suffix(20)))
    expect((4000...Passage.longest).contains(asked.count - 8), true, "\(asked.count)")
    s.translator.reply(.done("기차는 매일 정오에 떠난다."))
    s.key(kVK_Return)
    expect(s.field.text, endless)

    // Where the panel goes when nobody knows where the text is, or when it is everywhere
    let page = NSRect(x: 100, y: 100, width: 900, height: 700)
    for bounds in [nil, page, page.insetBy(dx: 40, dy: -2000), NSRect(x: 5000, y: 0, width: 10, height: 10)] as [NSRect?] {
        let place = Highlighter.place(bounds, within: page)
        expect(place.isWindow, true)
        let spot = Spot(at: place, indent: 16, on: NSRect(x: 0, y: 0, width: 1600, height: 1000)) { _ in 200 }
        expect(abs(spot.x + spot.width / 2 - page.midX) < 1, true)
        expect(page.insetBy(dx: 0, dy: 100).contains(NSPoint(x: page.midX, y: spot.top(for: 200))), true)
    }
    let field = Highlighter.place(NSRect(x: 200, y: 50, width: 300, height: 90), within: page)  // some of it is below the window
    expect([field.first.maxY, field.last.minY], [140, 100])
    expect(field.isWindow, false)

    // When only its first line is known, the panel is next to it, and not on the rest of a long text
    let long = String(repeating: "오늘 회의는 여기까지 하고 내일 다시 봐요. ", count: 12), screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)
    for (y, text, top) in [
        (500, "오늘 회의는 여기까지 하죠.", 492), (500, "오늘 회의는\n여기까지 하죠.", 626), (500, long, 626),
        (770, "오늘 회의는\n여기까지\n하죠.", 896), (870, "오늘 회의는\n여기까지\n하죠.", 870 - 8 - 2 * 21.6),
    ] as [(CGFloat, String, CGFloat)] {
        let line = NSRect(x: 200, y: y, width: 1, height: 18)
        let spot = Spot(at: Highlighter.place(from: line, of: text, within: page.offsetBy(dx: 0, dy: 100))!, indent: 16, on: screen) { _ in 100 }
        expect(abs(spot.top(for: 100) - top) < 1.5, true, "\(text) at \(y): \(spot.top(for: 100))")
    }
    let line = NSRect(x: 200, y: 500, width: 1, height: 18)
    expect(Highlighter.place(from: line.offsetBy(dx: 0, dy: 900), of: "", within: page) == nil, true, "scrolled away")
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

    // Korean with more English than Korean in it, and one Latin letter in Japanese
    expect(Passage.target(of: "Transformer encoder의 output을 decoder에 feed한다"), .english)
    expect(Passage.target(of: "loss가 plateau에 빠지면 learning rate를 $\\eta / 10$ 으로 낮춘다."), .english)
    expect(Passage.target(of: "このモデルはXより速いです。"), .korean)
    for (text, language) in [("네 ^^", .english), ("Nice ;)", .korean), ("Thanks <3", .korean)] as [(String, Language)] { expect(Passage.target(of: text), language, text) }

    // Formulas, Markdown, prices, links and tags are part of a text, wherever it is
    let formula = #"Bake the **same dough** in two ovens (plus a **third one** if there is time) and note the crust, the weight loss \$\Delta\mathbf{w}\$, and the share of water \$\rho\_{\text{dry}}\$. Turn them into scores \$s_k \in \[0,1]\$, and keep \$\max_k s_k\$."#
    for text in [
        formula, formula.replacingOccurrences(of: #"\$"#, with: "$"),
        #"The loss $\mathcal{L}(\theta)$ falls as $\eta \to 0$, see \cite{smith2020} and Eq.~\ref{eq:loss}."#,
        #"We draw \(z \sim \mathcal{N}(0, I)\) once and keep it."#,
        "Let 𝑥 ∈ ℝⁿ be the input and ‖𝑥‖₂ ≤ 1, so 𝑓(𝑥) ≥ 0 holds.",
        "It costs $5 (or $7 with tax), i.e. 40% more than last year & twice as much as in 2019!",
        "Use `git rebase -i HEAD~3` to squash the last three commits, then push.",
        "See [the docs](https://example.com/a_b?c=1&d=2) for **all** the options.",
        "<p>The <b>first</b> request is slow, the <a href=\"/next\">next one</a> is not.</p>",
        "| Model | Speed | Note |\n|---|---|---|\n| small | 12.5 | runs on a laptop |\n| large | 3.1 | needs a server |",
        "What?! C:\\Users\\me\\notes.txt is gone... @anna #help :(",
        "My train is late :(",
    ] {
        expect(Passage.target(of: text), .korean, text)
        expect(Passage.target(of: text, inCode: true), .korean, "in a terminal: " + text)
    }

    // What to leave alone
    for text in [
        "getUserName", "https://example.com/a/b", "128", "~/Library/Caches", "x = foo(bar[1]) + baz;", "a", "for (int i = 0; i < n; i++) { sum += a[i]; }",
        #"\frac{a}{b}"#, #"$$\sum_{i=1}^{n} x_i^2 \leq \epsilon$$"#, "git commit -m \"wip\" && git push", #"{"id": 7, "tags": ["a", "b"]}"#,
        "for name in names:\n    print(name)\n\ndef main():\n    # The first one is always there.\n    run(names[0])",
    ] {
        expect(Passage.target(of: text), nil, text)
    }
    expect(Passage.target(of: "return value", inCode: true), nil)
    expect(Passage.target(of: "The cache is only warm after the first request.", inCode: true), .korean)

    // A whole source file, with as many comments as code
    let program = """
        import AppKit

        /// Shows a translation on a piece of glass next to the text it is about. It never takes the focus.
        /// Everything about the way it looks is somewhere else.
        final class Panel {
            private let sheet = Sheet()
            var window: Glass { sheet.glass }

            /// The user clicked on the key, which does the same as Return on the keyboard.
            func press() {
                sheet.press()
            }
        }
        """
    expect(Passage.target(of: program), nil)
    for (prose, language) in [
        ("Tail latency is dominated by stragglers. We attribute this gap\nlargely to the fact that the draft model, being trained on the same\ncorpus, is confident precisely where the target model is not (see\nSection 4), and that\nthe scheduler trusts it.", .korean),
        ("Hi Anna,\n\nthanks for the update! Three things:\n- the numbers in table 2 (we should double-check them)\n- the title;\n- who presents\n\nBest,\nMina", .korean),
        ("RAM(주기억 장치)은 빠르다.\nHDD(하드 디스크)는 느리다.\n둘 다 필요하다.\n그래서 나눠 쓴다.", .english),
        ("// The first question only wakes up the pages.\n// The next one gets an answer.\n// So it is asked twice,\n// with a short pause in between.", .korean),
    ] as [(String, Language)] { expect(Passage.target(of: prose), language, prose) }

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
    for markdown in [
        "## How the cache warms up over time\nThe first request reads all the pages from the disk.",
        "- the first request reads every page from the disk\n- the second one finds them all in memory\n- the third one is as fast as the second",
        "| Model | Time per request | Memory |\n|---|---|---|\n| small, without a cache | 12.5 ms | 1.2 GB |",
    ] { expect(Passage.unwrap(markdown), markdown) }

    // Formulas of web pages, copied sign by sign, and twice by KaTeX
    expect(Formulas.join(in: "the loss \n𝐿\n(\n𝜃\n)\n is small"), "the loss 𝐿(𝜃) is small")
    expect(Formulas.join(in: "we take \n𝑛\n=\n4\nn=4\n\u{200B}\n steps"), "we take 𝑛=4 steps")
    expect(Formulas.join(in: "Hi\nAnna\n\nSee you"), "Hi\nAnna\n\nSee you")

    // As much as fits, up to the end of a sentence
    expect(Passage.cut("One. Two.").isCut, false)
    let sentence = "This sentence is one of very many. "
    for count in [150, 400, 20000] {
        let (passage, isCut) = Passage.cut(String(repeating: sentence, count: count))
        expect(isCut, true)
        expect(passage.hasSuffix("many."), true)
        expect((4900...5000).contains(passage.count), true, "\(passage.count)")
    }
    expect(Passage.cut(String(repeating: "가", count: 6000)).passage.count, 5000)

    // The answer, while it is being written too
    expect(Passage.parts(of: "느리다.\n§§§\nstraggler: 혼자 늦는 작업").terms.first?.meaning, "혼자 늦는 작업")
    expect(Passage.parts(of: "느리다.\n§§").text, "느리다.")
    expect(Passage.parts(of: "느리다.\n§§§\nstrag").terms.count, 0)
    expect(Passage.parts(of: "느리다.\n\n---\n\n끝: 다음 장").text, "느리다.\n\n---\n\n끝: 다음 장", "a rule in the text is no end of it")

    // Nobody types like a typesetter
    expect(Voice.tidy("I’d say “no” — sorry.", for: "안 될 것 같아요"), "I'd say \"no\", sorry")
    expect(Voice.tidy("I'm so hungry ㅠㅠ", for: "배고파 ㅠㅠ"), "I'm so hungry 😭")
    expect(Voice.tidy("What does ㅋㅋ mean?", for: "ㅋㅋ가 무슨 뜻이에요?"), "What does ㅋㅋ mean?")
}
