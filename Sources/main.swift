import AppKit
import InputMethodKit

switch CommandLine.arguments.dropFirst().first {
case "translate", "read":
    // `Baro translate "안녕하세요" -writer local` checks a build without installing it. Without a text, it does every line it is given.
    let isTyping = CommandLine.arguments[1] == "translate"
    let given = CommandLine.arguments.count > 2 && !CommandLine.arguments[2].hasPrefix("-") ? CommandLine.arguments[2] : nil
    func next() {
        guard let line = given ?? readLine() else { exit(0) }
        let show = { (update: Translator.Update) in
            switch update {
            case .preview: return
            case .switched(let notice):
                fputs(notice + "\n", stderr)
                return
            case .done(let text): print(text.replacingOccurrences(of: "\n", with: given == nil ? " / " : "\n"))
            case .failed: print("failed")
            }
            fflush(stdout)
            if given != nil { exit(0) }
            next()
        }
        if isTyping {
            InputController.translator.translate(line, onUpdate: show)
        } else {
            InputController.translator.translate(Passage.cut(line).passage, to: Passage.target(of: line) ?? .korean, onUpdate: show)
        }
    }
    next()
    RunLoop.main.run()
case "key":
    // `make key` stores the Letsur key, which comes in here so that it never shows up in a list of processes
    do { try Cloud.store(key: (readLine() ?? "").trimmingCharacters(in: .whitespaces)) } catch { exit(1) }
    exit(0)
default:
    break
}

// Before anything else: if the mouse is watched before there is an application, no click ever reaches Baro's own window
let app = NSApplication.shared
let server = IMKServer(
    name: Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
    bundleIdentifier: Bundle.main.bundleIdentifier)
Highlighter.shared.start()
Log.session.notice("may read other apps: \(Selection.isAllowed)")
if !Settings.store.bool(forKey: "asked"), Settings[.everywhere], !Selection.isAllowed {
    Settings.store.set(true, forKey: "asked")
    Selection.askForPermission()
}
app.run()
