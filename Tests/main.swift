import AppKit

var checks = 0
var failures = 0

func expect<T: Equatable>(_ value: T, _ expected: T, _ note: String = "", line: Int = #line, file: String = #fileID) {
    checks += 1
    if value == expected { return }
    failures += 1
    print("\(file):\(line): \(note.isEmpty ? "" : note + ": ")got \(value), expected \(expected)")
}

InputController.panel.window.alphaValue = 0  // the tests work on the real panel, out of sight
Look.isStill = { true }  // and at once
Panel.clipboard = NSPasteboard(name: .init("dev.baro.tests"))
Settings.store = UserDefaults(suiteName: "dev.baro.tests")!
Settings.store.removePersistentDomain(forName: "dev.baro.tests")

InputController.mayPressKeys = { true }
InputController.pressAgain = { Session.pressedAgain.append(Int($0.keyCode)) }
Ghostty.makeTap = { nil }  // or the tests would take the keys that are really pressed

composerTests()
readingTests()
sentencesTests()
controllerTests()
editingTests()
keptTests()
highlightTests()
keyboardTests()
panelTests()
spotTests()
passageTests()
cloudTests()
fallbackTests()

Settings.store.removePersistentDomain(forName: "dev.baro.tests")

print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
