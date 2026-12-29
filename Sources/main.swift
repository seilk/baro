import AppKit
import InputMethodKit

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "translate" {
    // `Baro translate "안녕하세요"` checks a build without installing it
    InputController.translator.translate(CommandLine.arguments[2]) { update in
        switch update {
        case .preview: break
        case .done(let english):
            print(english)
            exit(0)
        case .failed: exit(1)
        }
    }
    RunLoop.main.run()
}

let server = IMKServer(
    name: Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
    bundleIdentifier: Bundle.main.bundleIdentifier)
NSApplication.shared.run()
