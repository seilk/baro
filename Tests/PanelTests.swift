import AppKit
import InputMethodKit

/// Selecting and copying in the panel, with the events that a mouse sends.
func panelTests() {
    let korean = "이 차이는 대부분 드래프트 모델이 같은 코퍼스로 학습돼서, 타깃 모델이 자신 없는 바로 그 지점에서 확신을 보이기 때문이다. 그래서 speculative decoding은 가장 필요할 때 도움이 덜 된다."
    let terms = "draft model: 다음 토큰을 미리 제안하는 작은 모델"
    let window = InputController.panel.window
    let text = window.contentView!.first(PanelText.self)!
    let button = window.contentView!.all(NSButton.self).first { $0.toolTip == "Copy" }!
    let place = Panel.Place(first: NSRect(x: 400, y: 500, width: 300, height: 16), last: NSRect(x: 400, y: 500, width: 300, height: 16))
    var clipboard: String? { Panel.clipboard.string(forType: .string) }
    var s = Session()

    func open(_ translation: String, isDone: Bool = true) {
        Highlighter.shared.dismiss()
        s = Session()
        s.controller.deactivateServer(s.field)
        Highlighter.shared.show("Tail latency is dominated by stragglers.", at: place, isReplaceable: false)
        s.translator.reply(isDone ? .done(translation) : .preview(translation))
        Panel.clipboard.clearContents()
        Panel.clipboard.setString("before", forType: .string)
    }
    /// The middle of a character, in the window.
    func spot(_ words: String, _ offset: Int = 0) -> NSPoint {
        let index = (text.content.string as NSString).range(of: words).location + offset
        let glyphs = text.layout.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
        let rect = text.layout.boundingRect(forGlyphRange: glyphs, in: text.container)
        return text.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
    }
    func event(_ type: NSEvent.EventType, _ point: NSPoint, _ clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: clicks, pressure: 1)!
    }
    func drag(_ from: NSPoint, _ to: NSPoint, clicks: Int = 1) {
        window.sendEvent(event(.leftMouseDown, from, clicks))
        for i in 1...5 {
            let part = CGFloat(i) / 5
            window.sendEvent(event(.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part), clicks))
        }
        window.sendEvent(event(.leftMouseUp, to, clicks))
    }
    func click(_ point: NSPoint, _ clicks: Int) {
        for i in 1...clicks {
            window.sendEvent(event(.leftMouseDown, point, i))
            window.sendEvent(event(.leftMouseUp, point, i))
        }
    }
    func press() {
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        NSApplication.shared.postEvent(event(.leftMouseUp, point), atStart: false)
        window.sendEvent(event(.leftMouseDown, point))
    }

    // Dragging selects whole words, in both directions, and what is selected is copied at once
    for isBackwards in [false, true] {
        open(korean + "\n---\n" + terms)
        let (a, b) = (spot("드래프트", 2), spot("학습돼서", 1))
        drag(isBackwards ? b : a, isBackwards ? a : b)
        expect(text.selection, "드래프트 모델이 같은 코퍼스로 학습돼서")
        expect(clipboard, "드래프트 모델이 같은 코퍼스로 학습돼서")
        expect(InputController.panel.owner, .highlight, "the panel stays")
    }

    // On the punctuation, or past the end of the line, it belongs to the selection
    open(korean)
    drag(spot("그래서"), NSPoint(x: spot("된다.", 2).x + 90, y: spot("된다.", 2).y))
    expect(clipboard, "그래서 speculative decoding은 가장 필요할 때 도움이 덜 된다.")

    // Two clicks take a word, three a sentence, and dragging on from there takes more sentences
    open(korean + "\n---\n" + terms)
    click(spot("decoding은", 3), 2)
    expect(clipboard, "decoding은")
    click(spot("decoding은", 3), 3)
    expect(clipboard, "그래서 speculative decoding은 가장 필요할 때 도움이 덜 된다.")
    drag(spot("타깃"), spot("speculative"), clicks: 3)
    expect(clipboard, korean)

    // A click selects nothing, not even with a hand that shakes
    open(korean)
    click(spot("드래프트"), 1)
    drag(spot("드래프트"), NSPoint(x: spot("드래프트").x + 2, y: spot("드래프트").y + 1))
    expect(text.selection, nil)
    expect(clipboard, "before")

    // The selection stays while the rest arrives, unless the text changes
    open("이 차이는 대부분", isDone: false)
    drag(spot("차이는"), spot("대부분", 1))
    s.translator.reply(.preview("이 차이는 대부분 드래프트 모델이"))
    expect(text.selection, "차이는 대부분")
    s.translator.reply(.done("이런 차이는 대부분 드래프트 모델이"))
    expect(text.selection, nil)

    // The button takes the whole translation without the notes below it, or what is selected
    open(korean, isDone: false)
    expect(button.isEnabled, false, "not before it is finished")
    open(korean + "\n---\n" + terms)
    press()
    expect(clipboard, korean)
    drag(spot("타깃"), spot("모델이 자신", 1))
    Panel.clipboard.clearContents()
    press()
    expect(clipboard, "타깃 모델이")

    // ⌘C goes to the app in front, which copies its own text before or after Baro sees the key. The selection in the panel wins.
    let copy = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
        characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!
    for isEarly in [true, false] {
        for isSelected in [true, false] {
            open(korean)
            if isSelected { drag(spot("타깃"), spot("모델이 자신", 1)) }
            func app() { Panel.clipboard.clearContents(); Panel.clipboard.setString("the original", forType: .string) }
            if isEarly { app() }
            Highlighter.shared.sawKey(copy)
            if !isEarly { s.wait(0.05); app() }
            s.wait(0.1)
            expect(clipboard, isSelected ? "타깃 모델이" : "the original", "\(isEarly) \(isSelected)")
            expect(InputController.panel.owner, .highlight)
        }
    }

    // The panel opens in its final size and place, and stays there while the text comes in
    let original = "We attribute this gap largely to the fact that the draft model, being trained on the same corpus, is confident precisely where the target model is not, so speculative decoding helps least exactly when it is needed most."
    Highlighter.shared.dismiss()
    s = Session()
    s.controller.deactivateServer(s.field)
    Highlighter.shared.show(original, at: place, isReplaceable: false)
    let opened = window.frame
    expect(opened.height > 60, true, "\(opened)")
    for end in [5, 40, 80] {
        s.translator.reply(.preview(String(korean.prefix(end))))
        expect(window.frame, opened)
    }
    s.translator.reply(.done(korean + "\n---\n" + terms))
    expect([window.frame.minX, window.frame.maxY, window.frame.width], [opened.minX, opened.maxY, opened.width])

    // Unless the user has dragged it somewhere else
    window.setFrameOrigin(NSPoint(x: window.frame.minX + 120, y: window.frame.minY - 60))
    let dragged = window.frame
    s.translator.reply(.done(korean))
    expect([window.frame.minX, window.frame.maxY], [dragged.minX, dragged.maxY])

    // A long translation scrolls, to the very end. Dragging past the edge selects on from there.
    let scroll = window.contentView!.first(NSScrollView.self)!
    var visible: NSRect { scroll.documentVisibleRect }
    open((1...60).map { "\($0)번째 문장은 창에 다 들어가지 않을 만큼 길게 쓴다." }.joined(separator: " ") + "\n---\n" + terms)
    expect(NSScreen.screens[0].frame.contains(window.frame), true)
    expect(text.frame.height > visible.height + 100, true)
    expect(visible.minY, 0)
    drag(spot("2번째"), NSPoint(x: spot("2번째").x, y: 2))
    expect(visible.minY > 0, true, "scrolls while dragging")
    window.sendEvent(event(.leftMouseDown, spot("22번째")))
    window.sendEvent(event(.leftMouseDragged, NSPoint(x: spot("22번째").x, y: 1)))
    let before = visible.minY
    s.wait(0.4)
    expect(visible.minY > before + 20, true, "goes on while the mouse stands still")
    window.sendEvent(event(.leftMouseUp, NSPoint(x: 60, y: 1)))
    let after = visible.minY
    s.wait(0.2)
    expect(visible.minY, after, "until the button is let go")
    expect(clipboard?.hasPrefix("22번째 문장은"), true, clipboard ?? "")
    text.scroll(NSPoint(x: 0, y: text.frame.height))
    expect(visible.maxY, text.frame.height)
    drag(spot("60번째"), spot("draft model", 3))
    expect(visible.maxY, text.frame.height, "stays")

    // Letsur is out of reach: the panel says so below the text, before and after the translation is there. It is never copied.
    let note = window.contentView!.all(NSTextField.self).first { $0.cell!.wraps }!
    let notice = "No internet connection, using Hy-MT3 7B on this Mac"
    func isComplete() -> Bool {
        let all = note.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: note.frame.width, height: 1000))
        return !note.isHidden && note.stringValue.hasSuffix(notice) && note.frame.height >= all.height && note.superview!.bounds.contains(note.frame)
            && !note.frame.intersects(text.enclosingScrollView!.frame)
    }
    for original in ["Hi!", original] {
        open("", isDone: false)
        expect(note.isHidden, true)
        Highlighter.shared.show(original, at: place, isReplaceable: false)
        s.translator.reply(.preview("Letsur has begun"))
        s.translator.reply(.switched(notice))
        expect(isComplete(), true, "\(note.frame) in \(window.frame)")
        expect(text.content.string, "", "what Letsur had begun is gone")
        s.translator.reply(.done(korean))
        expect(isComplete(), true, "\(note.frame) in \(window.frame)")
        click(spot("된다.", 1), 3)
        expect(clipboard, "그래서 speculative decoding은 가장 필요할 때 도움이 덜 된다.")
        text.deselect()
        press()
        expect(clipboard, korean)
        Highlighter.shared.show("Something else", at: place, isReplaceable: false)
        expect(note.isHidden, true, "the next one may be fine again")
    }
    Highlighter.shared.dismiss()
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.switched(notice))
    expect(isComplete(), true, "while typing: \(note.frame) in \(window.frame)")
    s.translator.reply(.done("Hi?"))
    expect(isComplete(), true)
    s.type("gg")
    s.wait(0.2)
    s.translator.reply(.done("Hi? Haha"))
    expect(note.isHidden, true, "Letsur is back")
    s.key(kVK_Escape)

    // In a text field there is both: Return and the button
    Highlighter.shared.dismiss()
    s = Session()
    s.field.insertText("Where is the station?", replacementRange: InputController.nowhere)
    s.field.click(NSRange(location: 0, length: 21), s.controller)
    Highlighter.shared.show("Where is the station?", at: place, isReplaceable: true)
    s.translator.reply(.done("역이 어디예요?"))
    Panel.clipboard.clearContents()
    press()
    expect(clipboard, "역이 어디예요?")
    expect(s.key(kVK_Return), false)
    expect(s.field.text, "역이 어디예요?")

    Panel.clipboard.releaseGlobally()
}

private extension NSView {
    func all<T: NSView>(_ type: T.Type) -> [T] { (self as? T).map { [$0] } ?? [] + subviews.flatMap { $0.all(type) } }
    func first<T: NSView>(_ type: T.Type) -> T? { all(type).first }
}
