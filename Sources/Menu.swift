import AppKit

/// Where everything can be switched on and off: Baro's part of the input menu, and the menu of its window. macOS only shows the
/// first one while the cursor is in a text field.
enum Menu {
    private static let target = InputController()  // only for the window. InputMethodKit has its own one

    static func make() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector? = nil, isOn: Bool = false, isPart: Bool = false) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = action == nil ? nil : target
            item.state = isOn ? .on : .off
            item.indentationLevel = isPart ? 1 : 0
        }
        if InputController.isSecure() { add("⚠︎ Nothing is translated while an app asks for a password") }
        add("Translate while typing", #selector(InputController.toggleTyping), isOn: Settings[.typing])
        add("Translate highlighted text", #selector(InputController.toggleHighlights), isOn: Settings[.highlights])
        if Settings[.highlights] {
            let needsPermission = Settings[.everywhere] && !Selection.isAllowed
            add(
                needsPermission ? "In PDFs and web pages too (needs permission…)" : "In PDFs and web pages too",
                #selector(InputController.toggleEverywhere), isOn: Settings[.everywhere] && !needsPermission, isPart: true)
            add("Explain technical terms", #selector(InputController.toggleTerms), isOn: Settings[.terms], isPart: true)
            menu.addItem(.separator())
            add("Other languages become Korean", #selector(InputController.chooseKorean), isOn: Settings.foreign == .korean)
            add("Other languages become English", #selector(InputController.chooseEnglish), isOn: Settings.foreign == .english)
        }
        menu.addItem(.separator())
        let writer = Cloud.shared.hasKey ? Settings.writer : .local
        add("Translated by")
        if Cloud.shared.hasKey {
            add("Claude Opus 5.6: the most natural", #selector(InputController.chooseClaude), isOn: writer == .claude, isPart: true)
            add("Gemini Helium: a little quicker", #selector(InputController.chooseGemini), isOn: writer == .gemini, isPart: true)
        }
        add("\(Settings.modelName) on this Mac: private, works offline", #selector(InputController.chooseLocal), isOn: writer == .local, isPart: true)
        if let problem = Cloud.shared.problem { add("⚠︎ " + Translator.notice(problem), isPart: true) }
        menu.addItem(.separator())
        for line in ["Return or Tab inserts the translation", "Esc keeps the original", "↑ or ↓ switches the last word between 해 and go"] { add(line) }
        menu.addItem(.separator())
        let actions = [
            #selector(InputController.snoozeBriefly), #selector(InputController.snoozeForAnHour), #selector(InputController.snoozeUntilTomorrow),
            #selector(InputController.turnOff),
        ]
        for (span, action) in zip(Power.Span.allCases, actions) { add(span.title, action) }
        menu.addItem(.separator())
        add("Baro \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
        return menu
    }

    // What is in the window right now follows at once

    static func toggle(_ name: Settings.Switch) {
        if name == .everywhere, Settings[.everywhere], !Selection.isAllowed { return Selection.askForPermission() }
        Settings[name].toggle()
        if name == .everywhere, Settings[.everywhere], !Selection.isAllowed { Selection.askForPermission() }
        if name == .typing { InputController.typingChanged() } else { Highlighter.shared.drop() }
    }

    static func choose(_ writer: Settings.Writer) {
        guard writer != Settings.writer else { return }
        Settings.writer = writer
        InputController.writerChanged()
        Highlighter.shared.drop()
    }

    static func choose(foreign language: Language) {
        guard language != Settings.foreign else { return }
        Settings.foreign = language
        Highlighter.shared.drop()
    }
}
