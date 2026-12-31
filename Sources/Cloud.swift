import Foundation
import os

/// Claude or Gemini, through Letsur's gateway. Only used when there is a key; the key lives in a file only the user can read.
final class Cloud: Sendable {
    enum Failure: Error { case refused(Int), empty, cut }

    struct Message {
        let role: String
        let content: String
        var endsFixedPart = false  // everything up to here is the same in every request
    }

    static let shared = Cloud(key: Cloud.storedKey)

    private let key: String?
    private let session: URLSession
    private let patience: Double  // seconds until Gemini is asked as well
    private let quiet: Double  // seconds until the next look whether Letsur is back
    private let rest = OSAllocatedUnfairLock<Rest?>(initialState: nil)

    /// After a failure, the model on this Mac takes over for a while.
    private struct Rest {
        let reason: String
        var end: Date
        let isUnreachable: Bool  // then it only ends when Letsur has been heard from
    }

    private static let address = URL(string: "https://gw.letsur.ai/v1/chat/completions")!
    private static let ownSession: URLSession = {
        let options = URLSessionConfiguration.ephemeral  // nothing typed ends up in a cache on disk
        options.httpAdditionalHeaders = ["User-Agent": "Baro/2.0"]  // the gateway turns away a name without a version
        return URLSession(configuration: options)
    }()

    init(key: String?, session: URLSession = ownSession, patience: Double = 3, quiet: Double = 5) {
        (self.key, self.session, self.patience, self.quiet) = (key, session, patience, quiet)
    }

    var hasKey: Bool { key != nil }

    private var isWanted: Bool { hasKey && Settings.writer != .local }

    var isReady: Bool { isWanted && rest.withLock { $0.map { !$0.isUnreachable && $0.end < .now } ?? true } }

    /// Why the model on this Mac writes instead. Nil again as soon as Letsur has answered.
    var problem: String? { isWanted ? rest.withLock { $0?.reason } : nil }

    /// Opens the connection ahead of the first request, which saves that one about half a second.
    func warmUp() {
        guard isReady else { return }
        var request = URLRequest(url: Self.address)
        request.httpMethod = "HEAD"
        session.dataTask(with: request).resume()
    }

