import Foundation
import os

/// Translates on this Mac. While one translation runs, only the newest request of each purpose waits for its turn.
final class LocalTranslator: @unchecked Sendable {
    typealias Update = Translator.Update

    private let path: String
    private let cache: String?  // where to keep what the model made of the examples; never anything the user typed
    private let queue = DispatchQueue(label: "translator", qos: .userInitiated)
    private let requests = OSAllocatedUnfairLock(initialState: [Requests(), Requests()])  // by purpose
    private let uses = OSAllocatedUnfairLock(initialState: 0)

    private struct Requests { var newest = 0, cancelled = 0 }

    // Only touched on `queue`
    private var model: Model?
    private var format = Prompt.Format.all[0]
    private var examples: [Model.Token] = []
    private var stiff: [Model.Token] = []  // the model loves — and ; but hardly anyone types them in a chat
    private var finished: [String: String] = [:]  // so that they are only translated once
    private var latest = ""  // the line written last: while you type, the next one is much like it

    private static let stiffCharacters: [Character] = ["—", ";"]
    private static let idleTime = 600.0  // seconds until the model's memory is given back

    init(modelPath: String, cache: String? = nil) {
        (path, self.cache) = (modelPath, cache)
    }

    /// Loads the model ahead of the first request.
    func warmUp() {
        queue.async {
            if self.model == nil { _ = try? self.english("안녕하세요", isWanted: { true }, onPartial: { _ in }) }
        }
        unloadWhenIdle()
    }

    /// `onUpdate` runs on the main thread, and never after `cancel`. A request that has started is finished even if a newer
    /// one is waiting: its result is a preview for the user and a draft for the model.
    func translate(_ text: String, onUpdate: @escaping (Update) -> Void) {
        run(.typing, onUpdate) { try self.english(text, isWanted: $0, onPartial: $1) }
    }

    /// The same for a text in any language, that is not going to change.
    func translate(_ text: String, to language: Language, onUpdate: @escaping (Update) -> Void) {
        run(.reading, onUpdate) { try self.read(text, to: language, isWanted: $0, onPartial: $1) }
    }

