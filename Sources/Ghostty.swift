import AppKit
import InputMethodKit

/// Ghostty has its own way with underlined text. It runs its shortcut for a key first and then passes the key on as well, or
/// with ⌥ not at all: ⌘V came twice, and ⌥← moved in the shell. So Baro takes such keys before Ghostty sees them.
enum Ghostty {
    private static var tap: CFMachPort?
    /// Keys that Baro has not dealt with yet, in the order they were pressed. Letters are still on their way through Ghostty.
    private static var line: [(shortcut: NSEvent?, time: TimeInterval)] = []
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    static func isApp(_ app: String?) -> Bool { app == "com.mitchellh.ghostty" }

    /// On while the caret is in one of its windows. Needs the same permission as reading text in other apps.
    static func takeKeys(_ isOn: Bool) {
        if isOn, tap == nil, Selection.isAllowed { tap = makeTap() }
        if let tap { CGEvent.tapEnable(tap: tap, enable: isOn) }
        line = []
    }

    static var makeTap: () -> CFMachPort? = {
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
            callback: { _, type, event, _ in
                if type == .tapDisabledByTimeout { Ghostty.takeKeys(Power.shared.isOn && InputController.active?.isInGhostty == true) }
                return type == .keyDown && NSEvent(cgEvent: event).map(Ghostty.takes) == true ? nil : Unmanaged.passUnretained(event)
            }, userInfo: nil)
        if let tap { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes) }
        return tap
    }

    static func takes(_ event: NSEvent) -> Bool {
        line.removeAll { $0.shortcut == nil && $0.time < now - 0.5 }  // it never came
        let isTaken = isShortcut(event) && (!line.isEmpty || InputController.active?.isComposing == true)
        guard isTaken || isPlain(event) else { return false }
        line.append((isTaken ? event : nil, now))
        if isTaken { for wait in [0, 0.5] { DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: goOn) } }
        return isTaken
    }

    /// A key has come the usual way. The shortcuts that were pressed after it are next.
    static func passedOn(_ event: NSEvent) {
        guard isPlain(event) else { return }
        if let letter = line.firstIndex(where: { $0.shortcut == nil }) { line.remove(at: letter) }
        goOn()
    }

    private static func goOn() {
        while let next = line.first, next.shortcut != nil || next.time < now - 0.5 {
            line.removeFirst()
            if let key = next.shortcut { InputController.active?.take(key) }
        }
    }

    private static func isPlain(_ event: NSEvent) -> Bool { event.modifierFlags.isDisjoint(with: [.command, .control, .option]) }

    /// Any key that moves, selects or deletes, and any other with ⌘, ⌃ or ⌥. macOS itself has a use for Space, Tab and digits.
    private static func isShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option]), key = Int(event.keyCode)
        return EditingKey(event) != nil || [.command, .control, .option].contains(flags) && key <= kVK_ANSI_Grave && !forMacOS.contains(key)
    }

    private static let forMacOS = [
        kVK_Space, kVK_Tab, kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ]

    /// It shows no caret in underlined text either. A thin bar stands in for it, and two for the ends of what is selected.
    static func mark(_ selection: Range<Int>, in text: NSMutableAttributedString) {
        if !selection.isEmpty { text.insert(NSAttributedString(string: "▕"), at: selection.upperBound) }
        if selection.lowerBound < text.length { text.insert(NSAttributedString(string: "▏"), at: selection.lowerBound) }
    }
}
