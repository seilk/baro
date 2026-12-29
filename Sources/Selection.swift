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

    static func read(from app: NSRunningApplication) -> Found? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        if let focused = element.element(kAXFocusedUIElementAttribute), let found = selection(in: focused) { return found }
        // Browsers keep the text of a page to themselves, and PDFs even more so. Their own Copy command still knows it.
        guard drawsItsOwnText(app), let text = copied(from: element) else { return nil }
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

    /// Presses Edit > Copy, takes the text and puts back what was on the clipboard before.
    private static func copied(from app: AXUIElement) -> String? {
        guard let copy = menuItem("C", of: app), copy.value(kAXEnabledAttribute) as? Bool != false else { return nil }
        let clipboard = NSPasteboard.general
        let before = (clipboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { item.data(forType: type).map { _ = copy.setData($0, forType: type) } }
            return copy
        }
        let count = clipboard.changeCount
        guard AXUIElementPerformAction(copy, kAXPressAction as CFString) == .success else { return nil }
        var text: String?
        for _ in 0..<40 where text == nil {
            usleep(10_000)
            if clipboard.changeCount != count { text = clipboard.string(forType: .string) }  // the text comes after the change
        }
        guard clipboard.changeCount != count else { return nil }
        let isWholeLine = clipboard.data(forType: .init("org.chromium.web-custom-data"))?.range(of: wholeLine) != nil
        clipboard.clearContents()
        clipboard.writeObjects(before)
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

    /// Accessibility counts from the top left of the first screen, AppKit from its bottom left.
    func rect(_ name: String, for parameter: CFTypeRef) -> NSRect? {
        guard let value = value(name, for: parameter), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.width > 0, rect.height > 0 else { return nil }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }
}
