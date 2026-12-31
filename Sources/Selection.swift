import AppKit
import ApplicationServices

/// The text that is highlighted in the app in front, also where nothing can be typed. Needs the Accessibility permission.
/// Asking an app can take a while, so not from the main thread.
enum Selection {
    struct Found {
        let text: String
        var bounds: NSRect?  // on screen, from the bottom left
    }

    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own question, with a button that leads to the right page of System Settings.
    static func askForPermission() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    }

    /// The front window of an app, as far as it is on the screen.
    static func window(of app: NSRunningApplication) -> NSRect? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        for window in windows where window[kCGWindowOwnerPID] as? pid_t == app.processIdentifier && window[kCGWindowLayer] as? Int == 0 {
            guard let bounds = window[kCGWindowBounds], let rect = CGRect(dictionaryRepresentation: bounds as! CFDictionary), rect.height > 80 else { continue }
            let frame = flipped(rect), parts = NSScreen.screens.map { $0.visibleFrame.intersection(frame) }
            return parts.max { $0.width * $0.height < $1.width * $1.height }
        }
        return nil
    }

    /// Accessibility and the window list count from the top left of the first screen, AppKit from its bottom left.
    fileprivate static func flipped(_ rect: CGRect) -> NSRect {
        NSRect(x: rect.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - rect.maxY, width: rect.width, height: rect.height)
    }

    /// `isLong`: it may be a whole page, which some apps take a while to copy.
    static func read(from app: NSRunningApplication, isLong: Bool = false) -> Found? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        func find() -> Found? { element.element(kAXFocusedUIElementAttribute).flatMap(selection) }
        if let found = find() { return found }
        guard drawsItsOwnText(app) else {
            // Safari's pages only wake up at the first question, and answer the next one
            for _ in 0..<3 {
                usleep(70_000)
                if let found = find() { return found }
            }
            return nil
        }
        // Browsers keep the text of a page to themselves, and PDFs even more so. Their own Copy command still knows it.
        guard !isCanvas(element), let text = copied(from: element, within: isLong ? 1.5 : 0.4) else { return nil }
        return Found(text: text)
    }

    /// A field or a page. Apps differ in which part has the focus, so the parts around it are asked too.
    private static func selection(in focused: AXUIElement) -> Found? {
        var element = focused
        for _ in 0..<6 {
            if let text = element.string(kAXSelectedTextAttribute), !text.isEmpty {
                var bounds: NSRect?
                if let range = element.value(kAXSelectedTextRangeAttribute) {
                    bounds = element.rect(kAXBoundsForRangeParameterizedAttribute, for: range)
                }
                return Found(text: text, bounds: bounds)
            }
            if let range = element.value("AXSelectedTextMarkerRange"),
                let text = element.value("AXStringForTextMarkerRange", for: range) as? String, !text.isEmpty {
                return Found(text: text, bounds: element.rect("AXBoundsForTextMarkerRange", for: range))
            }
            guard let parent = element.element(kAXParentAttribute) else { return nil }
            element = parent
        }
        return nil
    }

    // MARK: - Browsers

    /// Chrome, Zotero and everything built on Chromium or Firefox.
    private static func drawsItsOwnText(_ app: NSRunningApplication) -> Bool {
        guard let bundle = app.bundleURL else { return false }
        if FileManager.default.fileExists(atPath: bundle.appending(path: "Contents/MacOS/XUL").path) { return true }
        let frameworks = (try? FileManager.default.contentsOfDirectory(atPath: bundle.appending(path: "Contents/Frameworks").path)) ?? []
        return frameworks.contains { name in
            ["Electron Framework", "Chrome Framework", "Chromium Framework", "Edge Framework", "Brave", "Arc", "XUL"].contains { name.contains($0) }
        }
    }

    /// Tables and drawings, where one can see that something was copied. "Budget - Google Sheets - Google Chrome"
    private static func isCanvas(_ app: AXUIElement) -> Bool {
        let title = app.element(kAXFocusedWindowAttribute)?.string(kAXTitleAttribute) ?? ""
        let parts = title.replacingOccurrences(of: "–", with: "-").components(separatedBy: " - ")
        return !Set(parts).isDisjoint(with: ["Google Sheets", "Google 스프레드시트", "Figma", "FigJam", "Miro", "Airtable"])
    }

    /// When the user last copied something, which has to stay on the clipboard.
    static var userCopied = Date.distantPast

    /// Presses Edit > Copy.
    private static func copied(from app: AXUIElement, within seconds: Double) -> String? {
        guard let copy = menuItem("C", of: app), copy.value(kAXEnabledAttribute) as? Bool != false else { return nil }
        return copied(to: .general, within: seconds) { AXUIElementPerformAction(copy, kAXPressAction as CFString) == .success }
    }

    /// Has the app copy, takes the text and puts back what was on the clipboard before.
    static func copied(to clipboard: NSPasteboard, within seconds: Double, by copying: () -> Bool) -> String? {
        let start = Date()
        let before = (clipboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { item.data(forType: type).map { _ = copy.setData($0, forType: type) } }
            return copy
        }
        let count = clipboard.changeCount
        guard copying() else { return nil }
        var text: String?
        for _ in 0..<Int(seconds * 100) where text == nil {
            usleep(10_000)
            if clipboard.changeCount != count { text = clipboard.string(forType: .string) }  // the text comes after the change
        }
        guard clipboard.changeCount != count else { return nil }
        let isWholeLine = clipboard.data(forType: .init("org.chromium.web-custom-data"))?.range(of: wholeLine) != nil
        // If they did so in the meantime, it is the same text that is there now. An app may need a moment for it.
        if start.timeIntervalSince(userCopied) > 0.2 {
            clipboard.clearContents()
            clipboard.writeObjects(before)
        }
        return isWholeLine || text?.isEmpty != false ? nil : text
    }

    /// Code editors copy the whole line when nothing is selected, and say so in a note to themselves.
    private static let wholeLine = "\"isFromEmptySelection\":true".data(using: .utf16LittleEndian)!

    /// The menu item with this letter as its ⌘ shortcut.
    private static func menuItem(_ letter: String, of app: AXUIElement) -> AXUIElement? {
        guard let bar = app.element(kAXMenuBarAttribute) else { return nil }
        for menu in bar.children.dropFirst(2).prefix(4) {  // Apple, the app, File, Edit; some have no File
            for item in menu.children.first?.children ?? [] where item.string(kAXMenuItemCmdCharAttribute) == letter {
                if (item.value(kAXMenuItemCmdModifiersAttribute) as? Int ?? 0) == 0 { return item }
            }
        }
        return nil
    }
}

private extension AXUIElement {
    func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }

    func value(_ name: String, for parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(self, name as CFString, parameter, &value) == .success ? value : nil
    }

    func string(_ name: String) -> String? { value(name) as? String }

    func element(_ name: String) -> AXUIElement? {
        value(name).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    var children: [AXUIElement] { value(kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    func rect(_ name: String, for parameter: CFTypeRef) -> NSRect? {
        guard let value = value(name, for: parameter), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.width > 0, rect.height > 0 else { return nil }
        return Selection.flipped(rect)
    }
}
