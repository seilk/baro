import AppKit
import Carbon
import ServiceManagement

/// Baro can be turned off, or snoozed for a while. Then it is no keyboard, watches nothing, asks nobody and gives its memory
/// back. All that is left of it is an icon in the menu bar, and only the menu there brings it back early. The icon belongs to the
/// keyboard, which goes on running, or to the app that starts at login (see `Keyboard`).
final class Power: NSObject, NSMenuDelegate {
    static let shared = Power()

    /// When Baro comes back by itself. Nil while it is on, and the distant future when it never does.
    private(set) var end: Date? {
        get { Settings.store.object(forKey: "off") as? Date }
        set { Settings.store.set(newValue, forKey: "off") }
    }

    var isOn: Bool { end == nil }

    private var icon: NSStatusItem?
    private var clock: Timer?

    // What the tests do without
    static var isHome = Keyboard.isHome
    static var isRunning: () -> Bool = { Keyboard.isRunning }
    static var handOver: (Bool) -> Void = Keyboard.handOver
    static var join: (Bool) -> Void = Keyboard.join
    static var leave: () -> Void = Keyboard.leave
    static var isListed: () -> Bool = { Keyboard.isListed }
    static var isChosen: () -> Bool = { Keyboard.isChosen }
    static var makeIcon: () -> NSStatusItem? = {
        // At the right, where Baro's menu was. New icons go to the left end, and there the notch of a MacBook can hide them
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position Baro": 0])
        let icon = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        icon.autosaveName = "Baro"
        return icon
    }

    static var now: () -> Date = { Date() }

    /// Nobody is typing, so that no word begins with one keyboard and ends with another.
    static var isCalm: () -> Bool = {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 3 && NSEvent.pressedMouseButtons == 0 && !IsSecureEventInputEnabled()
    }

    // MARK: - On and off

    /// When the app starts.
    func start() {
        if Self.isHome { startAtLogin() }
        if !isOn, Self.isHome, Self.isRunning() { return Self.handOver(false) }  // that one has the icon already
        if let end, end <= Self.now() { return turnOn() }  // the snooze ended while Baro was not running
        guard isOn else {
            if Self.isListed() { Self.leave() }
            return rest()
        }
        work()
    }

    private func work() {
        let wasChosen = Settings.store.object(forKey: "wasChosen") as? Bool  // only there if Baro was off until now, or is new
        if Self.isHome { return Self.handOver(wasChosen != nil) }
        Highlighter.shared.start()
        guard let wasChosen else { return }
        InputController.start()
        Settings.store.removeObject(forKey: "wasChosen")
        Self.join(wasChosen)
    }

    func turnOff(until end: Date = .distantFuture) {
        let wasOn = isOn
        if wasOn { Settings.store.set(Self.isChosen(), forKey: "wasChosen") }
        self.end = end
        Log.session.info("off, comes back in \(end == .distantFuture ? -1 : Int(end.timeIntervalSince(Self.now()) / 60)) minutes")
        if wasOn {
            InputController.stop()
            Highlighter.shared.stop()
            Self.leave()
        }
        rest()
    }

    func turnOn() {
        guard !isOn else { return }
        end = nil
        clock?.invalidate()
        if let icon { NSStatusBar.system.removeStatusItem(icon) }
        icon = nil
        Log.session.info("on again")
        work()
    }

    private func rest() {
        if icon == nil { icon = makeIcon() }
        icon?.button?.toolTip = end == .distantFuture ? "Baro is off" : "Baro is snoozed"
        clock?.invalidate()
        guard end != .distantFuture else { return }
        // Looks every few seconds, because a timer stands still while the Mac sleeps
        clock = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.check() }
        clock?.tolerance = 5
    }

    /// Turns Baro on when its time has come, and nobody is typing.
    func check() {
        if let end, end <= Self.now(), Self.isCalm() { turnOn() }
    }

    /// Otherwise the icon would be gone after a restart, and nothing could bring Baro back. Only once, so that the user can undo
    /// it in System Settings.
    private func startAtLogin() {
        if !Settings.store.bool(forKey: "atLogin") {
            do {
                try SMAppService.mainApp.register()
                Settings.store.set(true, forKey: "atLogin")
            } catch {
                Log.session.error("cannot start at login: \(error)")
            }
        }
        Log.session.notice("starts at login: \(SMAppService.mainApp.status == .enabled)")
    }

    // MARK: - The menus

    /// For how long. These are in the input menu while Baro is on, and below the icon while it is snoozed.
    enum Span: Int, CaseIterable {
        case briefly, anHour, untilTomorrow, forGood

        var title: String { ["Snooze for 30 minutes", "Snooze for 1 hour", "Snooze until tomorrow", "Turn Baro off"][rawValue] }

        func end(from now: Date, in calendar: Calendar = .current) -> Date {
            switch self {
            case .briefly: return now + 30 * 60
            case .anHour: return now + 60 * 60
            case .untilTomorrow:  // eight in the morning. In the small hours that is still the same day
                return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: 1, to: now - 4 * 3600)!)!
            case .forGood: return .distantFuture
            }
        }
    }

    /// A moment later, when the menu has closed and macOS is done with the keyboard that it belongs to.
    func choose(_ span: Span) {
        DispatchQueue.main.async { self.turnOff(until: span.end(from: Self.now())) }
    }

    @objc private func pressed(_ item: NSMenuItem) {
        if let span = Span(rawValue: item.tag) { choose(span) } else { DispatchQueue.main.async { self.turnOn() } }
    }

    private func makeIcon() -> NSStatusItem? {
        let icon = Self.makeIcon()
        icon?.button?.image = Bundle.main.url(forResource: "icon", withExtension: "pdf").flatMap(NSImage.init(contentsOf:))
        icon?.button?.image?.isTemplate = true
        icon?.button?.appearsDisabled = true  // grey, as other icons of things that are off
        icon?.menu = NSMenu()
        icon?.menu?.delegate = self
        return icon
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, tag: Int) {
            let item = menu.addItem(withTitle: title, action: #selector(pressed), keyEquivalent: "")
            (item.target, item.tag) = (self, tag)
        }
        menu.addItem(withTitle: state, action: nil, keyEquivalent: "")
        add("Turn Baro on", tag: -1)
        guard end != .distantFuture else { return }
        menu.addItem(.separator())
        for span in Span.allCases { add(span.title, tag: span.rawValue) }
    }

    private var state: String {
        guard let end, end != .distantFuture else { return "Baro is off" }
        let time = end.formatted(date: .omitted, time: .shortened)
        return "Snoozed until " + (Calendar.current.isDate(end, inSameDayAs: Self.now()) ? time : "tomorrow, \(time)")
    }
}