    /// The next sentence of a text that has been translated up to here. Nil when nobody waits for it any more.
    func line(_ korean: String, after turns: [Prompt.Pair]) async throws -> String? {
        let isCancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(with: Result { try self.write(korean, after: turns) { !isCancelled.withLock { $0 } } })
                }
                unloadWhenIdle()
            }
        } onCancel: {
            isCancelled.withLock { $0 = true }
        }
    }

    private func run(
        _ purpose: Translator.Purpose, _ onUpdate: @escaping (Update) -> Void,
        _ work: @escaping (_ isWanted: () -> Bool, _ onPartial: (String) -> Void) throws -> String?
    ) {
        let own = purpose.rawValue
        let id = requests.withLock { $0[own].newest += 1; return $0[own].newest }
        let isNewest = { self.requests.withLock { $0[own].newest == id } }
        let isWanted = { self.requests.withLock { $0[own].cancelled < id } }
        let send = { (update: Update) in
            DispatchQueue.main.async { if isWanted() { onUpdate(update) } }
        }
        queue.async {
            guard isNewest(), isWanted() else { return }
            do {
                if let text = try work(isWanted, { send(.preview($0)) }) { send(.done(text)) }
            } catch {
                send(.failed)
            }
        }
        unloadWhenIdle()
    }

    /// Drops all of its requests so far.
    func cancel(_ purpose: Translator.Purpose) {
        requests.withLock { $0[purpose.rawValue].cancelled = $0[purpose.rawValue].newest }
    }

    func unload() {
        queue.async { self.model = nil }
    }

    private func unloadWhenIdle() {
        let id = uses.withLock { $0 += 1; return $0 }
        queue.asyncAfter(deadline: .now() + Self.idleTime) {
            if self.uses.withLock({ $0 == id }) { self.model = nil }
        }
    }

    // MARK: - On the queue

    /// Translates sentence by sentence. The model sees the two sentences before each one as earlier turns of the chat,
    /// so pronouns and tone carry over, and a finished sentence never changes while the next one is being typed.
    func english(_ text: String, isWanted: () -> Bool, onPartial: (String) -> Void) throws -> String? {
        let sentences = Sentences.split(text)
        var turns: [Prompt.Pair] = []
        var english = ""
        for (index, sentence) in sentences.enumerated() where !sentence.text.isEmpty {
            let recent = Array(turns.suffix(2))
            let key = (recent.flatMap { [$0.korean, $0.english] } + [sentence.text]).joined(separator: "\0")
            guard let line = try finished[key] ?? write(sentence.text, after: recent, isWanted: isWanted) else { return nil }
            turns.append((sentence.text, line))
            english += line + sentence.gap
            guard index < sentences.count - 1 else { break }
            if finished.count > 500 { finished = [:] }
            finished[key] = line
            onPartial(english)
        }
        return english
    }

    /// Any language into Korean or English, a sentence at a time. The examples only show Korean to English, so they are
    /// left out here and read back in afterwards.
    private func read(_ text: String, to language: Language, isWanted: () -> Bool, onPartial: (String) -> Void) throws -> String? {
        let model = try model ?? load()
        defer { try? model.prepare(examples, file: cache) }
        var result = ""
        for sentence in Sentences.split(text) where !sentence.text.isEmpty {
            let source = model.tokens(Prompt.instruction(for: language) + sentence.text)
            let prompt = model.tokens(format.start + format.korean, isMarkup: true) + source + model.tokens(format.english, isMarkup: true)
            let line = try model.continueLine(prompt, draft: [], without: [], limit: source.count * 2 + 48, isWanted: isWanted)
            guard let line else { return nil }
            result += line + sentence.gap
            onPartial(result)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func write(_ korean: String, after turns: [Prompt.Pair], isWanted: () -> Bool) throws -> String? {
        let model = try model ?? load()
        let source = model.tokens(Shorthand.spellOut(korean))
        let request = model.tokens(format.korean, isMarkup: true) + source + model.tokens(format.english, isMarkup: true)
        let limit = source.count * 2 + 24
        var context = turns.map { turn($0, model) }
        while !context.isEmpty, examples.count + context.joined().count + request.count + limit > Model.room {
            context.removeFirst()
        }
        let line = try model.continueLine(
            examples + context.joined() + request, draft: model.tokens(latest),
            without: korean.contains(where: Self.stiffCharacters.contains) ? [] : stiff, limit: limit, isWanted: isWanted)
        guard let line else { return nil }
        latest = line
        return Self.matchEnd(of: line, to: korean)
    }

    private func load() throws -> Model {
        let model = try Model(path: path)
        format = Prompt.Format.all.first { model.tokens($0.korean, isMarkup: true).count == 1 } ?? format
        examples = model.tokens(format.start, isMarkup: true)
        for (index, example) in Prompt.examples.enumerated() {
            examples += turn(index == 0 ? (Prompt.instruction(for: .english) + example.korean, example.english) : example, model)
        }
        try model.prepare(examples, file: cache)
        stiff = model.tokens(containing: Self.stiffCharacters)
        self.model = model
        return model
    }

    private func turn(_ pair: Prompt.Pair, _ model: Model) -> [Model.Token] {
        model.tokens(format.korean, isMarkup: true) + model.tokens(Shorthand.spellOut(pair.korean))
            + model.tokens(format.english, isMarkup: true) + model.tokens(pair.english) + model.tokens(format.end, isMarkup: true)
    }

    /// Ends the English the way the Korean ends. No full stop typed, none added: chat stays chat.
    static func matchEnd(of english: String, to korean: String) -> String {
        guard english.hasSuffix("."), !english.hasSuffix(".."), let end = korean.last else { return english }
        if end == "!" { return english.dropLast() + "!" }
        return end.isPunctuation ? english : String(english.dropLast())
    }
}
