import Accelerate
import Foundation
import llama

/// The language model, run by llama.cpp on the GPU. Always takes the likeliest word, and never computes the part of a
/// prompt it has just seen. Use from one thread at a time.
final class Model {
    enum Failure: Error { case cannotLoad, cannotRun, tooLong }

    typealias Token = llama_token

    static let room = contextSize - guessSize  // tokens for a prompt and the line that continues it
    private static let contextSize = 2048
    private static let guessSize = 8

    private let model, vocab, context, batch: OpaquePointer
    private var evaluated: [Token] = []

    /// llama.cpp aborts in its own clean-up when an app quits with a model loaded, so that clean-up is skipped.
    private static let quitQuietly: Void = { atexit { fflush(nil); _exit(0) } }()

    init(path: String) throws {
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
        var options = llama_context_default_params()
        options.n_ctx = UInt32(Self.contextSize)
        options.n_batch = UInt32(Self.contextSize)
        guard let model = llama_model_load_from_file(path, llama_model_default_params()) else { throw Failure.cannotLoad }
        guard let context = llama_init_from_model(model, options), let batch = llama_batch_ext_init(context) else {
            llama_model_free(model)
            throw Failure.cannotLoad
        }
        (self.model, self.context, self.batch) = (model, context, batch)
        vocab = llama_model_get_vocab(model)
        _ = Self.quitQuietly
    }

    deinit {
        llama_batch_ext_free(batch)
        llama_free(context)
        llama_model_free(model)
    }

    /// Control tokens such as <｜hy_User｜> only count as such when `isMarkup` is set, so typed text can't fake them.
    func tokens(_ text: String, isMarkup: Bool = false) -> [Token] {
        let count = Int32(text.utf8.count)
        var tokens = [Token](repeating: 0, count: Int(count) + 1)
        let used = llama_tokenize(vocab, text, count, &tokens, count + 1, false, isMarkup)
        return Array(tokens.prefix(Int(max(0, used))))
    }

    /// All tokens that contain one of `characters`.
    func tokens(containing characters: [Character]) -> [Token] {
        let needles = characters.map { Array(String($0).utf8)[...] }
        return (0..<llama_vocab_n_tokens(vocab)).filter { token in
            let piece = bytes(token)
            return needles.contains { needle in piece.indices.contains { piece[$0...].starts(with: needle) } }
        }
    }

    /// Reads the start of all coming prompts ahead of time. That can take seconds, so the result is kept in `file`.
    func prepare(_ start: [Token], file: String?) throws {
        var found = [Token](repeating: 0, count: start.count)
        var count = 0
        if let file, llama_state_seq_load_file(context, file, 0, &found, start.count, &count) > 0, found == start {
            evaluated = start
            return
        }
        forget(from: 0)
        _ = try evaluate(start, choices: 1, without: [])
        if let file { llama_state_seq_save_file(context, file, 0, start, start.count) }
    }

    /// Writes one line that continues `prompt`. Returns nil as soon as `isWanted` says no.
    ///
    /// `draft` is a line the new one will resemble, such as the translation from one key press ago. The model reads the
    /// next few words of it in one go and keeps those it would have written itself: the same line, only sooner.
    func continueLine(
        _ prompt: [Token], draft: [Token], without unwanted: [Token], limit: Int, isWanted: () -> Bool
    ) throws -> String? {
        guard prompt.count + limit <= Self.room else { throw Failure.tooLong }
        let shared = min(zip(evaluated, prompt).prefix { $0 == $1 }.count, prompt.count - 1)
        forget(from: shared)

        var line: [Token] = []
        var next = Array(prompt[shared...])
        var guess = draft.prefix(Self.guessSize)
        while line.count < limit {
            guard isWanted() else { return nil }
            let choices = try evaluate(next + guess, choices: guess.count + 1, without: unwanted)
            let kept = zip(guess, choices).prefix { $0 == $1 }.count
            forget(from: evaluated.count - guess.count + kept)
            for token in choices[...kept] {
                if llama_vocab_is_eog(vocab, token) { return text(line) }
                line.append(token)
                if line.count > 1, bytes(token).contains(10) { return text(line) }
            }
            next = [line.last!]
            guess = draft.lastIndex(of: next[0]).map { draft[($0 + 1)...].prefix(Self.guessSize) } ?? []
        }
        return text(line)
    }

    private func text(_ line: [Token]) -> String {
        let text = String(decoding: line.flatMap(bytes), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix { !$0.isNewline })
    }

    private func forget(from position: Int) {
        llama_memory_seq_rm(llama_get_memory(context), 0, Int32(position), -1)
        evaluated.removeSubrange(position...)
    }

    /// Reads `tokens` and returns the likeliest next token after each of the last `count` of them.
    private func evaluate(_ tokens: [Token], choices count: Int, without unwanted: [Token]) throws -> [Token] {
        llama_batch_ext_clear(batch)
        for (offset, token) in tokens.enumerated() {
            var position = Int32(evaluated.count + offset)
            let index = llama_batch_ext_add_token(batch, 0, token)
            llama_batch_ext_set_pos(batch, index, &position)
            llama_batch_ext_set_output_logits(batch, index, offset >= tokens.count - count)
        }
        guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
            llama_memory_clear(llama_get_memory(context), true)
            evaluated = []
            throw Failure.cannotRun
        }
        evaluated += tokens
        return (tokens.count - count..<tokens.count).map { index in
            let scores = llama_get_logits_ith(context, Int32(index))!
            for token in unwanted { scores[Int(token)] = -.infinity }
            var value: Float = 0
            var best: vDSP_Length = 0
            vDSP_maxvi(scores, 1, &value, &best, vDSP_Length(llama_vocab_n_tokens(vocab)))
            return Token(best)
        }
    }

    private func bytes(_ token: Token) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 256)
        let count = llama_token_to_piece(vocab, token, &buffer, 256, 0, false)
        return buffer.prefix(Int(max(0, count))).map(UInt8.init(bitPattern:))
    }
}
