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

    /// Who is waiting. Each has one request at a time, and neither gets in the way of the other.
    enum Purpose: Int { case typing, reading }

    private let local: LocalTranslator
    private let cloud: Cloud

    // By who writes them, and what they are made from
    private typealias Line = (text: String, notice: String?)
    private var lines: [[String]: Task<Line, Error>] = [:]  // sentences under way
    private var finished: [[String]: Line] = [:]
    private var texts: [String: String] = [:]  // finished translations of highlighted text
    private var work: [Purpose: Task<Void, Never>] = [:]
    private var onSwitch: [Purpose: (String) -> Void] = [:]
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
    @discardableResult
    private func switchOver(_ purpose: Purpose) -> String? {
        guard let notice = cloud.problem.map(Self.notice) else { return nil }
        onSwitch[purpose]?(notice)
        cloud.knock()
        return notice
    }

    private func begin(_ purpose: Purpose, _ onUpdate: @escaping (Update) -> Void) {
        work[purpose]?.cancel()
        onSwitch[purpose] = { onUpdate(.switched($0)) }
    }

    /// Nobody is waiting any more.
    func cancel(_ purpose: Purpose) {
        work[purpose]?.cancel()
        onSwitch[purpose] = nil
        local.cancel(purpose)
        if purpose == .reading { return reading += 1 }
        for task in lines.values { task.cancel() }
        lines = [:]
        finished = finished.filter { $0.value.notice == nil }  // Letsur does it better next time
    }

    /// Gives back the memory of the model on this Mac.
    func unload() {
        for purpose in [Purpose.typing, .reading] { cancel(purpose) }
        local.unload()
    }

    // MARK: - Typing

    /// Sentence by sentence, so that a finished one never changes while the next one is being typed. `onUpdate` runs on
    /// the main thread, and never after `cancel`.
    func translate(_ text: String, onUpdate: @escaping (Update) -> Void) {
        begin(.typing, onUpdate)
        guard cloud.isReady else {
            switchOver(.typing)
            return local.translate(text, onUpdate: onUpdate)
        }
        let sentences = Sentences.split(text).filter { !$0.text.isEmpty }
        let (tasks, key) = (tasks(for: sentences.map(\.text)), Self.key(text, .english))
        work[.typing] = Task { @MainActor in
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
            if isBest { remember(english, as: key) }
            onUpdate(.done(english))
        }
    }

    /// Starts what is new, keeps what is finished or under way, and drops the versions nobody will see.
    private func tasks(for sentences: [String]) -> [Task<Line, Error>] {
        let keys = sentences.indices.map { [Settings.writer.rawValue] + sentences[max(0, $0 - Self.view)...$0] }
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
            let before = Array(zip(key.dropFirst().dropLast(), tasks[max(0, index - Self.view)..<index]))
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
        let notice = switchOver(.typing)
        guard let english = try await local.line(korean, after: turns) else { throw CancellationError() }
        return (english, notice)
    }

    // MARK: - Reading

    /// A text in any language that is not going to change, in one go. It shows up as it is being written.
    func translate(_ text: String, to language: Language, onUpdate: @escaping (Update) -> Void) {
        begin(.reading, onUpdate)
        let key = Self.key(text, language)
        if let known = texts[key] { return onUpdate(.done(known)) }
        guard cloud.isReady else {
            switchOver(.reading)
            return local.translate(text, to: language, onUpdate: onUpdate)
        }
        let isKorean = language == .english && text.contains(where: \.isHangul)
        let messages = isKorean ? Voice.typing(text, after: []) : Voice.reading(text, to: language)
        reading += 1
        let id = reading
        work[.reading] = Task { @MainActor in
            do {
                var result = try await cloud.write(messages, limit: text.utf16.count * 2 + 500) { partial in
                    DispatchQueue.main.async { if self.reading == id { onUpdate(.preview(partial)) } }
                }
                if Task.isCancelled { return }
                reading += 1
                if isKorean { result = Voice.tidy(result, for: text) }
                remember(result, as: key)
                onUpdate(.done(result))
            } catch {
                if Task.isCancelled { return }
                reading += 1  // whatever Letsur has begun is not shown any more
                switchOver(.reading)
                local.translate(text, to: language, onUpdate: onUpdate)
            }
        }
    }

    /// Text that was just typed or read needs no second request when it is highlighted.
    private func remember(_ result: String, as key: String) {
        if texts.count > 200 { texts = [:] }
        texts[key] = result
    }

    private static func key(_ text: String, _ language: Language) -> String {
        "\(Settings.writer.rawValue) \(language.rawValue) \(language == .korean && Settings[.terms]) \(text)"
    }
}
