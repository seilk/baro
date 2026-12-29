// Adds Baro to the input menu, or takes it out. Usage: swift inputsource.swift add|remove <Baro.app>
// `chosen` tells whether it is the keyboard in use. After an update, `add <Baro.app> yes` makes it that again.
import Carbon

let action = CommandLine.arguments[1]
let app = URL(fileURLWithPath: CommandLine.arguments.dropFirst(2).first ?? "") as CFURL
let filter = [kTISPropertyBundleID as String: "dev.baro.inputmethod.Baro"] as CFDictionary

func isTrue(_ property: CFString, _ source: TISInputSource) -> Bool {
    TISGetInputSourceProperty(source, property).map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false
}
func isEnabled(_ source: TISInputSource) -> Bool { isTrue(kTISPropertyInputSourceIsEnabled, source) }
func sources() -> [TISInputSource] { TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? [] }

if action == "chosen" {
    print(sources().contains { isTrue(kTISPropertyInputSourceIsSelected, $0) } ? "yes" : "no")
} else if action == "remove" {
    for source in sources() { TISDisableInputSource(source) }
} else if !sources().isEmpty, sources().allSatisfy(isEnabled) {
    print("Baro is up to date. Macs only ask once whether to allow it.")  // enabling it again would bring the question back
} else {
    TISRegisterInputSource(app)
    for source in sources() where !isEnabled(source) { TISEnableInputSource(source) }
    print(sources().isEmpty
        ? "Log out and in once, then add Baro in System Settings > Keyboard > Input Sources > Korean."
        : "Allow Baro if macOS asks. Then choose it in the input menu, at the right of the menu bar.")
}
if action == "add", CommandLine.arguments.last == "yes", let source = sources().first { TISSelectInputSource(source) }
