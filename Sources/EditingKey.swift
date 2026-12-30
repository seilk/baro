import AppKit
import InputMethodKit

/// A key that moves the caret, selects or deletes. ⌃A, ⌃K and the like are the names these keys have in every text field
/// of macOS, and in a terminal.
struct EditingKey {
    enum Action { case left, right, up, down, deleteLeft, deleteRight }

    let action: Action
    let step: Composer.Step
    let selects: Bool

    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        if flags.contains(.command), !flags.isDisjoint(with: [.option, .control]) { return nil }  // ⌥⌘← goes to another tab
        let chosen: Composer.Step = flags.contains(.command) ? .all : flags.contains(.option) ? .word : .character
        selects = flags.contains(.shift)
        switch (Int(event.keyCode), flags.contains(.control)) {
        case (kVK_LeftArrow, false): (action, step) = (.left, chosen)
        case (kVK_RightArrow, false): (action, step) = (.right, chosen)
        case (kVK_UpArrow, false): (action, step) = (.up, chosen)
        case (kVK_DownArrow, false): (action, step) = (.down, chosen)
        case (kVK_Delete, _): (action, step) = (.deleteLeft, chosen)
        case (kVK_ForwardDelete, _): (action, step) = (.deleteRight, chosen)
        case (kVK_Home, _): (action, step) = (.left, .all)
        case (kVK_End, _): (action, step) = (.right, .all)
        case (kVK_ANSI_A, true): (action, step) = (.left, .all)
        case (kVK_ANSI_E, true): (action, step) = (.right, .all)
        case (kVK_ANSI_B, true): (action, step) = (.left, chosen)
        case (kVK_ANSI_F, true): (action, step) = (.right, chosen)
        case (kVK_ANSI_H, true): (action, step) = (.deleteLeft, .character)
        case (kVK_ANSI_D, true): (action, step) = (.deleteRight, .character)
        case (kVK_ANSI_K, true): (action, step) = (.deleteRight, .all)
        default: return nil
        }
    }
}
