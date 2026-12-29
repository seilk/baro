// Adds Baro to the input menu, or takes it out. Usage: swift inputsource.swift add|remove <Baro.app>
import Carbon

let (action, app) = (CommandLine.arguments[1], URL(fileURLWithPath: CommandLine.arguments[2]) as CFURL)
if action == "add" { TISRegisterInputSource(app) }

let filter = [kTISPropertyBundleID as String: "dev.baro.inputmethod.Baro"] as CFDictionary
let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
for source in sources {
    _ = action == "add" ? TISEnableInputSource(source) : TISDisableInputSource(source)
}
if action == "add" {
    print(sources.isEmpty
        ? "Log out and in once, then add Baro in System Settings > Keyboard > Input Sources > Korean."
        : "Allow Baro if macOS asks. Then choose it in the input menu, at the right of the menu bar.")
}
