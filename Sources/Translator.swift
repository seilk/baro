import Foundation

/// English for what is typed, Korean or English for what is highlighted. Claude or Gemini writes it while they can be
/// reached, the model on this Mac otherwise. Use from the main thread.
class Translator: @unchecked Sendable {
    enum Update {
        case preview(String)  // the start of a longer text
        case done(String)
        case switched(String)  // the model on this Mac takes over from Letsur, and why
        case failed
    }

    private let local: LocalTranslator
    private let cloud: Cloud

    private typealias Line = (text: String, notice: String?)
    private var lines: [[String]: Task<Line, Error>] = [:]  // under way, by the sentence and those before it
    private var finished: [[String]: Line] = [:]
    private var texts: [String: String] = [:]  // finished translations of highlighted text
    private var writer = Settings.writer  // of all of these
    private var work: Task<Void, Never>?
    private var onSwitch: (String) -> Void = { _ in }  // of the newest request
    private var reading = 0  // which highlighted text is being translated

    private static let view = 3  // sentences before the current one that are shown to the model

    init(modelPath: String, cache: String? = nil, cloud: Cloud = .shared) {
        local = LocalTranslator(modelPath: modelPath, cache: cache)
        self.cloud = cloud
    }

    /// How long to wait for the next key before asking. The model on this Mac is quick enough to follow every word.
    var pause: (inWord: Double, afterWord: Double) { cloud.isReady ? (0.35, 0.35) : (0.15, 0) }

    func warmUp() {
        if cloud.isReady { return cloud.warmUp() }
        local.warmUp()
        cloud.knock()
    }

    /// For the user, when Letsur has a problem.
    static func notice(_ problem: String) -> String {
        Settings.model == nil ? "\(problem), and there is no model on this Mac" : "\(problem), using \(Settings.modelName) on this Mac"
    }

    /// The model on this Mac takes over although the user has chosen another.
    private func switchOver() -> String? {
        guard let notice = cloud.problem.map(Self.notice) else { return nil }
        onSwitch(notice)
        cloud.knock()
        return notice
    }

    /// Drops all requests so far.
    func cancel() {
        work?.cancel()
        reading += 1
        for task in lines.values { task.cancel() }
        lines = [:]
        finished = finished.filter { $0.value.notice == nil }  // Letsur does it better next time
        onSwitch = { _ in }
        local.cancel()
    }

    // MARK: - Typing

    /// Sentence by sentence, so that a finished one never changes while the next one is being typed. `onUpdate` runs on
    /// the main thread, and never after `cancel`.
    func translate(_ text: String, onUpdate: @escaping (Update) -> Void) {
        work?.cancel()
        checkWriter()
        onSwitch = { onUpdate(.switched($0)) }
        guard cloud.isReady else {
            _ = switchOver()
            return local.translate(text, onUpdate: onUpdate)
        }
        let sentences = Sentences.split(text).filter { !$0.text.isEmpty }
        let tasks = tasks(for: sentences.map(\.text))
        work = Task { @MainActor in
            var english = ""
            var isBest = true
            for (sentence, task) in zip(sentences, tasks) {
                guard let line = try? await task.value else {
                    if !Task.isCancelled { onUpdate(.failed) }
                    return
                }
                if Task.isCancelled { return }
                english += line.text + sentence.gap
                if let notice = line.notice {
                    isBest = false
                    onUpdate(.switched(notice))
                }
                onUpdate(.preview(english))
            }
            if isBest { remember(english, for: text, .english) }
            onUpdate(.done(english))
        }
    }

    /// Starts what is new, keeps what is finished or under way, and drops the versions nobody will see.
    private func tasks(for sentences: [String]) -> [Task<Line, Error>] {
        let keys = sentences.indices.map { Array(sentences[max(0, $0 - Self.view)...$0]) }
        for (key, task) in lines where !keys.contains(key) {
            task.cancel()
            lines[key] = nil
        }
        if finished.count > 500 { finished = [:] }
        var tasks: [Task<Line, Error>] = []
        for (index, key) in keys.enumerated() {
            if let line = finished[key] {
                tasks.append(Task { line })
                continue
            }
            if let task = lines[key] {
                tasks.append(task)
                continue
            }
            let before = Array(zip(key.dropLast(), tasks[max(0, index - Self.view)..<index]))
            let task = Task { @MainActor in
                defer { if !Task.isCancelled { lines[key] = nil } }  // a failed one can be tried again
                var turns: [Prompt.Pair] = []
                for (korean, task) in before { turns.append((korean, try await task.value.text)) }
                let line = try await write(key.last!, after: turns)
                finished[key] = line
                return line
            }
            lines[key] = task
            tasks.append(task)
        }
        return tasks
    }

    private func write(_ korean: String, after turns: [Prompt.Pair]) async throws -> Line {
        if cloud.isReady {
            do {
                let english = try await cloud.write(Voice.typing(korean, after: turns), limit: korean.utf16.count * 3 + 60)
                return (Voice.tidy(english, for: korean), nil)
            } catch is CancellationError {
                throw CancellationError()
            } catch {}
        }
        let notice = switchOver()
        guard let english = try await local.line(korean, after: turns) else { throw CancellationError() }
        return (english, notice)
    }

    // MARK: - Reading

    /// A text in any language that is not going to change, in one go. It shows up as it is being written.
    func translate(_ text: String, to language: Language, onUpdate: @escaping (Update) -> Void) {
        work?.cancel()
        checkWriter()
        if let known = texts[Self.key(text, language)] { return onUpdate(.done(known)) }
        onSwitch = { onUpdate(.switched($0)) }
        guard cloud.isReady else {
            _ = switchOver()
            return local.translate(text, to: language, onUpdate: onUpdate)
        }
        let isKorean = language == .english && text.contains(where: \.isHangul)
        let messages = isKorean ? Voice.typing(text, after: []) : Voice.reading(text, to: language)
        reading += 1
        let id = reading
        work = Task { @MainActor in
            do {
                var result = try await cloud.write(messages, limit: text.utf16.count * 2 + 500) { partial in
                    DispatchQueue.main.async { if self.reading == id { onUpdate(.preview(partial)) } }
                }
                if Task.isCancelled { return }
                reading += 1
                if isKorean { result = Voice.tidy(result, for: text) }
                remember(result, for: text, language)
                onUpdate(.done(result))
            } catch {
                if Task.isCancelled { return }
                reading += 1  // whatever Letsur has begun is not shown any more
                _ = switchOver()
                local.translate(text, to: language, onUpdate: onUpdate)
            }
        }
    }

    private func checkWriter() {
        if writer != Settings.writer { (writer, finished, texts) = (Settings.writer, [:], [:]) }
    }

    /// Text that was just typed or read needs no second request when it is highlighted.
    private func remember(_ result: String, for text: String, _ language: Language) {
        if texts.count > 200 { texts = [:] }
        texts[Self.key(text, language)] = result
    }

    private static func key(_ text: String, _ language: Language) -> String {
        "\(language.rawValue) \(language == .korean && Settings[.terms]) \(text)"
    }
}
