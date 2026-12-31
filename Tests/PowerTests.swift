import AppKit
import InputMethodKit

/// Turning Baro off, snoozing it, and what is left of it meanwhile.
func powerTests() {
    let power = Power.shared
    var (joined, left, watched, isListed, isChosen, isCalm, now) = ([Bool](), 0, 0, true, true, true, Date(timeIntervalSince1970: 1_800_000_000))
    (Power.join, Power.leave) = ({ joined.append($0); isListed = true }, { left += 1; isListed = false })
    (Power.isListed, Power.isChosen, Power.isCalm, Power.now) = ({ isListed }, { isChosen }, { isCalm }, { now })
    var (handedOver, isRunning) = ([Bool](), false)
    (Power.handOver, Power.isRunning) = ({ handedOver.append($0) }, { isRunning })
    Highlighter.watch = { _, _ in watched += 1; return watched }
    Highlighter.unwatch = { _ in watched -= 1 }
    defer { Highlighter.shared.stop() }

    func press(_ title: String) {
        let menu = NSMenu()
        power.menuNeedsUpdate(menu)
        let item = menu.items.first { $0.title == title }
        expect(item != nil, true, title)
        if let item { _ = item.target?.perform(item.action, with: item) }
        RunLoop.main.run(until: Date() + 0.01)
    }
    func rows() -> [String] {
        let menu = NSMenu()
        power.menuNeedsUpdate(menu)
        return menu.items.map(\.title)
    }

    power.start()
    let all = watched
    expect(all > 0, true)
    expect(power.isOn, true)

    // Off in the middle of a sentence: it stays as it was typed, and nothing is left of Baro
    var s = Session()
    s.type("dkssudgktpdy?")
    s.wait()
    s.translator.reply(.done("Hi?"))
    expect(InputController.panel.owner, .typing)
    s.controller.turnOff(nil)
    expect(power.isOn, true, "only once the menu has closed")
    s.wait()
    expect(power.isOn, false)
    expect(s.field.text, "안녕하세요?")
    expect(s.field.marked, "")
    expect(InputController.panel.owner, nil)
    expect([left, watched, s.translator.unloaded], [1, 0, 1])
    expect(rows(), ["Baro is off", "Turn Baro on"])

    // Until macOS has moved on to the next keyboard, keys go straight to the app, also when Baro was restarted meanwhile
    InputController.active?.deactivateServer(s.field)
    expect(s.key(kVK_ANSI_G, "g"), true)
    expect(s.key(kVK_Return), true)
    expect(s.field.marked, "")
    expect(s.translator.asked, ["안녕하세요?"])
    expect(InputController.active === s.controller, true, "and Baro begins there when it is on again")
    s.controller.deactivateServer(s.field)

    // It never comes back by itself, only from its menu, and then as the keyboard that it was
    now += 400 * 24 * 3600
    power.check()
    expect(power.isOn, false)
    press("Turn Baro on")
    expect(power.isOn, true)
    expect(joined, [true])
    expect(watched, all)
    s = Session()
    s.type("dkssud?")
    s.wait()
    s.translator.reply(.done("Hi?"))
    s.key(kVK_Return)
    expect(s.field.text, "Hi?", "everything works as before")

    // Snoozed while Return is waiting for the English: the late answer changes nothing
    s = Session()
    s.type("dkssud?")
    s.key(kVK_Return)
    s.wait()
    isChosen = false
    s.controller.snoozeBriefly(nil)
    s.wait()
    expect(s.field.text, "안녕?")
    s.translator.reply(.done("Hi?"))
    expect(s.field.text, "안녕?")
    expect(InputController.panel.owner, nil)
    expect(rows().first?.hasPrefix("Snoozed until "), true)
    expect(rows().dropFirst().map { $0 }, ["Turn Baro on", "", "Snooze for 30 minutes", "Snooze for 1 hour", "Snooze until tomorrow", "Turn Baro off"])

    // It ends in time, but not in the middle of a word. Baro was not the keyboard in use, so it is not now
    now += 29 * 60
    power.check()
    expect(power.isOn, false)
    now += 60
    isCalm = false
    power.check()
    expect(power.isOn, false)
    isCalm = true
    power.check()
    power.check()
    expect(power.isOn, true)
    expect(joined, [true, false])
    expect([left, watched], [2, all])

    // With a translation of highlighted text open
    s = Session()
    s.controller.deactivateServer(s.field)
    let place = Panel.Place(first: s.field.line, last: s.field.line)
    Highlighter.shared.show("Where is the station?", at: place, isReplaceable: false)
    expect(InputController.panel.owner, .highlight)
    power.turnOff(until: now + 60)
    expect(InputController.panel.owner, nil)
    s.translator.reply(.done("역이 어디예요?"))
    expect(InputController.panel.owner, nil)

    // A right click on anything in the window has all of the options, too
    power.turnOn()
    Highlighter.shared.show("Where is the station?", at: place, isReplaceable: false)
    s.translator.reply(.done("역이 어디예요?"))
    func views(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
    let window = InputController.panel.window
    let click = NSEvent.mouseEvent(
        with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    for view in views(in: window.content) {
        let menu = sequence(first: view, next: \.superview).lazy.compactMap { $0.menu(for: click) }.first
        expect(menu?.items.map { $0.title }, Menu.make().items.map { $0.title }, "\(type(of: view))")
    }
    let options = window.content.menu(for: click)!
    options.performActionForItem(at: options.indexOfItem(withTitle: "Snooze for 30 minutes"))
    s.wait(0.05)
    expect(power.isOn, false)
    expect(InputController.panel.owner, nil)

    // Another choice while it is snoozed takes the place of the first one
    press("Snooze for 1 hour")
    now += 59 * 60
    power.check()
    expect(power.isOn, false)
    press("Turn Baro off")
    now += 3600
    power.check()
    expect(power.isOn, false)
    expect(rows(), ["Baro is off", "Turn Baro on"])
    expect(left, 4, "it has left only once each time")
    power.turnOn()
    expect(watched, all)

    // The app starts again while Baro is off, and once more after the snooze has ended
    isChosen = true
    power.turnOff(until: now + 60)
    (joined, left) = ([], 0)
    power.start()
    expect(power.isOn, false)
    expect([left, watched], [0, 0])
    isListed = true  // someone has put it back
    power.start()
    expect([left, watched], [1, 0])
    now += 61
    power.start()
    expect(power.isOn, true)
    expect(joined, [true])
    expect(watched, all)
    power.start()
    expect(joined, [true], "it was on already")

    // The app that starts at login only starts the keyboard, and never puts back one that the user has taken away
    (joined, left) = ([], 0)
    Highlighter.shared.stop()
    Settings.store.set(true, forKey: "atLogin")
    Power.isHome = true
    power.start()
    expect(handedOver, [false])

    // While Baro is off, it has the icon, unless the keyboard still runs and has one
    Power.isHome = false
    power.start()
    power.turnOff(until: now + 60)
    (Power.isHome, isRunning) = (true, true)
    power.start()
    expect(handedOver, [false, false])
    isRunning = false
    power.start()
    expect(handedOver.count, 2)
    expect(rows().first?.hasPrefix("Snoozed until "), true)
    press("Turn Baro off")
    expect(rows(), ["Baro is off", "Turn Baro on"])

    // Then the keyboard is put back and does the rest: it is chosen if it was before
    press("Turn Baro on")
    expect(power.isOn, true)
    expect(handedOver, [false, false, true])
    expect([joined.count, watched], [0, 0])
    Power.isHome = false
    power.start()
    expect(joined, [true])
    expect(watched, all)

    // The same when the snooze ends while the Mac is off
    power.turnOff(until: now + 60)
    now += 61
    Power.isHome = true
    power.start()
    expect(power.isOn, true)
    expect(handedOver, [false, false, true, true])
    Power.isHome = false
    power.start()
    expect(joined, [true, true])

    // Some apps go on with Baro while it is off, in the same field or in the next one, and do not tell when it is back
    for isSame in [true, false] {
        s = Session()
        power.turnOff()
        if !isSame { s = Session() }
        expect([s.key(kVK_ANSI_G, "g"), s.key(kVK_Return)], [true, true])
        expect([s.translator.warmed, s.translator.asked.count], [isSame ? 1 : 0, 0])
        power.turnOn()
        s.type("dkssud?")
        s.key(kVK_Return)  // before there is any English, which then has to find the field by itself
        s.wait()
        expect(InputController.panel.owner, .typing, "\(isSame)")
        s.translator.reply(.done("Hi?"))
        expect(s.field.text, "Hi?", "\(isSame)")
    }

    // The same copy never runs twice
    expect([Keyboard.isAlone(), Keyboard.isAlone()], [true, false])

    // Eight in the morning
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))! }
    for (from, day) in [(date(5, 10), 6), (date(5, 23, 59), 6), (date(6, 0, 30), 6), (date(6, 3, 59), 6), (date(6, 4), 7), (date(6, 7, 30), 7)] {
        expect(Power.Span.untilTomorrow.end(from: from, in: calendar), date(day, 8), "\(from)")
    }

    // The same rows are in the input menu, and each has its action
    let menu = Menu.make()
    for span in Power.Span.allCases {
        let item = menu.items.first { $0.title == span.title }
        expect(item?.action.map(s.controller.responds) ?? false, true, span.title)
    }
}
