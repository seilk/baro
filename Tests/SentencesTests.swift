func sentencesTests() {
    func pieces(_ text: String) -> [String] { Sentences.split(text).map(\.text) }

    expect(pieces("안녕하세요. 잘 지내요? 네"), ["안녕하세요.", "잘 지내요?", "네"])
    expect(pieces("안녕하세요."), ["안녕하세요."])
    expect(pieces("버전 3.5 나왔어요"), ["버전 3.5 나왔어요"])
    expect(pieces("1. 첫 번째"), ["1. 첫 번째"])
    expect(pieces("“좋아요.” 라고 했어요"), ["“좋아요.”", "라고 했어요"])
    expect(pieces("제목\n본문"), ["제목", "본문"])
    expect(Sentences.split("네.  응\n\n그래 ").map(\.gap), ["  ", "\n\n", " "])
    expect(pieces(""), [""])

    let long = String(repeating: "가나다라 ", count: 100)
    expect(Sentences.split(long).map { $0.text + $0.gap }.joined(), long)
    expect(Sentences.split(long).allSatisfy { $0.text.count < 310 }, true)
}
