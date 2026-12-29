import Foundation

/// What can be switched in Baro's menu.
enum Settings {
    enum Switch: String {
        case typing  // English while you type
        case highlights  // a translation of whatever is highlighted
        case everywhere  // also outside text fields: PDFs, web pages, messages
        case terms  // a line on each hard term below a translation
    }

    /// Who writes the translations. The first two do it better and need a connection.
    enum Writer: String {
        case claude = "claude-opus-5-6"
        case gemini = "gemini-helium"
        case local
    }

    static var store = UserDefaults.standard

    static subscript(_ name: Switch) -> Bool {
        get { store.object(forKey: name.rawValue) == nil || store.bool(forKey: name.rawValue) }
        set { store.set(newValue, forKey: name.rawValue) }
    }

    static var writer: Writer {
        get { Writer(rawValue: store.string(forKey: "writer") ?? "") ?? .claude }
        set { store.set(newValue.rawValue, forKey: "writer") }
    }

    /// What Japanese, Chinese and the rest turn into. Korean always becomes English, and English Korean.
    static var foreign: Language {
        get { Language(rawValue: store.string(forKey: "foreign") ?? "") ?? .korean }
        set { store.set(newValue.rawValue, forKey: "foreign") }
    }

    /// Outside the app, so that updates and `make clean` leave it alone.
    static let folder = URL.applicationSupportDirectory.appending(path: "Baro")

    /// The model on this Mac: the one that was installed last.
    static let model: URL? = {
        func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "gguf" }.max { date($0) < date($1) }
    }()

    /// Hy-MT3-7B.gguf is "Hy-MT3 7B".
    static let modelName = model.map {
        $0.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-(?=[0-9.]+B$)", with: " ", options: .regularExpression)
    } ?? "A model"

    static let cache: URL = {
        let folder = URL.cachesDirectory.appending(path: "dev.baro.inputmethod.Baro")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()
}

enum Language: String {
    case korean, english
}
