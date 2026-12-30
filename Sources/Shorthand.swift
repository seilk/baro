/// Chat shorthand. The model rarely saw any, so it gets the spelled-out form: ㅇㅋ is 오케이, ㅠㅠ is 😭.
enum Shorthand {
    private static let words = [
        "ㅇㅋ": "오케이", "ㄱㅅ": "고마워", "ㅊㅋ": "축하해", "ㅈㅅ": "미안", "ㅅㄱ": "수고해", "ㄹㅇ": "진짜", "ㅁㄹ": "몰라",
        "ㅇㅈ": "인정", "ㅇㅎ": "아하", "ㄱㄷ": "기다려", "ㅎㅇ": "안녕", "ㅂㅇ": "잘 가", "ㄱㅊ": "괜찮아", "ㅇㄷ": "어디야",
        "ㅎㄷㄷ": "헐", "ㄴㅇㅅ": "나이스", "ㅇㅇ": "응", "ㄴㄴ": "아니", "ㄱㄱ": "가자", "ㄷㄷ": "헐", "ㅂㅂ": "잘 가",
        "ㅇㅇㅋ": "응 오케이", "ㄹㅇㅋㅋ": "진짜 lol",
        "ㅋ": "lol", "ㅎ": "haha", "ㅠ": "😭", "ㅜ": "😭", "ㅡㅡ": "😑",
    ]

    /// One letter alone may just as well be English, so only `Context` knows whether it is one of these.
    private static let answers = ["ㄱ": "가자", "ㅇ": "응", "ㄴ": "아니"]

    /// ㅋㅋㅋㅋ counts as ㅋ, ㅊㅋㅊㅋ as ㅊㅋ.
    private static func meaning(of jamo: String) -> String? {
        if let word = words[jamo] { return word }
        if Set(jamo).count == 1 { return words[String(jamo.prefix(1))] ?? words[String(jamo.prefix(2))] }
        let half = String(jamo.prefix(jamo.count / 2))
        return half + half == jamo ? words[half] : nil
    }

    static func contains(_ jamo: String) -> Bool { meaning(of: jamo) != nil }

    static func spellOut(_ text: String) -> String {
        var result = ""
        var rest = text[...]
        while let first = rest.first {
            let run = rest.prefix { $0.isJamo == first.isJamo }
            rest = rest.dropFirst(run.count)
            guard first.isJamo, let word = meaning(of: String(run)) ?? answers[String(run)] else {
                result += run
                continue
            }
            if let last = result.last, !last.isWhitespace { result += " " }
            result += word == "haha" && rest.allSatisfy(\.isWhitespace) && !result.isEmpty ? ":)" : word
            if let next = rest.first, next.isLetter { result += " " }
        }
        // 안녕하세요~ 감사합니다~ sounds friendly in Korean, odd in English
        return result.replacing("^^", with: ":)")
            .replacing(#/([가-힣])~+$/#) { $0.1 + "!" }
            .replacing(#/([가-힣])~+ /#) { $0.1 + ", " }
    }
}
