import AppKit
import Carbon

/// Baro among the keyboards of this Mac. The app lives in `home`. Whatever lies in `place` is a keyboard, so there is a copy of
/// it while Baro is on. While it is off, the copy waits in `shelf`. Then Baro is in no menu and no switcher, and macOS still
/// knows that the user has allowed it. (To switch a keyboard off and on again the official way brings that question back every
/// time.) The keyboard goes on running meanwhile, so that every window can use it again at once. Only a copy will do: behind a
/// link macOS does not see that Baro is running, and tells the apps after a while that it has crashed.
enum Keyboard {
    static let home = Settings.folder.appending(path: "Baro.app")
    private static let place = URL.libraryDirectory.appending(path: "Input Methods/Baro.app")
    private static let shelf = Settings.folder.appending(path: "Off/Baro.app")

    /// This process was started from `home`, at login or after an update. It hands over to the keyboard, or shows that Baro is off.
    static let isHome = isHere(home)
    /// A build that was only made to be tried out is neither.
    static let isInstalled = isHome || isHere(place)

    private static func isHere(_ app: URL) -> Bool { Bundle.main.bundleURL.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path }

    /// False if this copy runs already.
    static func isAlone() -> Bool {
        let program = open(Bundle.main.executablePath!, O_RDONLY | O_CLOEXEC)  // stays open, and with it the lock
        return program < 0 || flock(program, LOCK_EX | LOCK_NB) == 0
    }

    static var isListed: Bool { exists(place) }
    static var isChosen: Bool { id(of: TISCopyCurrentKeyboardInputSource().takeRetainedValue()) == own }