    /// While Letsur cannot be reached, nobody should have to wait for it. So this looks on the side whether it is back, and
    /// the next translation goes there again.
    func knock() {
        let isDue = rest.withLock { rest in
            guard let old = rest, old.isUnreachable, old.end < .now else { return false }
            rest!.end = .now + quiet
            return true
        }
        guard isDue else { return }
        var request = URLRequest(url: Self.address, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        session.dataTask(with: request) { [rest] _, response, _ in
            guard let status = (response as? HTTPURLResponse)?.statusCode, status < 500 else { return }
            rest.withLock { if $0?.isUnreachable == true { $0 = nil } }
            Log.cloud.info("Letsur is back")
        }.resume()
    }

    /// Calls `onText` with all of the text so far, on any thread. `limit` is in tokens.
    ///
    /// Most answers start within three seconds, but some take eight. So when one is late, or fails, Gemini is asked as
    /// well, and the first to say something is heard out.
    func write(_ messages: [Message], limit: Int, onText: @escaping @Sendable (String) -> Void = { _ in }) async throws -> String {
        let heard = OSAllocatedUnfairLock<Int?>(initialState: nil)  // which of the two
        do {
            let text = try await withThrowingTaskGroup(of: String?.self) { group in
                defer { group.cancelAll() }
                var (asked, failed) = (0, 0)
                func ask(_ writer: Settings.Writer, timeout: Double) {
                    let id = asked
                    asked += 1
                    group.addTask {
                        try await self.ask(writer, messages, limit: limit, timeout: timeout) { text in
                            guard heard.withLock({ $0 = $0 ?? id; return $0 == id }) else { throw CancellationError() }
                            onText(text)
                        }
                    }
                }
                ask(Settings.writer, timeout: 8)
                group.addTask {
                    try await Task.sleep(for: .seconds(self.patience))
                    return nil
                }
                while let result = await group.nextResult() {
                    if case .success(let text?) = result { return text }
                    if case .failure(let error) = result, !(error is CancellationError) {
                        failed += 1
                        if failed == 2 { throw error }
                        heard.withLock { $0 = nil }
                    }
                    if asked == 1, !Task.isCancelled, heard.withLock({ $0 == nil }) { ask(.gemini, timeout: 5) }
                }
                throw Failure.cut
            }
            rest.withLock { $0 = nil }
            return text
        } catch {
            if Task.isCancelled { throw CancellationError() }
            pause(after: error)
            throw error
        }
    }

    private func ask(
        _ writer: Settings.Writer, _ messages: [Message], limit: Int, timeout: Double, onText: (String) throws -> Void
    ) async throws -> String {
        let start = Date()
        var request = URLRequest(url: Self.address, timeoutInterval: timeout)  // seconds without a byte
        request.httpMethod = "POST"
        request.setValue("Bearer \(key ?? "")", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Self.body(messages, limit: limit, writer: writer)
        let (lines, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure.refused(status) }
        let text = try await Self.read(lines.lines, onText: onText)
        Log.cloud.info("\(writer.rawValue, privacy: .public) took \(-start.timeIntervalSinceNow, format: .fixed(precision: 2)) s")
        return text
    }

    static func body(_ messages: [Message], limit: Int, writer: Settings.Writer) throws -> Data {
        struct Turn: Encodable {
            let role: String
            let content: Content
        }
        enum Content: Encodable {
            case plain(String), kept(String)
            struct Part: Encodable {
                let type = "text"
                let text: String
                let cache_control = ["type": "ephemeral", "ttl": "1h"]
            }
            func encode(to encoder: Encoder) throws {
                switch self {
                case .plain(let text): try text.encode(to: encoder)
                case .kept(let text): try [Part(text: text)].encode(to: encoder)
                }
            }
        }
        struct Body: Encodable {
            let model: String
            let messages: [Turn]
            let max_tokens: Int
            let stream = true
            let reasoning: [String: String]
        }
        let turns = messages.map { message in
            // Claude keeps the instructions and the examples for an hour, which makes a request eight times cheaper. The
            // gateway garbles this form for Gemini, so everything else stays plain.
            let isKept = message.endsFixedPart && writer == .claude
            return Turn(role: message.role, content: isKept ? .kept(message.content) : .plain(message.content))
        }
        // Gemini would think for seconds, which does not help here. Claude always thinks a little, unseen, and that counts too.
        let isClaude = writer == .claude
        return try JSONEncoder().encode(
            Body(model: writer.rawValue, messages: turns, max_tokens: limit + (isClaude ? 1000 : 0), reasoning: ["effort": isClaude ? "low" : "none"]))
    }

    private struct Chunk: Decodable {
        struct Choice: Decodable { let delta: Delta?; let finish_reason: String? }
        struct Delta: Decodable { let content: String? }
        let choices: [Choice]?
    }

    /// Only a text that was written to its end counts.
    static func read<Lines: AsyncSequence>(_ lines: Lines, onText: (String) throws -> Void) async throws -> String where Lines.Element == String {
        var text = ""
        var end: String?
        for try await line in lines where line.hasPrefix("data: {") {
            let choice = (try? JSONDecoder().decode(Chunk.self, from: Data(line.dropFirst(6).utf8)))?.choices?.first
            if let piece = choice?.delta?.content, !piece.isEmpty {
                text += piece
                try onText(text)
            }
            end = choice?.finish_reason
            if end != nil { break }  // the connection stays open a little longer
        }
        try Task.checkCancellation()
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.empty }
        guard end == "stop" else { throw Failure.cut }
        return text
    }

    private func pause(after error: Error) {
        let (reason, seconds, isUnreachable): (String, Double, Bool) = switch error {
        case Failure.refused(401): ("Letsur refused the key", 600, false)
        case Failure.refused(402): ("Letsur credit is used up", 600, false)
        case Failure.refused(429): ("Letsur is limiting requests", 30, false)
        case Failure.refused(let status): ("Letsur is unavailable (error \(status))", 30, false)
        case Failure.empty: ("Letsur sent no answer", 0, false)
        case Failure.cut: ("Letsur broke off its answer", 0, false)
        case URLError.notConnectedToInternet, URLError.dataNotAllowed: ("No internet connection", quiet, true)
        default: ("Letsur cannot be reached", quiet, true)
        }
        rest.withLock { $0 = Rest(reason: reason, end: .now + seconds, isUnreachable: isUnreachable) }
        Log.cloud.error("\(reason, privacy: .public), error \((error as NSError).code)")
    }

    // MARK: - The key

    private static let keyFile = Settings.folder.appending(path: "letsur.key")

    private static var storedKey: String? {
        guard let key = try? String(contentsOf: keyFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return key.isEmpty ? nil : key
    }

    /// Only this user can read the file. An empty key removes it.
    static func store(key: String) throws {
        try? FileManager.default.removeItem(at: keyFile)
        guard !key.isEmpty else { return }
        try FileManager.default.createDirectory(at: Settings.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard FileManager.default.createFile(atPath: keyFile.path, contents: Data(key.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

/// What happened and when, never what was typed: `log show --predicate 'subsystem == "dev.baro"'`
enum Log {
    static let cloud = Logger(subsystem: "dev.baro", category: "cloud")
    static let session = Logger(subsystem: "dev.baro", category: "session")
}
