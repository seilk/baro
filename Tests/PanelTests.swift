import AppKit
import InputMethodKit

/// Selecting and copying in the panel, with the events that a mouse sends.
func panelTests() {
    let korean = "이 차이는 대부분 드래프트 모델이 같은 코퍼스로 학습돼서, 타깃 모델이 자신 없는 바로 그 지점에서 확신을 보이기 때문이다. 그래서 speculative decoding은 가장 필요할 때 도움이 덜 된다."
    let terms = "draft model: 다음 토큰을 미리 제안하는 작은 모델"
    let window = InputController.panel.window
    let text = window.contentView!.first(PanelText.self)!
    let button = window.contentView!.first(CopyButton.self)!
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
    /// Presses there and moves the mouse. Returns how far the glass went.
    func pull(_ point: NSPoint, by distance: NSSize = NSSize(width: 61, height: -37), clicks: Int = 1, meanwhile: (Int) -> Void = { _ in }) -> NSSize {
        func corner() -> NSPoint {
            let glass = window.convertToScreen(window.content.convert(window.content.bounds, to: nil))
            return NSPoint(x: glass.minX, y: glass.maxY)
        }
        let (start, from) = (corner(), window.convertPoint(toScreen: point))
        var mouse = from
        Glass.mouse = { mouse }
        window.sendEvent(event(.leftMouseDown, point, clicks))
        for step in 1...4 {
            mouse = NSPoint(x: from.x + distance.width * CGFloat(step) / 4, y: from.y + distance.height * CGFloat(step) / 4)
            window.sendEvent(event(.leftMouseDragged, point, clicks))
            meanwhile(step)
        }
        window.sendEvent(event(.leftMouseUp, point, clicks))
        Glass.mouse = { NSEvent.mouseLocation }
        return NSSize(width: corner().x - start.x, height: corner().y - start.y)
    }
    func press() {
        click(button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil), 1)
    }

    // Dragging selects whole words, in both directions, and what is selected is copied at once
    for isBackwards in [false, true] {
        open(korean + "\n§§§\n" + terms)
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
    open(korean + "\n§§§\n" + terms)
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

    // Where no words are, the mouse moves the panel: after the last line, above the terms, beside and below them. What is selected stays
    open(korean + "\n§§§\n" + terms)
    drag(spot("드래프트"), spot("모델이"))
    let (end, term, line) = (spot("된다.", 2), spot("draft"), text.layout.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil))
    let empty = [
        NSPoint(x: end.x + 20, y: end.y), NSPoint(x: end.x + 90, y: end.y), NSPoint(x: term.x, y: (end.y + term.y) / 2), NSPoint(x: term.x + 420, y: term.y),
        text.convert(NSPoint(x: line.maxX + 8, y: line.midY), to: nil),
    ]
    for point in empty {
        for clicks in 1...3 { expect(pull(point, clicks: clicks), NSSize(width: 61, height: -37), "\(point)") }
        expect(text.selection, "드래프트 모델이")
    }
    expect(pull(spot("타깃")), .zero, "words stay where they are")
    drag(spot("타깃"), NSPoint(x: end.x + 90, y: end.y))
    expect(clipboard, "타깃 모델이 자신 없는 바로 그 지점에서 확신을 보이기 때문이다. 그래서 speculative decoding은 가장 필요할 때 도움이 덜 된다.")
    drag(NSPoint(x: end.x + 5, y: end.y), spot("도움이"))
    expect(clipboard, "도움이 덜 된다.", "a selection may begin right after the last letter")
    expect(pull(button.convert(NSPoint(x: 13, y: 12), to: nil)), .zero)

    // It closes while the mouse has it, and never hears that the button was let go
    window.sendEvent(event(.leftMouseDown, empty[0]))
    Highlighter.shared.dismiss()
    open(korean)
    expect(pull(spot("타깃")), .zero, "the next one does not stick to the mouse")

    // More text comes in while the mouse has the panel, which gets larger. In a field, its window also has to reach the original
    for isReplaceable in [false, true] {
        Highlighter.shared.dismiss()
        s = Session()
        Highlighter.shared.show("Tail latency is dominated by stragglers.", at: place, isReplaceable: isReplaceable)
        s.translator.reply(.preview("이 차이는"))
        let gone = pull(NSPoint(x: spot("차이는", 2).x + 40, y: spot("차이는").y), by: NSSize(width: -201, height: -123)) { step in
            s.translator.reply(step < 4 ? .preview(String(korean.prefix(step * 30))) : .done(korean + "\n§§§\n" + terms))
        }
        expect(gone, NSSize(width: -201, height: -123))
        expect(pull(NSPoint(x: spot("된다.", 2).x + 40, y: spot("된다.").y)), NSSize(width: 61, height: -37), "and again")
    }

    // The selection stays while the rest arrives, unless the text changes
    open("이 차이는 대부분", isDone: false)
    drag(spot("차이는"), spot("대부분", 1))
    s.translator.reply(.preview("이 차이는 대부분 드래프트 모델이"))
    expect(text.selection, "차이는 대부분")
    s.translator.reply(.done("이런 차이는 대부분 드래프트 모델이"))
    expect(text.selection, nil)

    // The button takes the whole translation without the notes below it, or what is selected
    open(korean, isDone: false)
    expect(button.isHidden, true, "not before it is finished")
    open(korean + "\n§§§\n" + terms)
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
    let opened = window.place
    expect(opened.height > 60, true, "\(opened)")
    for end in [5, 40, 80] {
        s.translator.reply(.preview(String(korean.prefix(end))))
        expect(window.place, opened)
    }
    s.translator.reply(.done(korean + "\n§§§\n" + terms))
    expect([window.place.minX, window.place.maxY, window.place.width], [opened.minX, opened.maxY, opened.width])

    // Unless the user has dragged it somewhere else
    window.setFrameOrigin(NSPoint(x: window.frame.minX + 120, y: window.frame.minY - 60))
    s.translator.reply(.done(korean))
    expect([window.place.minX, window.place.maxY], [opened.minX + 120, opened.maxY - 60])

    // A long translation scrolls, to the very end. Dragging past the edge selects on from there.
    let scroll = window.contentView!.first(NSScrollView.self)!
    var visible: NSRect { scroll.documentVisibleRect }
    open((1...60).map { "\($0)번째 문장은 창에 다 들어가지 않을 만큼 길게 쓴다." }.joined(separator: " ") + "\n§§§\n" + terms)
    expect(NSScreen.screens[0].frame.contains(window.place), true)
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
    var note: NSTextField { InputController.panel.window.contentView!.all(NSTextField.self).first { $0.cell!.wraps }! }
    let notice = "No internet connection, using Hy-MT3 7B on this Mac"
    func isComplete() -> Bool {
        let all = note.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: note.frame.width, height: 1000))
        return !note.isHidden && note.stringValue.hasSuffix(notice) && note.frame.height >= all.height && note.superview!.bounds.contains(note.frame)
            && !note.frame.intersects(note.superview!.first(NSScrollView.self)!.frame)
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

    // When it could not be translated, there is nothing to insert or to copy
    s = Session()
    s.field.insertText("Where is the station?", replacementRange: InputController.nowhere)
    s.field.click(NSRange(location: 0, length: 21), s.controller)
    Highlighter.shared.show("Where is the station?", at: place, isReplaceable: true)
    s.translator.reply(.failed)
    expect(text.content.string, "Baro could not translate this.")
    expect(button.isHidden, true)
    s.key(kVK_Return)
    expect(s.field.text.hasPrefix("Baro"), false, s.field.text)

    // After Return the glass settles on the English and is gone. Whoever types on sees the next translation at once.
    for (isTyping, isStill) in [(false, false), (true, false), (false, true)] {
        Look.isStill = { isStill }
        s = Session()
        s.type("dkssud?")
        s.translator.reply(.done("Hi?"))
        let glass = InputController.panel.window
        s.key(kVK_Return)
        expect(s.field.text, "Hi?")
        expect(InputController.panel.owner, nil)
        expect(glass.isVisible, !isStill)
        if isTyping { s.type("dkssud?") }
        s.wait(0.5)
        expect(glass.isVisible, isTyping)
        expect(InputController.panel.owner, isTyping ? .typing : nil)
        s.key(kVK_Escape)
        expect(glass.isOpen, false)
        s.wait(0.3)
        expect(glass.isVisible, false)
    }

    // The button to close it is only there while the mouse is on the glass. A panel that opens under the mouse does not count.
    var mouse = NSPoint(x: 1, y: 1)
    Glass.mouse = { mouse }
    let close = window.close
    func hover(_ isOver: Bool) {
        let move = event(.mouseMoved, .zero)
        if isOver { window.content.mouseMoved(with: move) } else { window.content.mouseExited(with: move) }
    }
    for isStill in [true, false] {
        Look.isStill = { isStill }
        open(korean)
        expect(close.isHidden, true)
        hover(true)
        expect(close.isHidden, true, "the mouse has not moved")
        mouse.x += 1
        hover(true)
        expect(close.isHidden, false)
        hover(false)
        s.wait(isStill ? 0 : 0.4)
        expect(close.isHidden, true)
    }
    Look.isStill = { true }

    // It does what Esc does: with a highlighted text, while typing, with Return pressed too early, and with text that the app took
    func state(_ number: Int) {
        Highlighter.shared.dismiss()
        s = Session()
        if number == 0 {
            s.field.insertText("Where is the station?", replacementRange: InputController.nowhere)
            s.field.click(NSRange(location: 0, length: 21), s.controller)
            Highlighter.shared.show("Where is the station?", at: place, isReplaceable: true)
            s.translator.reply(.done("역이 어디예요?"))
        } else {
            s.type("dkssud?")
            if number == 2 { s.key(kVK_Return) } else { s.translator.reply(.done("Hi?")) }
            if number == 3 {
                s.controller.commitComposition(s.field)
                s.wait(0.05)
            }
        }
    }
    for number in 0...3 {
        var results: [String] = []
        for isKey in [true, false] {
            state(number)
            expect(window.isOpen, true)
            if isKey {
                expect(s.key(kVK_Escape), false)
            } else {
                mouse.x += 1
                hover(true)
                click(close.convert(NSPoint(x: close.bounds.midX, y: close.bounds.midY), to: nil), 1)
            }
            expect(window.isOpen, false, "\(number) \(isKey)")
            expect(InputController.panel.owner, nil)
            s.translator.reply(.done("too late"))
            results.append("\(s.field.text)|\(s.field.marked)|\(s.field.selection)|\(Highlighter.shared.isShowing)")
            expect(s.key(kVK_Return), true, "Return is the app's again")
        }
        expect(results[1], results[0], "\(number)")
    }

    // A click on the green key does what Return does
    for number in 0...3 {
        state(number)
        let key = window.contentView!.first(ReturnKey.self)!
        click(key.convert(NSPoint(x: key.bounds.midX, y: key.bounds.midY), to: nil), 1)
        if number == 2 { s.translator.reply(.done("Hi?")) }
        s.wait(0.05)
        expect(s.field.text, number == 0 ? "역이 어디예요?" : "Hi?", "\(number)")
        expect(s.field.marked, "")
        expect(InputController.panel.owner, nil)
    }

    // What is being typed can be selected and copied in the panel too, and typing goes on
    s = Session()
    s.type("dkssud?")
    s.translator.reply(.done("Hi there, how are you?"))
    drag(spot("there"), spot("how", 1))
    expect(clipboard, "there, how")
    s.type("gg")
    expect(s.field.marked, "안녕?ㅎㅎ")
    s.key(kVK_Escape)

    Panel.clipboard.releaseGlobally()
}

extension NSView {
    func all<T: NSView>(_ type: T.Type) -> [T] { (self as? T).map { [$0] } ?? [] + subviews.flatMap { $0.all(type) } }
    func first<T: NSView>(_ type: T.Type) -> T? { all(type).first }
}
