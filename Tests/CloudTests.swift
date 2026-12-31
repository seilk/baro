import Foundation

func cloudTests() {
    // The request. Gemini gets garbled messages unless every text is plain; Claude has one marked message to keep.
    let messages = Voice.typing("먼저 들어가세요.", after: [("비 온다", "It's raining")])
    let gemini = request(messages, .gemini)
    expect(gemini.texts.count, messages.count, "all plain")
    expect(gemini.marked, [])
    expect(gemini.reasoning, "none")
    let claude = request(messages, .claude)
    expect(claude.texts.count, messages.count - 1)
    expect(claude.marked, [messages.count - 4], "the last example, before what was typed earlier")
    expect(claude.reasoning, "low")
    expect(claude.limit >= gemini.limit + 1000, true, "Claude thinks before it writes, and that counts")

    // The answer. Half a sentence never passes for a finished one.
    let start = [#"data: {"choices":[{"delta":{"content":"You said"}}]}"#, #"data: {"choices":[{"delta":{"content":" a bite "}}]}"#]
    func ending(_ reason: String) -> String { #"data: {"choices":[{"delta":{},"finish_reason":"\#(reason)"}]}"# }
    expect(answer(start + [ending("stop"), "data: [DONE]"]), "You said a bite")
    expect(answer(start + [ending("length")]), "cut")
    expect(answer(start), "cut", "the connection broke")
    expect(answer([ending("stop")]), "empty")
    expect(answer(["event: ping", "data: nonsense"]), "empty")

    // Whoever speaks first is heard out
    let (claude2, gemini2) = ("claude-opus-5-6", "gemini-helium")
    expect(race([claude2: .init(text: "C")]), .init(text: "C", asked: [claude2]))
    expect(race([claude2: .init(text: "C", after: 2), gemini2: .init(text: "G")]), .init(text: "G", asked: [claude2, gemini2]), "Claude is late")
    expect(race([claude2: .init(text: "C", after: 0.35), gemini2: .init(text: "G", after: 2)]), .init(text: "C", asked: [claude2, gemini2]), "Claude makes it after all")
    expect(race([claude2: .init(text: "C", lasts: 0.6), gemini2: .init(text: "G")]), .init(text: "C", asked: [claude2]), "Claude is talking")
    expect(race([claude2: .init(text: "C", status: 529), gemini2: .init(text: "G")]), .init(text: "G", asked: [claude2, gemini2]), "Claude is overloaded")
    expect(race([claude2: .init(text: "C", isCut: true), gemini2: .init(text: "G")]), .init(text: "G", asked: [claude2, gemini2]), "Claude breaks off")
    expect(race([claude2: .init(text: "C", after: 0.35), gemini2: .init(text: "G", status: 429)]), .init(text: "C", asked: [claude2, gemini2]), "Gemini is no help")
    let start2 = Date()
    expect(race([claude2: .init(text: "C", status: 401), gemini2: .init(text: "G", status: 401)]), .init(text: "failed", asked: [claude2, gemini2], problem: "Letsur refused the key"))
    expect(-start2.timeIntervalSinceNow < 0.15, true, "the model on this Mac takes over at once")
    expect(race([claude2: .init(text: "C", after: 2), gemini2: .init(text: "G", after: 2)], cancelAfter: 0.4), .init(text: "cancelled", asked: [claude2, gemini2]), "nobody waits any more")

    // The user types on while Claude is at work on the text before. Nobody needs that one, so Gemini is not asked for it either
    let translator = Translator(modelPath: "", cloud: fakeCloud())
    (FakeServer.replies, FakeServer.asked) = ([claude2: .init(text: "C", after: 0.1), gemini2: .init(text: "G", after: 0.1)], [])
    for text in ["안녕", "안녕하", "안녕하세", "안녕하세요"] {
        translator.translate(text) { _ in }
        RunLoop.main.run(until: Date() + 0.05)
    }
    RunLoop.main.run(until: Date() + 0.4)
    expect(FakeServer.asked, Array(repeating: claude2, count: 4))
}

/// Letsur is out of reach: the model on this Mac takes over and says so, until Letsur is back.
func fallbackTests() {
    // There is no model at this path, so the last word is always "failed"
    let models = ["claude-opus-5-6", "gemini-helium"]
    func talk(_ replies: [String: FakeServer.Reply], _ cloud: Cloud, _ ask: (Translator, @escaping (Translator.Update) -> Void) -> Void) -> [String] {
        (FakeServer.replies, FakeServer.asked) = (replies, [])
        var heard: [String] = []
        var isOver = false
        let translator = Translator(modelPath: "", cloud: cloud)
        ask(translator) { update in
            switch update {
            case .preview(let text): heard.append("… \(text)")
            case .switched(let notice): heard.append(notice)
            case .done(let text): (isOver, _) = (true, heard.append(text))
            case .failed: (isOver, _) = (true, heard.append("failed"))
            }
        }
        let end = Date() + 60  // the first use of the graphics chip by a new build takes a while
        while !isOver, Date() < end { RunLoop.main.run(until: Date() + 0.01) }
        return heard
    }
    func typing(_ t: Translator, _ update: @escaping (Translator.Update) -> Void) { t.translate("안녕하세요.", onUpdate: update) }
    func reading(_ t: Translator, _ update: @escaping (Translator.Update) -> Void) { t.translate("Where is the station?", to: .korean, onUpdate: update) }

    for (error, status, problem) in [
        (.notConnectedToInternet, 0, "No internet connection"), (.cannotFindHost, 0, "Letsur cannot be reached"), (.timedOut, 0, "Letsur cannot be reached"),
        (nil, 503, "Letsur is unavailable (error 503)"), (nil, 402, "Letsur credit is used up"), (nil, 401, "Letsur refused the key"),
    ] as [(URLError.Code?, Int, String)] {
        for ask in [typing, reading] {
            let cloud = fakeCloud()
            let broken = Dictionary(uniqueKeysWithValues: models.map { ($0, FakeServer.Reply(text: "", status: status, error: error)) })
            let notice = Translator.notice(problem)
            expect(notice.hasPrefix(problem + ", "), true)
            expect(talk(broken, cloud, ask), [notice, "failed"])
            expect(cloud.isReady, false)
            expect(cloud.problem, problem)
            // From now on Letsur is not even asked, so nobody waits for it
            expect(talk(broken, cloud, ask), [notice, "failed"])
            expect(FakeServer.asked, [])
        }
    }

    // Letsur is back. The next translation still comes from this Mac, but looks around, and the one after it is Letsur's again.
    let cloud = fakeCloud()
    let broken = Dictionary(uniqueKeysWithValues: models.map { ($0, FakeServer.Reply(text: "", error: .networkConnectionLost)) })
    _ = talk(broken, cloud, typing)
    RunLoop.main.run(until: Date() + 0.15)
    FakeServer.isBack = false
    _ = talk(broken, cloud, typing)
    RunLoop.main.run(until: Date() + 0.15)
    expect(cloud.isReady, false, "still gone")
    FakeServer.isBack = true
    _ = talk([models[0]: .init(text: "Hello.")], cloud, typing)
    RunLoop.main.run(until: Date() + 0.1)
    expect(cloud.isReady, true)
    expect(cloud.problem, nil)
    expect(talk([models[0]: .init(text: "Hello.")], cloud, typing), ["… Hello.", "Hello."], "no notice any more")

    // Typing and reading at the same time: both get their answer, and whoever stops waiting does not stop the other
    for cancelled in [nil, .typing, .reading] as [Translator.Purpose?] {
        let translator = Translator(modelPath: "", cloud: fakeCloud())
        var (typed, read) = ("", "")
        FakeServer.replies = Dictionary(uniqueKeysWithValues: models.map { ($0, .init(text: "Hello.", after: 0.05)) })
        typing(translator) { if case .done(let text) = $0 { typed = text } }
        reading(translator) { if case .done(let text) = $0 { read = text } }
        if let cancelled { translator.cancel(cancelled) }
        RunLoop.main.run(until: Date() + 0.4)
        expect([typed, read], [cancelled == .typing ? "" : "Hello.", cancelled == .reading ? "" : "Hello."])
    }

    // What an option was changed for in the meantime is not taken for the new one's
    for change in [{ Settings.writer = .gemini }, { Settings[.terms].toggle() }] {
        let translator = Translator(modelPath: "", cloud: fakeCloud())
        (FakeServer.replies, FakeServer.asked) = (Dictionary(uniqueKeysWithValues: models.map { ($0, .init(text: "Hello.", after: 0.05)) }), [])
        for index in 0..<4 {  // the last one is known already
            reading(translator) { _ in }
            if index == 0 { change() }
            RunLoop.main.run(until: Date() + 0.2)
        }
        expect(FakeServer.asked.count, 2)
    }
    (Settings.writer, Settings[.terms]) = (.claude, true)

    // Letsur breaks off in the middle: what it had begun disappears
    expect(talk(Dictionary(uniqueKeysWithValues: models.map { ($0, .init(text: "역이", isCut: true)) }), fakeCloud(), reading).last, "failed")

    // Typed text fails, and the text that was highlighted after it does not. Then the notice is not for that one
    let translator = Translator(modelPath: "", cloud: fakeCloud())
    FakeServer.replies = [models[0]: .init(text: "", after: 0.1, error: .networkConnectionLost), models[1]: .init(text: "", error: .networkConnectionLost)]
    translator.translate("안녕하세요.") { _ in }
    RunLoop.main.run(until: Date() + 0.03)
    FakeServer.replies[models[0]] = .init(text: "역이 어디예요?", after: 0.4)
    var notices: [String] = []
    translator.translate("Where is the station?", to: .korean) { if case .switched(let notice) = $0 { notices.append(notice) } }
    RunLoop.main.run(until: Date() + 1)
    expect(notices, [])

    // Whoever has chosen the model on this Mac needs no notice, and neither does anyone without a key
    Settings.writer = .local
    expect(talk([:], cloud, typing), ["failed"])
    Settings.writer = .claude
    expect(talk([:], Cloud(key: nil), typing), ["failed"])
}

private func fakeCloud() -> Cloud {
    let options = URLSessionConfiguration.ephemeral
    options.protocolClasses = [FakeServer.self]
    return Cloud(key: "test", session: URLSession(configuration: options), patience: 0.2, quiet: 0.1)
}

/// What each model does, in a server that only exists here.
private final class FakeServer: URLProtocol, @unchecked Sendable {
    struct Reply { var text: String; var after = 0.02; var lasts = 0.0; var status = 200; var isCut = false; var error: URLError.Code? }
    nonisolated(unsafe) static var isBack = false  // whether it answers when it is not asked for a translation
    nonisolated(unsafe) static var replies: [String: Reply] = [:]
    nonisolated(unsafe) static var asked: [String] = []
    private var isStopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { isStopped = true }
    override func startLoading() {
        guard let stream = request.httpBodyStream else {
            guard Self.isBack else { client!.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)); return }
            client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 405, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client!.urlProtocolDidFinishLoading(self)
            return
        }
        stream.open()
        var (body, buffer) = (Data(), [UInt8](repeating: 0, count: 65536))
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(buffer, count: count) }
        let model = (try! JSONSerialization.jsonObject(with: body) as! [String: Any])["model"] as! String
        Self.asked.append(model)
        let reply = Self.replies[model]!
        after(reply.after) { [self] in
            if let error = reply.error { client?.urlProtocol(self, didFailWithError: URLError(error)); return }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            guard reply.status == 200 else { client?.urlProtocolDidFinishLoading(self); return }
            client?.urlProtocol(self, didLoad: Data((#"data: {"choices":[{"delta":{"content":"\#(reply.text)"}}]}"# + "\n\n" + String(repeating: ": \n", count: 400)).utf8))
            after(reply.lasts) { [self] in
                client?.urlProtocol(self, didLoad: Data((#"data: {"choices":[{"delta":{},"finish_reason":"\#(reply.isCut ? "length" : "stop")"}]}"# + "\n\n").utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    private func after(_ seconds: Double, _ action: @escaping () -> Void) {
        let loop = CFRunLoopGetCurrent()
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { if !self.isStopped { action() } }
            CFRunLoopWakeUp(loop)
        }
    }
}

private struct Outcome: Equatable { var text: String; var asked: [String]; var problem: String? }

private func race(_ replies: [String: FakeServer.Reply], cancelAfter: Double? = nil) -> Outcome {
    (FakeServer.replies, FakeServer.asked) = (replies, [])
    let cloud = fakeCloud()
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var text = ""
    let task = Task.detached {
        do { text = try await cloud.write([.init(role: "user", content: "안녕")], limit: 10) }
        catch is CancellationError { text = "cancelled" }
        catch { text = "failed" }
        done.signal()
    }
    if let cancelAfter { DispatchQueue.global().asyncAfter(deadline: .now() + cancelAfter) { task.cancel() } }
    done.wait()
    return Outcome(text: text, asked: FakeServer.asked, problem: cloud.problem)
}

private func request(_ messages: [Cloud.Message], _ writer: Settings.Writer) -> (texts: [String], marked: [Int], reasoning: String?, limit: Int) {
    let body = try! JSONSerialization.jsonObject(with: Cloud.body(messages, limit: 100, writer: writer)) as! [String: Any]
    let contents = (body["messages"] as! [[String: Any]]).map { $0["content"]! }
    let marked = contents.indices.filter { ((contents[$0] as? [[String: Any]])?.first)?["cache_control"] != nil }
    return (contents.compactMap { $0 as? String }, marked, (body["reasoning"] as? [String: String])?["effort"], body["max_tokens"] as! Int)
}

private func answer(_ lines: [String]) -> String {
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var result = ""
    Task.detached {
        do { result = try await Cloud.read(AsyncStream { for line in lines { $0.yield(line) }; $0.finish() }) { _ in } }
        catch Cloud.Failure.cut { result = "cut" }
        catch Cloud.Failure.empty { result = "empty" }
        catch { result = "\(error)" }
        done.signal()
    }
    done.wait()
    return result
}
