// What `make install` and `make uninstall` do about the keyboard. Usage: swift inputsource.swift swap <new> <old>|show|remove <Baro.app>
import Carbon

let settings = UserDefaults(suiteName: "dev.baro.inputmethod.Baro")!
let isOff = settings.object(forKey: "off") != nil
let filter = [kTISPropertyBundleID as String: "dev.baro.inputmethod.Baro"] as CFDictionary

func isTrue(_ property: CFString, _ source: TISInputSource) -> Bool {
    TISGetInputSourceProperty(source, property).map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false
}
func sources() -> [TISInputSource] { TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? [] }

/// It takes macOS a moment to take an update in.
func isAllowed() -> Bool {
    for _ in 1...10 {
        if sources().contains(where: { isTrue(kTISPropertyInputSourceIsEnabled, $0) }) { return true }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
    }
    return false
}

switch CommandLine.arguments[1] {
case "swap":
    let isThere = renamex_np(CommandLine.arguments[2], CommandLine.arguments[3], UInt32(RENAME_SWAP)) == 0
    guard isThere || errno == ENOENT else {
        perror("cannot replace the keyboard")
        exit(1)
    }
    // Open windows go on with the new one by themselves. Only one that is not switched on yet joins the keyboards when it starts,
    // as if it had been off until now
    if isOff || isThere && isAllowed() { break }
    settings.set(false, forKey: "wasChosen")
    settings.synchronize()
case "show" where isOff:
    print("Baro is up to date, and off. Its icon in the menu bar turns it on.")
case "show" where isAllowed():
    print("Baro is up to date. Macs only ask once whether to allow it.")
case "show":
    print(sources().isEmpty
        ? "Log out and in once, then add Baro in System Settings > Keyboard > Input Sources > Korean."
        : "Allow Baro if macOS asks. Then choose it in the input menu, at the right of the menu bar.")
case "remove":
    TISRegisterInputSource(URL(fileURLWithPath: CommandLine.arguments[2]) as CFURL)
    for source in sources() { TISDisableInputSource(source) }
default:
    break
}