    /// The other process, the one that was not started from `home`.
    static var isRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: own).contains { $0 != .current && kill($0.processIdentifier, 0) == 0 }
    }

    /// Leaves everything to the keyboard, and ends this process. `isBack`: Baro was off until now, or is new. If not, and there is no
    /// keyboard, the user has taken it away, and that is how it stays.
    static func handOver(isBack: Bool) {
        Settings.store.synchronize()  // the keyboard reads them, too
        if isBack { putBack() }
        guard isListed else { exit(0) }
        // Both have the same name, so macOS would take a request from here for one about this process. `open` goes by the place
        let open = Process()
        (open.executableURL, open.arguments) = (URL(filePath: "/usr/bin/open"), ["-g", place.path])
        open.terminationHandler = { exit($0.terminationStatus) }
        do { try open.run() } catch { exit(1) }  // then macOS starts it at the next text field
    }

    static func join(isChosen: Bool) {
        guard isInstalled else { return }
        putBack()
        TISRegisterInputSource(place as CFURL)
        take(isChosen: isChosen)
    }

    /// At first macOS may say that Baro is not there, or not switched on. Only if it goes on saying so, the user has not allowed Baro
    /// yet, or has taken it out. To switch it on brings up the question whether to allow it, even if that was answered long ago.
    private static func take(isChosen: Bool, tries: Int = 12) {
        announce(after: 0.3) { isSwitchedOn in
            guard Power.shared.isOn else { return }
            if isSwitchedOn {
                if isChosen { change(toBaro: true) }
                announce(after: 1.2)
            } else if tries > 1 {
                Log.session.info("macOS does not have Baro yet")
                take(isChosen: isChosen, tries: tries - 1)
            } else if let baro = sources(own).first {
                Log.session.info("asks macOS to allow Baro")
                TISEnableInputSource(baro)
            } else {
                Log.session.error("macOS does not find Baro among the keyboards")
            }
        }
    }

    static func leave() {
        guard isInstalled else { return }
        if isChosen { change(toBaro: false, then: putAway) } else { putAway() }  // the app in front has to say goodbye first
    }

    // MARK: - The choice

    /// Baro, or else the one for Latin letters, as macOS does it itself, or any other.
    private static func choose(baro: Bool) {
        let latin = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        _ = (baro ? sources(own) : ([latin] + sources(isInUse: true)).filter { id(of: $0) != own }).first { TISSelectInputSource($0) == noErr }
    }

    /// macOS tells the app in front twice: that the keyboard has changed, and to change it. An app that hears them in this order takes
    /// the second for done, and goes on with the old keyboard, whatever the input menu shows. The menu itself only sends the second.
    /// So does any process that has chosen a keyboard and does not know that it is not chosen any more: a messenger. An app that was
    /// not done with the change before has missed it, and the messenger goes again. (Without a text field it goes in vain.)
    private static func change(toBaro: Bool, pause: Double = 0.1, then finish: @escaping () -> Void = {}) {
        let messenger = Process(), input = Pipe(), output = Pipe()
        (messenger.executableURL, messenger.arguments) = (Bundle.main.executableURL, ["choose", toBaro ? "baro" : "another"])
        (messenger.standardInput, messenger.standardOutput) = (input, output)
        output.fileHandleForReading.readabilityHandler = {
            $0.readabilityHandler = nil
            DispatchQueue.main.async {
                choose(baro: !toBaro)
                DispatchQueue.main.asyncAfter(deadline: .now() + pause) { try? input.fileHandleForWriting.close() }
            }
        }
        messenger.terminationHandler = { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard Power.shared.isOn == toBaro else { return toBaro ? leave() : join(isChosen: true) }  // turned off or on meanwhile
                let isInUse = InputController.active != nil
                Log.session.info("change to \(toBaro ? "Baro" : "another", privacy: .public), chosen: \(isChosen), in use: \(isInUse)")
                if isChosen != toBaro || isInUse != toBaro, pause < 0.4 { return change(toBaro: toBaro, pause: pause * 2, then: finish) }
                if isChosen != toBaro { choose(baro: toBaro) }
                finish()
            }
        }
        do {
            try messenger.run()
        } catch {
            choose(baro: toBaro)
            finish()
        }
    }

    /// The messenger. It makes its choice, and once its input ends, it does so again.
    static func deliver() -> Never {
        alarm(5)
        let toBaro = CommandLine.arguments.last == "baro"
        choose(baro: toBaro)
        print("chosen")
        fflush(stdout)
        _ = readLine()
        choose(baro: toBaro)
        exit(0)
    }

    // MARK: - The copy

    private static func exists(_ app: URL) -> Bool { FileManager.default.fileExists(atPath: app.path) }

    private static func putBack() {
        guard !exists(place) else { return }
        do {
            if exists(shelf) { try FileManager.default.moveItem(at: shelf, to: place) } else { try FileManager.default.copyItem(at: home, to: place) }
        } catch {
            Log.session.error("cannot put the keyboard back: \(error)")
        }
    }

    private static func putAway() {
        do {
            if exists(place) {
                if exists(shelf) { try FileManager.default.trashItem(at: shelf, resultingItemURL: nil) }  // one from an earlier time
                try FileManager.default.createDirectory(at: shelf.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: place, to: shelf)
            }
        } catch {
            Log.session.error("cannot put the keyboard away: \(error)")
        }
        TISRegisterInputSource(place as CFURL)
        for wait in [0.3, 1.5] { announce(after: wait) }
    }

    /// Running programs, such as the input menu, keep their own list. They hear of a new app when it is registered, but often not
    /// that one has gone. They always look again when another program has switched a keyboard on or off. This one has a list, too, so
    /// a herald does it. All that is only of use once macOS has taken in the change, which takes it a tenth of a second, or longer
    /// when it is busy. So this comes twice. `finish` hears whether Baro is switched on.
    private static func announce(after wait: Double, then finish: @escaping (Bool) -> Void = { _ in }) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            let herald = Process()
            (herald.executableURL, herald.arguments) = (home.appending(path: "Contents/MacOS/Baro"), ["announce"])
            herald.terminationHandler = { herald in DispatchQueue.main.async { finish(herald.terminationStatus == 0) } }
            do { try herald.run() } catch { finish(false) }
        }
    }

    /// The herald. It switches one of Apple's that nobody can see on and off. As it is new, it also knows whether Baro is switched on. A
    /// program that has asked macOS at the wrong moment gets the same answer until another one changes something.
    static func herald() -> Never {
        let isSwitchedOn = sources(own).first.map(isEnabled) ?? false
        if let unseen = sources("com.apple.50onPaletteIM").first, !isEnabled(unseen) {
            TISEnableInputSource(unseen)
            TISDisableInputSource(unseen)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))  // until the word is out
        exit(isSwitchedOn ? 0 : 1)
    }

    // MARK: - Input sources

    private static let own = "dev.baro.inputmethod.Baro"

    private static func sources(_ id: String? = nil, isInUse: Bool = false) -> [TISInputSource] {
        let filter = id.map { [kTISPropertyInputSourceID as String: $0] as CFDictionary }
            ?? [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource!, kTISPropertyInputSourceIsSelectCapable as String: true] as CFDictionary
        return TISCreateInputSourceList(filter, !isInUse)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func id(of source: TISInputSource) -> String? {
        TISGetInputSourceProperty(source, kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String }
    }

    private static func isEnabled(_ source: TISInputSource) -> Bool {
        TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled).map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false
    }
}
